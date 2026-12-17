import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../models/app_settings.dart';
import '../models/captured_message.dart';
import '../models/email_account.dart';
import '../models/reminder_task.dart';

/// Local SQLite storage for messages, reminders/remarks, email accounts, and settings.
class DatabaseService {
  Database? _db;

  bool get isOpen => _db != null;

  /// Opens the persistent database in the platform's application support directory.
  Future<void> open({String? customPath}) async {
    if (_db != null) return;
    String dbPath;
    if (customPath != null) {
      dbPath = customPath;
    } else {
      final dir = await getApplicationSupportDirectory();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      dbPath = p.join(dir.path, 'help_to_watch.db');
    }
    _db = sqlite3.open(dbPath);
    _initSchema(_db!);
  }

  /// Opens an ephemeral in-memory SQLite database (ideal for unit & widget tests).
  void openInMemory() {
    _db?.close();
    _db = sqlite3.openInMemory();
    _initSchema(_db!);
  }

  void close() {
    _db?.close();
    _db = null;
  }

  Database get _database {
    final db = _db;
    if (db == null) {
      throw StateError('DatabaseService has not been opened.');
    }
    return db;
  }

  void _initSchema(Database db) {
    db.execute('PRAGMA journal_mode = WAL;');
    db.execute('''
      CREATE TABLE IF NOT EXISTS kv_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS captured_messages (
        id TEXT PRIMARY KEY,
        dedupe_hash TEXT NOT NULL,
        source TEXT NOT NULL,
        source_package TEXT NOT NULL DEFAULT '',
        sender TEXT NOT NULL,
        subject TEXT NOT NULL DEFAULT '',
        body TEXT NOT NULL,
        received_at INTEGER NOT NULL,
        origin_device TEXT NOT NULL DEFAULT 'local',
        is_useful INTEGER NOT NULL DEFAULT 0,
        importance_score INTEGER NOT NULL DEFAULT 0,
        analysis_summary TEXT NOT NULL DEFAULT '',
        analysis_engine TEXT NOT NULL DEFAULT 'local',
        linked_task_id TEXT
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_messages_dedupe ON captured_messages(dedupe_hash);',
    );
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_messages_received ON captured_messages(received_at DESC);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS reminder_tasks (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        remark TEXT NOT NULL DEFAULT '',
        source TEXT NOT NULL,
        sender TEXT NOT NULL DEFAULT '',
        original_message TEXT NOT NULL DEFAULT '',
        source_message_id TEXT,
        event_time INTEGER,
        trigger_time INTEGER,
        alert_mode TEXT NOT NULL DEFAULT 'notice',
        importance_score INTEGER NOT NULL DEFAULT 50,
        category TEXT NOT NULL DEFAULT 'general',
        status TEXT NOT NULL DEFAULT 'pending',
        alarm_triggered INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tasks_status_trigger ON reminder_tasks(status, trigger_time);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS email_accounts (
        id TEXT PRIMARY KEY,
        provider_id TEXT NOT NULL,
        display_name TEXT NOT NULL,
        email TEXT NOT NULL,
        password TEXT NOT NULL,
        imap_host TEXT NOT NULL,
        imap_port INTEGER NOT NULL DEFAULT 993,
        enabled INTEGER NOT NULL DEFAULT 1,
        last_seen_uid INTEGER NOT NULL DEFAULT 0,
        last_checked_at INTEGER,
        last_status TEXT NOT NULL DEFAULT ''
      );
    ''');
  }

  // -------------------- Settings --------------------

  AppSettings loadSettings() {
    final rows = _database.select(
      'SELECT value FROM kv_settings WHERE key = ?',
      ['app_settings'],
    );
    if (rows.isEmpty) return const AppSettings();
    return AppSettings.decode(rows.first['value'] as String?);
  }

  void saveSettings(AppSettings settings) {
    _database.execute(
      'INSERT OR REPLACE INTO kv_settings (key, value) VALUES (?, ?)',
      ['app_settings', settings.encode()],
    );
  }

  String? getKv(String key) {
    final rows = _database.select(
      'SELECT value FROM kv_settings WHERE key = ?',
      [key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  void setKv(String key, String value) {
    _database.execute(
      'INSERT OR REPLACE INTO kv_settings (key, value) VALUES (?, ?)',
      [key, value],
    );
  }

  // -------------------- Captured Messages --------------------

  bool hasMessageHash(String dedupeHash) {
    final rows = _database.select(
      'SELECT 1 FROM captured_messages WHERE dedupe_hash = ? LIMIT 1',
      [dedupeHash],
    );
    return rows.isNotEmpty;
  }

  /// Whether a message with [dedupeHash] was received within [window] of [at].
  bool hasRecentMessageHash(String dedupeHash, DateTime at, Duration window) {
    final rows = _database.select(
      'SELECT 1 FROM captured_messages WHERE dedupe_hash = ? AND received_at BETWEEN ? AND ? LIMIT 1',
      [
        dedupeHash,
        at.subtract(window).millisecondsSinceEpoch,
        at.add(window).millisecondsSinceEpoch,
      ],
    );
    return rows.isNotEmpty;
  }

  void upsertMessage(CapturedMessage msg) {
    final m = msg.toMap();
    _database.execute(
      '''
      INSERT OR REPLACE INTO captured_messages (
        id, dedupe_hash, source, source_package, sender, subject, body,
        received_at, origin_device, is_useful, importance_score,
        analysis_summary, analysis_engine, linked_task_id
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        m['id'],
        m['dedupe_hash'],
        m['source'],
        m['source_package'],
        m['sender'],
        m['subject'],
        m['body'],
        m['received_at'],
        m['origin_device'],
        m['is_useful'],
        m['importance_score'],
        m['analysis_summary'],
        m['analysis_engine'],
        m['linked_task_id'],
      ],
    );
  }

  List<CapturedMessage> getMessages({int limit = 200}) {
    final rows = _database.select(
      'SELECT * FROM captured_messages ORDER BY received_at DESC LIMIT ?',
      [limit],
    );
    return rows.map((r) => CapturedMessage.fromMap(_rowToMap(r))).toList();
  }

  void deleteMessage(String id) {
    _database.execute('DELETE FROM captured_messages WHERE id = ?', [id]);
  }

  /// Deletes captured messages received before [cutoff], except ones that a
  /// reminder still points to. Returns how many were deleted.
  int deleteMessagesOlderThan(DateTime cutoff) {
    _database.execute(
      'DELETE FROM captured_messages WHERE received_at < ? AND linked_task_id IS NULL',
      [cutoff.millisecondsSinceEpoch],
    );
    return _database.updatedRows;
  }

  int clearLowPriorityMessages({int maxScore = 39}) {
    _database.execute(
      'DELETE FROM captured_messages WHERE is_useful = 0 AND importance_score <= ? AND linked_task_id IS NULL',
      [maxScore],
    );
    return _database.updatedRows;
  }

  // -------------------- Reminder Tasks & Remarks --------------------

  void upsertTask(ReminderTask task) {
    final m = task.toMap();
    _database.execute(
      '''
      INSERT OR REPLACE INTO reminder_tasks (
        id, title, remark, source, sender, original_message, source_message_id,
        event_time, trigger_time, alert_mode, importance_score, category,
        status, alarm_triggered, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        m['id'],
        m['title'],
        m['remark'],
        m['source'],
        m['sender'],
        m['original_message'],
        m['source_message_id'],
        m['event_time'],
        m['trigger_time'],
        m['alert_mode'],
        m['importance_score'],
        m['category'],
        m['status'],
        m['alarm_triggered'],
        m['created_at'],
        m['updated_at'],
      ],
    );
  }

  List<ReminderTask> getTasks({int limit = 300}) {
    final rows = _database.select(
      '''
      SELECT * FROM reminder_tasks
      ORDER BY
        CASE WHEN status IN ('pending', 'snoozed') THEN 0 ELSE 1 END,
        CASE WHEN trigger_time IS NULL THEN 1 ELSE 0 END,
        trigger_time ASC,
        updated_at DESC
      LIMIT ?
      ''',
      [limit],
    );
    return rows.map((r) => ReminderTask.fromMap(_rowToMap(r))).toList();
  }

  ReminderTask? getTaskById(String id) {
    final rows = _database.select(
      'SELECT * FROM reminder_tasks WHERE id = ? LIMIT 1',
      [id],
    );
    if (rows.isEmpty) return null;
    return ReminderTask.fromMap(_rowToMap(rows.first));
  }

  void deleteTask(String id) {
    _database.execute('DELETE FROM reminder_tasks WHERE id = ?', [id]);
  }

  // -------------------- Email Accounts --------------------

  void upsertEmailAccount(EmailAccount account) {
    final m = account.toMap();
    _database.execute(
      '''
      INSERT OR REPLACE INTO email_accounts (
        id, provider_id, display_name, email, password, imap_host, imap_port,
        enabled, last_seen_uid, last_checked_at, last_status
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        m['id'],
        m['provider_id'],
        m['display_name'],
        m['email'],
        m['password'],
        m['imap_host'],
        m['imap_port'],
        m['enabled'],
        m['last_seen_uid'],
        m['last_checked_at'],
        m['last_status'],
      ],
    );
  }

  List<EmailAccount> getEmailAccounts() {
    final rows = _database.select(
      'SELECT * FROM email_accounts ORDER BY email ASC',
    );
    return rows.map((r) => EmailAccount.fromMap(_rowToMap(r))).toList();
  }

  void deleteEmailAccount(String id) {
    _database.execute('DELETE FROM email_accounts WHERE id = ?', [id]);
  }

  Map<String, dynamic> _rowToMap(Row row) {
    final map = <String, dynamic>{};
    for (final col in row.keys) {
      map[col] = row[col];
    }
    return map;
  }

  /// Helper to safely remove temporary DB files if needed.
  static Future<void> tryDeleteFile(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
