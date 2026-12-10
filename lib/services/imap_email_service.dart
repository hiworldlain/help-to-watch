import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/email_account.dart';

/// Raw email fetched via TLS IMAP without marking it as read (uses BODY.PEEK).
class FetchedEmail {
  final int uid;
  final String from;
  final String subject;
  final String body;
  final DateTime date;

  const FetchedEmail({
    required this.uid,
    required this.from,
    required this.subject,
    required this.body,
    required this.date,
  });
}

/// Pure-Dart read-only TLS IMAP4rev1 email poller supporting Gmail, Outlook,
/// QQ Mail, 163 Mail, iCloud, and custom IMAP servers.
class ImapEmailService {
  /// Tests IMAP credentials without altering mailbox read state.
  Future<(bool ok, String message)> testConnection(
    EmailAccount account, {
    bool zh = false,
  }) async {
    _ImapClient? client;
    try {
      client = await _ImapClient.connect(account.imapHost, account.imapPort);
      await client.login(account.email, account.password);
      await client.selectInboxReadOnly();
      await client.logout();
      return (
        true,
        zh ? 'IMAP 连接与登录验证成功！' : 'IMAP connected & authenticated successfully!',
      );
    } catch (e) {
      return (
        false,
        zh ? '连接失败：$e' : 'Connection failed: $e',
      );
    } finally {
      await client?.close();
    }
  }

  /// Fetches unread/new emails with UID > account.lastSeenUid (up to [maxFetch]).
  Future<(List<FetchedEmail> emails, int highestUid)> fetchNewEmails(
    EmailAccount account, {
    int maxFetch = 12,
  }) async {
    _ImapClient? client;
    try {
      client = await _ImapClient.connect(account.imapHost, account.imapPort);
      await client.login(account.email, account.password);
      await client.selectInboxReadOnly();

      List<int> uids;
      if (account.lastSeenUid > 0) {
        uids = await client.uidSearch('UID ${account.lastSeenUid + 1}:*');
      } else {
        uids = await client.uidSearch('UNSEEN');
        if (uids.isEmpty) {
          // On initial sync, grab the latest few messages so the user sees results right away
          uids = await client.uidSearch('ALL');
        }
      }

      uids = uids.where((u) => u > account.lastSeenUid).toList()..sort();
      if (uids.length > maxFetch) {
        uids = uids.sublist(uids.length - maxFetch);
      }

      final results = <FetchedEmail>[];
      var maxUid = account.lastSeenUid;

      for (final uid in uids) {
        if (uid > maxUid) maxUid = uid;
        try {
          final email = await client.fetchEmailByUid(uid);
          if (email != null) results.add(email);
        } catch (_) {
          // Skip malformed single message without failing the whole batch
        }
      }

      await client.logout();
      return (results, maxUid);
    } finally {
      await client?.close();
    }
  }

  // -------------------- MIME & Header Decoding Utilities --------------------

  /// Decodes RFC 2047 encoded words such as `=?UTF-8?B?...?=` and `=?UTF-8?Q?...?=`.
  static String decodeMimeHeader(String input) {
    if (!input.contains('=?')) return input.trim();
    // Unfold adjacent encoded words separated only by whitespace
    final unfolded = input.replaceAllMapped(
      RegExp(r'\?=\s+=\?'),
      (_) => '?==?',
    );
    return unfolded.replaceAllMapped(
      RegExp(r'=\?([^?]+)\?([bBqQ])\?([^?]*)\?='),
      (match) {
        final encoding = match.group(2)!.toUpperCase();
        final payload = match.group(3)!;
        try {
          if (encoding == 'B') {
            final bytes = base64.decode(payload);
            return utf8.decode(bytes, allowMalformed: true);
          } else {
            return decodeQuotedPrintable(payload.replaceAll('_', ' '));
          }
        } catch (_) {
          return match.group(0)!;
        }
      },
    ).trim();
  }

  /// Decodes MIME Quoted-Printable text into UTF-8 String.
  static String decodeQuotedPrintable(String input) {
    final cleaned = input.replaceAll('=\r\n', '').replaceAll('=\n', '');
    final bytes = <int>[];
    for (int i = 0; i < cleaned.length; i++) {
      final ch = cleaned[i];
      if (ch == '=' && i + 2 < cleaned.length) {
        final hex = cleaned.substring(i + 1, i + 3);
        final parsed = int.tryParse(hex, radix: 16);
        if (parsed != null) {
          bytes.add(parsed);
          i += 2;
          continue;
        }
      }
      bytes.addAll(utf8.encode(ch));
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// Extracts readable plain text from raw MIME email body (handles multipart, base64, QP, and HTML).
  static String extractPlainTextBody(String rawBody) {
    if (rawBody.trim().isEmpty) return '';

    // Try finding a text/plain part in multipart messages first
    final plainMatch = RegExp(
      r'Content-Type:\s*text/plain[^\r\n]*(?:\r?\n[^\r\n]*)*?\r?\n\r?\n([\s\S]*?)(?=\r?\n--|\z)',
      caseSensitive: false,
    ).firstMatch(rawBody);

    String candidate = rawBody;
    String partHeader = '';
    if (plainMatch != null) {
      final fullPart = plainMatch.group(0)!;
      final splitIdx = fullPart.indexOf(RegExp(r'\r?\n\r?\n'));
      if (splitIdx > 0) {
        partHeader = fullPart.substring(0, splitIdx).toLowerCase();
      }
      candidate = plainMatch.group(1) ?? '';
    } else {
      final htmlMatch = RegExp(
        r'Content-Type:\s*text/html[^\r\n]*(?:\r?\n[^\r\n]*)*?\r?\n\r?\n([\s\S]*?)(?=\r?\n--|\z)',
        caseSensitive: false,
      ).firstMatch(rawBody);
      if (htmlMatch != null) {
        final fullPart = htmlMatch.group(0)!;
        final splitIdx = fullPart.indexOf(RegExp(r'\r?\n\r?\n'));
        if (splitIdx > 0) {
          partHeader = fullPart.substring(0, splitIdx).toLowerCase();
        }
        candidate = htmlMatch.group(1) ?? '';
      }
    }

    if (partHeader.contains('content-transfer-encoding: base64')) {
      try {
        final compact = candidate.replaceAll(RegExp(r'\s+'), '');
        candidate = utf8.decode(base64.decode(compact), allowMalformed: true);
      } catch (_) {}
    } else if (partHeader.contains('content-transfer-encoding: quoted-printable') ||
        RegExp(r'=[0-9A-F]{2}').allMatches(candidate).length > 4) {
      candidate = decodeQuotedPrintable(candidate);
    }

    // Strip HTML tags & scripts if body contains HTML
    if (candidate.contains('<html') ||
        candidate.contains('<div') ||
        candidate.contains('<p>') ||
        candidate.contains('<br')) {
      candidate = candidate
          .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'</p>|</div>|</tr>|</li>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'<[^>]+>'), ' ')
          .replaceAll('&nbsp;', ' ')
          .replaceAll('&amp;', '&')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&quot;', '"');
    }

    candidate = candidate
        .replaceAll(RegExp(r'\r\n'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();

    if (candidate.length > 2000) {
      candidate = '${candidate.substring(0, 2000)}...';
    }
    return candidate;
  }
}

/// Minimal RFC 3501 IMAP4rev1 client over TLS SecureSocket.
class _ImapClient {
  final SecureSocket _socket;
  final StreamController<String> _lineController = StreamController<String>.broadcast();
  final List<String> _bufferedLines = [];
  Completer<void>? _lineAvailable;
  int _tagSeq = 1;
  String _partial = '';

  _ImapClient._(this._socket) {
    _socket.listen(
      (data) {
        _partial += utf8.decode(data, allowMalformed: true);
        while (true) {
          final idx = _partial.indexOf('\n');
          if (idx < 0) break;
          final line = _partial.substring(0, idx).replaceAll('\r', '');
          _partial = _partial.substring(idx + 1);
          _bufferedLines.add(line);
          _lineController.add(line);
          if (_lineAvailable != null && !_lineAvailable!.isCompleted) {
            _lineAvailable!.complete();
          }
        }
      },
      onError: (_) {
        if (_lineAvailable != null && !_lineAvailable!.isCompleted) {
          _lineAvailable!.complete();
        }
      },
      onDone: () {
        if (_lineAvailable != null && !_lineAvailable!.isCompleted) {
          _lineAvailable!.complete();
        }
      },
    );
  }

  static Future<_ImapClient> connect(String host, int port) async {
    final socket = await SecureSocket.connect(
      host,
      port,
      timeout: const Duration(seconds: 12),
    );
    final client = _ImapClient._(socket);
    // Read server greeting (* OK ...)
    final greeting = await client._nextLine();
    if (!greeting.toUpperCase().contains('OK')) {
      throw StateError('Unexpected IMAP greeting: $greeting');
    }
    return client;
  }

  Future<String> _nextLine() async {
    while (_bufferedLines.isEmpty) {
      _lineAvailable = Completer<void>();
      await _lineAvailable!.future.timeout(
        const Duration(seconds: 12),
        onTimeout: () => throw TimeoutException('IMAP server timed out'),
      );
    }
    return _bufferedLines.removeAt(0);
  }

  Future<List<String>> _sendCommand(String command) async {
    final tag = 'A${(_tagSeq++).toString().padLeft(4, '0')}';
    _socket.write('$tag $command\r\n');
    await _socket.flush();

    final lines = <String>[];
    while (true) {
      final line = await _nextLine();
      if (line.startsWith('$tag ')) {
        if (!line.toUpperCase().startsWith('$tag OK')) {
          throw StateError('IMAP error: $line');
        }
        return lines;
      }
      lines.add(line);
    }
  }

  String _quote(String s) => '"${s.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

  Future<void> login(String email, String password) async {
    await _sendCommand('LOGIN ${_quote(email)} ${_quote(password)}');
  }

  /// Uses EXAMINE (read-only) so we never modify UNSEEN flags on the server.
  Future<void> selectInboxReadOnly() async {
    await _sendCommand('EXAMINE INBOX');
  }

  Future<List<int>> uidSearch(String criteria) async {
    final lines = await _sendCommand('UID SEARCH $criteria');
    final uids = <int>[];
    for (final line in lines) {
      if (line.toUpperCase().startsWith('* SEARCH')) {
        final parts = line.substring(8).trim().split(RegExp(r'\s+'));
        for (final p in parts) {
          final parsed = int.tryParse(p);
          if (parsed != null) uids.add(parsed);
        }
      }
    }
    return uids;
  }

  Future<FetchedEmail?> fetchEmailByUid(int uid) async {
    final headerLines = await _sendCommand(
      'UID FETCH $uid (BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)])',
    );
    final bodyLines = await _sendCommand(
      'UID FETCH $uid (BODY.PEEK[TEXT]<0.12000>)',
    );

    final headers = _parseHeaders(headerLines);
    final from = ImapEmailService.decodeMimeHeader(headers['from'] ?? 'Unknown Sender');
    final subject = ImapEmailService.decodeMimeHeader(headers['subject'] ?? '(No Subject)');
    final rawBody = _stripImapFetchWrapper(bodyLines);
    final cleanBody = ImapEmailService.extractPlainTextBody(rawBody);

    return FetchedEmail(
      uid: uid,
      from: from,
      subject: subject,
      body: cleanBody,
      date: DateTime.now(),
    );
  }

  Map<String, String> _parseHeaders(List<String> lines) {
    final result = <String, String>{};
    String? currentKey;
    for (final line in lines) {
      if (line.startsWith('* ') || line == ')') continue;
      if ((line.startsWith(' ') || line.startsWith('\t')) && currentKey != null) {
        result[currentKey] = '${result[currentKey]} ${line.trim()}';
      } else {
        final colon = line.indexOf(':');
        if (colon > 0) {
          currentKey = line.substring(0, colon).trim().toLowerCase();
          result[currentKey] = line.substring(colon + 1).trim();
        }
      }
    }
    return result;
  }

  String _stripImapFetchWrapper(List<String> lines) {
    final buf = StringBuffer();
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (i == 0 && line.startsWith('* ')) continue;
      if (i == lines.length - 1 && line.trim() == ')') continue;
      buf.writeln(line);
    }
    return buf.toString();
  }

  Future<void> logout() async {
    try {
      await _sendCommand('LOGOUT');
    } catch (_) {}
  }

  Future<void> close() async {
    try {
      await _socket.close();
    } catch (_) {}
    await _lineController.close();
  }
}
