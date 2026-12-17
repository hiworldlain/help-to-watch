import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:enough_convert/enough_convert.dart';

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
      return (false, zh ? '连接失败：$e' : 'Connection failed: $e');
    } finally {
      await client?.close();
    }
  }

  /// Fetches new emails with UID > account.lastSeenUid, at most [maxFetch]
  /// per call.
  ///
  /// On the first sync only the newest [maxFetch] are read. After that the
  /// oldest unread ones come first and the returned UID only moves past mail
  /// that was actually read, so a burst of new mail is picked up over the next
  /// polls instead of being skipped. A network error stops the batch so the
  /// rest is retried next time.
  Future<(List<FetchedEmail> emails, int highestUid)> fetchNewEmails(
    EmailAccount account, {
    int maxFetch = 25,
  }) async {
    _ImapClient? client;
    try {
      client = await _ImapClient.connect(account.imapHost, account.imapPort);
      await client.login(account.email, account.password);
      await client.selectInboxReadOnly();

      final isInitial = account.lastSeenUid <= 0;
      List<int> uids;
      if (!isInitial) {
        uids = await client.uidSearch('UID ${account.lastSeenUid + 1}:*');
      } else {
        uids = await client.uidSearch('UNSEEN');
        if (uids.isEmpty) {
          // On initial sync, grab the latest few messages so the user sees results right away
          uids = await client.uidSearch('ALL');
        }
      }

      uids = uids.where((u) => u > account.lastSeenUid).toList()..sort();
      final List<int> batch;
      var maxUid = account.lastSeenUid;
      if (isInitial) {
        batch = uids.length > maxFetch
            ? uids.sublist(uids.length - maxFetch)
            : uids;
        // Older mail on the first sync is deliberately skipped.
        if (uids.isNotEmpty) maxUid = uids.last;
      } else {
        batch = uids.length > maxFetch ? uids.sublist(0, maxFetch) : uids;
      }

      final results = <FetchedEmail>[];
      for (final uid in batch) {
        try {
          final email = await client.fetchEmailByUid(uid);
          if (email != null) results.add(email);
        } on SocketException {
          break;
        } on TimeoutException {
          break;
        } catch (_) {
          // A single malformed message is skipped so it can't block the inbox.
        }
        if (uid > maxUid) maxUid = uid;
      }

      await client.logout();
      return (results, maxUid);
    } finally {
      await client?.close();
    }
  }

  // -------------------- MIME & Header Decoding Utilities --------------------

  /// Decodes [bytes] using the MIME [charset] name. Handles UTF-8, GBK /
  /// GB2312 / GB18030, Big5 and Latin-1; anything unknown is read as UTF-8.
  static String decodeCharset(List<int> bytes, String? charset) {
    final cs = (charset ?? '').trim().toLowerCase().replaceAll('"', '');
    try {
      switch (cs) {
        case 'gbk':
        case 'gb2312':
        case 'gb_2312-80':
        case 'gb18030':
        case 'x-gbk':
        case 'cp936':
        case 'euc-cn':
          return const GbkCodec(allowInvalid: true).decode(bytes);
        case 'big5':
        case 'big5-hkscs':
        case 'x-big5':
          return const Big5Codec(allowInvalid: true).decode(bytes);
        case 'iso-8859-1':
        case 'latin1':
        case 'us-ascii':
        case 'ascii':
          return latin1.decode(bytes, allowInvalid: true);
      }
    } catch (_) {}
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// The bytes behind [s]. Text read from the IMAP socket is kept as Latin-1
  /// (one char per byte) until its charset is known; any other text is UTF-8.
  static List<int> rawBytes(String s) {
    for (final c in s.codeUnits) {
      if (c > 0xFF) return utf8.encode(s);
    }
    return s.codeUnits;
  }

  /// Decodes RFC 2047 encoded words such as `=?UTF-8?B?...?=` and `=?GBK?Q?...?=`.
  static String decodeMimeHeader(String input) {
    if (!input.contains('=?')) {
      return utf8.decode(rawBytes(input), allowMalformed: true).trim();
    }
    // Unfold adjacent encoded words separated only by whitespace
    final unfolded = input.replaceAllMapped(
      RegExp(r'\?=\s+=\?'),
      (_) => '?==?',
    );
    return unfolded.replaceAllMapped(
      RegExp(r'=\?([^?]+)\?([bBqQ])\?([^?]*)\?='),
      (match) {
        final charset = match.group(1)!.split('*').first;
        final encoding = match.group(2)!.toUpperCase();
        final payload = match.group(3)!;
        try {
          final bytes = encoding == 'B'
              ? base64.decode(_padBase64(payload))
              : quotedPrintableBytes(payload.replaceAll('_', ' '));
          return decodeCharset(bytes, charset);
        } catch (_) {
          return match.group(0)!;
        }
      },
    ).trim();
  }

  static String _padBase64(String s) {
    final compact = s.replaceAll(RegExp(r'\s+'), '');
    final rem = compact.length % 4;
    return rem == 0 ? compact : compact + '=' * (4 - rem);
  }

  /// Decodes MIME Quoted-Printable text into raw bytes.
  static List<int> quotedPrintableBytes(String input) {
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
      bytes.addAll(rawBytes(ch));
    }
    return bytes;
  }

  /// Decodes MIME Quoted-Printable text into UTF-8 String.
  static String decodeQuotedPrintable(String input) {
    return utf8.decode(quotedPrintableBytes(input), allowMalformed: true);
  }

  static const _months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  /// Parses an RFC 2822 `Date:` header such as
  /// `Tue, 15 Dec 2026 14:05:00 +0800` into local time, or null.
  static DateTime? parseEmailDate(String? raw) {
    if (raw == null) return null;
    final m = RegExp(
      r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{2,4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|[A-Za-z]{1,5})?',
    ).firstMatch(raw);
    if (m == null) return null;
    final month = _months[m.group(2)!.toLowerCase()];
    if (month == null) return null;
    var year = int.parse(m.group(3)!);
    if (year < 100) year += year < 50 ? 2000 : 1900;
    final day = int.parse(m.group(1)!);
    final hour = int.parse(m.group(4)!);
    final minute = int.parse(m.group(5)!);
    final second = int.tryParse(m.group(6) ?? '') ?? 0;
    var utc = DateTime.utc(year, month, day, hour, minute, second);
    final zone = (m.group(7) ?? '').toUpperCase();
    if (RegExp(r'^[+-]\d{4}$').hasMatch(zone)) {
      final sign = zone.startsWith('-') ? -1 : 1;
      final offset = Duration(
        hours: int.parse(zone.substring(1, 3)),
        minutes: int.parse(zone.substring(3, 5)),
      );
      utc = sign > 0 ? utc.subtract(offset) : utc.add(offset);
    } else {
      const named = {
        'EST': -5,
        'EDT': -4,
        'CST': -6,
        'CDT': -5,
        'MST': -7,
        'MDT': -6,
        'PST': -8,
        'PDT': -7,
      };
      final h = named[zone];
      if (h != null) utc = utc.subtract(Duration(hours: h));
    }
    return utc.toLocal();
  }

  /// Extracts readable plain text from raw MIME email body (handles multipart, base64, QP, and HTML).
  ///
  /// [topHeaders] are the message's own headers (Content-Type and
  /// Content-Transfer-Encoding). They are used when the body is a single part,
  /// so a plain base64 or GBK email still decodes.
  static String extractPlainTextBody(String rawBody, {String topHeaders = ''}) {
    if (rawBody.trim().isEmpty) return '';

    // Try finding a text/plain part in multipart messages first
    final plainMatch = RegExp(
      r'Content-Type:\s*text/plain[^\r\n]*(?:\r?\n[^\r\n]*)*?\r?\n\r?\n([\s\S]*?)(?=\r?\n--|(?![\s\S]))',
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
        r'Content-Type:\s*text/html[^\r\n]*(?:\r?\n[^\r\n]*)*?\r?\n\r?\n([\s\S]*?)(?=\r?\n--|(?![\s\S]))',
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

    if (plainMatch == null &&
        partHeader.isEmpty &&
        !topHeaders.toLowerCase().contains('multipart/')) {
      partHeader = topHeaders.toLowerCase();
    }
    final charset = RegExp(r'charset\s*=\s*"?([^";\s]+)')
        .firstMatch(partHeader)
        ?.group(1);
    final transfer = RegExp(r'content-transfer-encoding:\s*([\w-]+)')
        .firstMatch(partHeader)
        ?.group(1);

    if (transfer == 'base64') {
      try {
        candidate = decodeCharset(
          base64.decode(_padBase64(candidate)),
          charset,
        );
      } catch (_) {
        candidate = decodeCharset(rawBytes(candidate), charset);
      }
    } else if (transfer == 'quoted-printable' ||
        (transfer == null &&
            RegExp(r'=[0-9A-F]{2}').allMatches(candidate).length > 4)) {
      candidate = decodeCharset(quotedPrintableBytes(candidate), charset);
    } else {
      candidate = decodeCharset(rawBytes(candidate), charset);
    }

    // Strip HTML tags & scripts if body contains HTML
    if (candidate.contains('<html') ||
        candidate.contains('<div') ||
        candidate.contains('<p>') ||
        candidate.contains('<br')) {
      candidate = candidate
          .replaceAll(
            RegExp(r'<style[\s\S]*?</style>', caseSensitive: false),
            ' ',
          )
          .replaceAll(
            RegExp(r'<script[\s\S]*?</script>', caseSensitive: false),
            ' ',
          )
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(
            RegExp(r'</p>|</div>|</tr>|</li>', caseSensitive: false),
            '\n',
          )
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
  final StreamController<String> _lineController =
      StreamController<String>.broadcast();
  final List<String> _bufferedLines = [];
  Completer<void>? _lineAvailable;
  int _tagSeq = 1;
  String _partial = '';

  _ImapClient._(this._socket) {
    _socket.listen(
      (data) {
        // Kept as Latin-1 (one char per byte) so multi-byte text split across
        // packets, or sent in GBK, is decoded later with the right charset.
        _partial += latin1.decode(data);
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

  String _quote(String s) =>
      '"${s.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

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
      'UID FETCH $uid (BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE CONTENT-TYPE CONTENT-TRANSFER-ENCODING)])',
    );
    final bodyLines = await _sendCommand(
      'UID FETCH $uid (BODY.PEEK[TEXT]<0.12000>)',
    );

    final headers = _parseHeaders(headerLines);
    final from = ImapEmailService.decodeMimeHeader(
      headers['from'] ?? 'Unknown Sender',
    );
    final subject = ImapEmailService.decodeMimeHeader(
      headers['subject'] ?? '(No Subject)',
    );
    final rawBody = _stripImapFetchWrapper(bodyLines);
    final topHeaders = [
      if (headers['content-type'] != null)
        'content-type: ${headers['content-type']}',
      if (headers['content-transfer-encoding'] != null)
        'content-transfer-encoding: ${headers['content-transfer-encoding']}',
    ].join('\n');
    final cleanBody = ImapEmailService.extractPlainTextBody(
      rawBody,
      topHeaders: topHeaders,
    );

    // Use the time the email was sent, so "tomorrow" in it means the right day.
    final now = DateTime.now();
    final sent = ImapEmailService.parseEmailDate(headers['date']);
    final date =
        (sent == null || sent.isAfter(now.add(const Duration(hours: 1))))
        ? now
        : sent;

    return FetchedEmail(
      uid: uid,
      from: from,
      subject: subject,
      body: cleanBody,
      date: date,
    );
  }

  Map<String, String> _parseHeaders(List<String> lines) {
    final result = <String, String>{};
    String? currentKey;
    for (final line in lines) {
      if (line.startsWith('* ') || line == ')') continue;
      if ((line.startsWith(' ') || line.startsWith('\t')) &&
          currentKey != null) {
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
