import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../models/message_source.dart';

/// A notification extracted from Windows 10/11 Action Center (`wpndatabase.db`).
class WindowsToastItem {
  final int recordId;
  final String appId;
  final MessageSource source;
  final String sender;
  final String body;
  final DateTime arrivalTime;

  const WindowsToastItem({
    required this.recordId,
    required this.appId,
    required this.source,
    required this.sender,
    required this.body,
    required this.arrivalTime,
  });
}

/// Reads Windows 10/11 system Toast notifications safely by copying
/// `%LOCALAPPDATA%\Microsoft\Windows\Notifications\wpndatabase.db` (and its WAL)
/// to a temporary path and querying it in read-only mode so `wpnservice` is never locked.
class WindowsToastReader {
  int _lastRecordId = 0;
  bool _initialized = false;

  /// Notifications older than this are not read in when catching up after the
  /// app was closed.
  static const Duration catchUpWindow = Duration(hours: 12);

  /// The last notification read, so the next launch can pick up what arrived
  /// while the app was closed. Save it and pass it back to [resumeFrom].
  int get lastRecordId => _lastRecordId;

  DateTime? _catchUpSince;

  /// Continue after notification [recordId] (saved from a previous run)
  /// instead of skipping everything already in the Windows database.
  void resumeFrom(int recordId) {
    if (recordId <= 0 || _initialized) return;
    _lastRecordId = recordId;
    _initialized = true;
    _catchUpSince = DateTime.now().subtract(catchUpWindow);
  }

  /// App IDs that belong to Help to Watch itself.
  static bool isOwnAppId(String appId) {
    final lower = appId.toLowerCase();
    return lower.contains('help_to_watch') ||
        lower.contains('helptowatch') ||
        lower.contains('help to watch');
  }

  /// Returns the expected path to the user's Windows Notification Center SQLite database.
  static String? get defaultDbPath {
    if (!Platform.isWindows) return null;
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData == null || localAppData.isEmpty) return null;
    return p.join(
      localAppData,
      'Microsoft',
      'Windows',
      'Notifications',
      'wpndatabase.db',
    );
  }

  /// Checks whether the Windows Notification database exists on this machine.
  bool get isAvailable {
    final path = defaultDbPath;
    if (path == null) return false;
    return File(path).existsSync();
  }

  /// Polls new Windows Toast notifications arrived since the last check.
  Future<List<WindowsToastItem>> pollNewNotifications({
    Set<MessageSource>? enabledSources,
    bool Function(String title)? isOwnNotice,
  }) async {
    final srcPath = defaultDbPath;
    if (srcPath == null) return const [];
    final srcFile = File(srcPath);
    if (!await srcFile.exists()) return const [];

    Directory? tempDir;
    Database? db;
    try {
      tempDir = await Directory.systemTemp.createTemp('htw_wpn_');
      final dstPath = p.join(tempDir.path, 'wpndatabase.db');
      await srcFile.copy(dstPath);

      // Copy WAL/SHM sidecar files if present so the latest uncommitted toasts are visible
      for (final suffix in ['-wal', '-shm']) {
        final sidecar = File('$srcPath$suffix');
        if (await sidecar.exists()) {
          try {
            await sidecar.copy('$dstPath$suffix');
          } catch (_) {}
        }
      }

      db = sqlite3.open(dstPath, mode: OpenMode.readOnly);

      final maxRows = db.select(
        'SELECT COALESCE(MAX(Id), 0) AS max_id FROM Notification',
      );
      final currentMaxId = maxRows.isNotEmpty
          ? ((maxRows.first['max_id'] as num?)?.toInt() ?? 0)
          : 0;

      // On first poll, watermark to the current max Notification.Id so we don't replay old history
      if (!_initialized) {
        _lastRecordId = currentMaxId;
        _initialized = true;
        return const [];
      }

      // If Windows recreated or compacted wpndatabase.db, reset watermark safely
      if (currentMaxId < _lastRecordId) {
        _lastRecordId = 0;
      }
      if (_lastRecordId >= currentMaxId) _catchUpSince = null;

      final rows = db.select(
        '''
        SELECT n.Id, n.Payload, n.ArrivalTime, h.PrimaryId
        FROM Notification n
        LEFT JOIN NotificationHandler h ON n.HandlerId = h.RecordId
        WHERE n.Id > ?
        ORDER BY n.Id ASC
        LIMIT 50
        ''',
        [_lastRecordId],
      );

      final items = <WindowsToastItem>[];
      for (final row in rows) {
        final id = (row['Id'] as num?)?.toInt() ?? 0;
        if (id > _lastRecordId) _lastRecordId = id;

        final appId = (row['PrimaryId'] as String?) ?? '';
        if (isOwnAppId(appId)) continue;
        final rawPayload = row['Payload'];
        String xml = '';
        if (rawPayload is List<int>) {
          xml = utf8.decode(rawPayload, allowMalformed: true);
        } else if (rawPayload is String) {
          xml = rawPayload;
        }

        final parsedTexts = parseToastXmlTexts(xml);
        if (parsedTexts.isEmpty) continue;

        // Inspect full XML too so Chrome/Edge launch URLs (mail.google.com, web.whatsapp.com, facebook.com, instagram.com) match reliably
        final joinedForDetection = '$appId $xml ${parsedTexts.join(' ')}';
        final source = MessageSource.detectFromPlatformId(joinedForDetection);

        // Skip unrelated Windows system toasts unless they match a monitored platform
        if (source == MessageSource.other) continue;
        if (enabledSources != null && !enabledSources.contains(source)) continue;

        final sender = parsedTexts.first;
        // Skip the app's own reminder pop-ups (e.g. "WeChat · Meeting").
        if (isOwnNotice != null && isOwnNotice(sender)) continue;
        final body = parsedTexts.length > 1
            ? parsedTexts.sublist(1).join('\n')
            : parsedTexts.first;

        final arrivalTicks = (row['ArrivalTime'] as num?)?.toInt();
        final arrivalTime = _windowsFileTimeToDateTime(arrivalTicks) ?? DateTime.now();
        final since = _catchUpSince;
        if (since != null && arrivalTime.isBefore(since)) continue;

        items.add(
          WindowsToastItem(
            recordId: id,
            appId: appId,
            source: source,
            sender: sender,
            body: body,
            arrivalTime: arrivalTime,
          ),
        );
      }

      return items;
    } catch (_) {
      return const [];
    } finally {
      try {
        db?.close();
      } catch (_) {}
      if (tempDir != null) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// Extracts text elements from Windows Toast Notification XML payloads.
  static List<String> parseToastXmlTexts(String xml) {
    if (xml.isEmpty) return const [];
    final matches = RegExp(
      r'<text[^>]*>([\s\S]*?)</text>',
      caseSensitive: false,
    ).allMatches(xml);

    final texts = <String>[];
    for (final m in matches) {
      final raw = m.group(1) ?? '';
      final decoded = raw
          .replaceAll('&amp;', '&')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&quot;', '"')
          .replaceAll('&apos;', "'")
          .replaceAll('&#39;', "'")
          .trim();
      if (decoded.isNotEmpty) {
        texts.add(decoded);
      }
    }
    return texts;
  }

  /// Converts Windows 100-nanosecond FILETIME ticks (since 1601-01-01 UTC) to local DateTime.
  static DateTime? _windowsFileTimeToDateTime(int? ticks) {
    if (ticks == null || ticks <= 0) return null;
    const unixEpochDiffTicks = 116444736000000000;
    final unixMs = (ticks - unixEpochDiffTicks) ~/ 10000;
    if (unixMs <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(unixMs, isUtc: true).toLocal();
  }
}
