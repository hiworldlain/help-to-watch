import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../core/app_info.dart';
import '../models/app_settings.dart';
import '../models/captured_message.dart';
import '../models/email_account.dart';
import '../models/message_source.dart';
import '../models/reminder_task.dart';
import 'analyzer_service.dart';
import 'database_service.dart';
import 'imap_email_service.dart';
import 'lan_sync_service.dart';
import 'native_platform_bridge.dart';
import 'ringtone_generator.dart';
import 'update_service.dart';
import 'windows_toast_reader.dart';

/// What the reminder scheduler does with one due task.
enum _Delivery {
  /// Ring it now (call screen or notice, by the task's alert mode).
  ring,

  /// Too late to ring: show a "missed reminder" notice instead.
  missed,

  /// Already handled (native rang it, or the task is silent): just mark it.
  quiet,

  /// The native alarm is still expected to ring: check again next tick.
  wait,
}

/// Central application controller coordinating storage, platform capture engines,
/// IMAP email polling, LAN sync, hybrid message analysis, GitHub updates, and call-style alarms.
class AppController extends ChangeNotifier {
  final DatabaseService db;
  final AnalyzerService analyzer;
  final ImapEmailService emailService;
  final LanSyncService lanSync;
  final NativePlatformBridge nativeBridge;
  final WindowsToastReader windowsToastReader;
  final UpdateService updateService;
  final Uuid _uuid = const Uuid();

  AppSettings _settings = const AppSettings();
  List<CapturedMessage> _messages = [];
  List<ReminderTask> _tasks = [];
  List<EmailAccount> _emailAccounts = [];
  PlatformPermissionStatus _platformStatus = const PlatformPermissionStatus();
  List<String> _localLanIps = [];

  UpdateCheckResult? _latestUpdate;
  bool _isCheckingUpdate = false;
  bool _updateBannerDismissed = false;

  ReminderTask? _activeCallTask;
  String? _pendingEditTaskId;
  String? _windowsWavPath;
  bool _isSyncingEmails = false;
  String _statusBanner = '';
  String _lastClipboardText = '';
  final Map<String, String> _lastDesktopWindowTitles = {};

  Timer? _schedulerTimer;
  Timer? _windowsWatcherTimer;
  Timer? _androidDrainTimer;
  Timer? _emailPollTimer;
  bool _initialized = false;

  AppController({
    DatabaseService? db,
    AnalyzerService? analyzer,
    ImapEmailService? emailService,
    LanSyncService? lanSync,
    NativePlatformBridge? nativeBridge,
    WindowsToastReader? windowsToastReader,
    UpdateService? updateService,
  })  : db = db ?? DatabaseService(),
        analyzer = analyzer ?? AnalyzerService(),
        emailService = emailService ?? ImapEmailService(),
        lanSync = lanSync ?? LanSyncService(),
        nativeBridge = nativeBridge ?? NativePlatformBridge(),
        windowsToastReader = windowsToastReader ?? WindowsToastReader(),
        updateService = updateService ?? UpdateService();

  // -------------------- Public Getters --------------------

  bool get initialized => _initialized;
  AppSettings get settings => _settings;
  List<CapturedMessage> get messages => List.unmodifiable(_messages);
  List<ReminderTask> get tasks => List.unmodifiable(_tasks);
  List<EmailAccount> get emailAccounts => List.unmodifiable(_emailAccounts);
  PlatformPermissionStatus get platformStatus => _platformStatus;
  List<String> get localLanIps => List.unmodifiable(_localLanIps);
  UpdateCheckResult? get latestUpdate => _latestUpdate;
  bool get isCheckingUpdate => _isCheckingUpdate;
  bool get showUpdateBanner =>
      !_updateBannerDismissed && (_latestUpdate?.hasAnyUpdate ?? false);
  ReminderTask? get activeCallTask => _activeCallTask;
  String? get pendingEditTaskId => _pendingEditTaskId;
  bool get isSyncingEmails => _isSyncingEmails;
  String get statusBanner => _statusBanner;

  List<ReminderTask> get activeTasks =>
      _tasks.where((t) => t.isActive).toList();

  List<ReminderTask> get completedTasks =>
      _tasks.where((t) => !t.isActive).toList();

  List<ReminderTask> get tasksWithRemarks =>
      _tasks.where((t) => t.remark.trim().isNotEmpty).toList();

  int get activeCallAlarmCount => activeTasks
      .where((t) => t.alertMode == AlertMode.call)
      .length;

  int get usefulMessageCount =>
      _messages.where((m) => m.isUseful).length;

  void clearPendingEditTaskId() {
    _pendingEditTaskId = null;
  }

  // -------------------- Initialization --------------------

  Future<void> init({bool inMemory = false}) async {
    if (_initialized) return;

    if (inMemory) {
      db.openInMemory();
    } else {
      await db.open();
    }

    _settings = db.loadSettings();
    _reloadFromDb();

    if (!inMemory) {
      if (Platform.isWindows) {
        _windowsWavPath = await RingtoneGenerator.ensureRingtoneWavFile();
      }
      _localLanIps = await LanSyncService.getLocalIpv4Addresses();

      // Configure native Android / Windows bridge
      nativeBridge.onNativeEvent = _handleNativeEvent;
      nativeBridge.startListening();

      await refreshPlatformStatus();
      await _applyPlatformConfigurations();

      // Drain any Android notifications or alarm responses captured while UI was backgrounded
      if (Platform.isAndroid) {
        await nativeBridge.requestRebindNotificationListener();
        await drainAndroidPendingEvents();
        // Re-arm native alarms for upcoming reminders, in case Android dropped them
        // (force-stop, battery killer). Setting an alarm again just replaces it.
        for (final task in _tasks) {
          if (task.isActive && !task.alarmTriggered) {
            final t = task.triggerTime;
            if (t != null && t.isAfter(DateTime.now())) {
              await _schedulePlatformAlarmIfNeeded(task);
            }
          }
        }
        // Periodic lightweight drain safety-net in case EventChannel pauses in background
        _androidDrainTimer = Timer.periodic(
          const Duration(seconds: 3),
          (_) => drainAndroidPendingEvents(),
        );
      }

      // Wire LAN sync callback & start server if enabled
      lanSync.onMessageReceived = _handleLanSyncedMessage;
      if (_settings.lanSyncServerEnabled) {
        await lanSync.startServer(
          port: _settings.lanSyncPort,
          token: _settings.lanSyncToken,
          zh: _settings.isZh,
        );
      }

      // Start background timers
      _schedulerTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => tickReminderScheduler(),
      );

      if (Platform.isWindows) {
        // Watermark Windows Notification DB immediately, then poll every 4 seconds
        await windowsToastReader.pollNewNotifications(
          enabledSources: _settings.enabledSources,
        );
        _windowsWatcherTimer = Timer.periodic(
          const Duration(seconds: 4),
          (_) => _tickWindowsWatchers(),
        );
      }

      _restartEmailPollTimer();

      // Silently check GitHub Releases & main branch on startup if enabled
      if (_settings.autoCheckUpdates) {
        Future<void>.delayed(const Duration(seconds: 3), () {
          if (_initialized) {
            unawaited(checkForUpdates(silent: true));
          }
        });
      }
    }

    _initialized = true;
    notifyListeners();
  }

  /// Called by HomeShell when the app returns to foreground (AppLifecycleState.resumed).
  Future<void> onAppResumed() async {
    if (!_initialized) return;
    await refreshPlatformStatus();
    if (Platform.isAndroid) {
      await nativeBridge.requestRebindNotificationListener();
      await drainAndroidPendingEvents();
    } else if (Platform.isWindows) {
      await _tickWindowsWatchers();
    }
  }

  /// Drains any buffered Android notifications / alarm actions safely.
  Future<void> drainAndroidPendingEvents() async {
    if (!Platform.isAndroid) return;
    final pending = await nativeBridge.drainPendingEvents();
    for (final evt in pending) {
      await _handleNativeEvent(evt);
    }
  }

  /// Checks GitHub Releases and `main` branch for newer versions.
  Future<UpdateCheckResult> checkForUpdates({bool silent = false}) async {
    if (_isCheckingUpdate && _latestUpdate != null) {
      return _latestUpdate!;
    }
    _isCheckingUpdate = true;
    if (!silent) notifyListeners();
    try {
      final result = await updateService.checkGitHub();
      _latestUpdate = result;
      if (result.hasAnyUpdate) {
        _updateBannerDismissed = false;
      }
      return result;
    } finally {
      _isCheckingUpdate = false;
      notifyListeners();
    }
  }

  void dismissUpdateBanner() {
    _updateBannerDismissed = true;
    notifyListeners();
  }

  Future<bool> openUpdateDownload() async {
    final url = _latestUpdate?.bestUpdateUrl ?? AppInfo.releasesUrl;
    return nativeBridge.openUrl(url);
  }

  Future<bool> openReleasePage() async {
    final url = _latestUpdate?.releasePageUrl ?? AppInfo.releasesUrl;
    return nativeBridge.openUrl(url);
  }

  Future<bool> openMainBranch() async {
    return nativeBridge.openUrl(AppInfo.mainBranchUrl);
  }

  @override
  void dispose() {
    _schedulerTimer?.cancel();
    _windowsWatcherTimer?.cancel();
    _androidDrainTimer?.cancel();
    _emailPollTimer?.cancel();
    lanSync.stopServer();
    nativeBridge.dispose();
    db.close();
    super.dispose();
  }

  void _reloadFromDb() {
    _messages = db.getMessages(limit: 250);
    _tasks = db.getTasks(limit: 300);
    _emailAccounts = db.getEmailAccounts();
  }

  Future<void> refreshPlatformStatus() async {
    _platformStatus = await nativeBridge.getStatus();
    _localLanIps = await LanSyncService.getLocalIpv4Addresses();
    notifyListeners();
  }

  Future<void> _applyPlatformConfigurations() async {
    if (Platform.isAndroid) {
      await nativeBridge.updateAndroidWatchedPackages(
        _settings.activeAndroidPackages.toList(),
      );
    } else if (Platform.isWindows) {
      await nativeBridge.configureWindowsTray(
        minimizeToTrayOnClose: _settings.minimizeToTrayOnClose,
        startWithWindows: _settings.startWithWindows,
      );
    }
  }

  void _restartEmailPollTimer() {
    _emailPollTimer?.cancel();
    final mins = _settings.emailPollIntervalMinutes.clamp(1, 60);
    _emailPollTimer = Timer.periodic(
      Duration(minutes: mins),
      (_) {
        if (_emailAccounts.any((a) => a.enabled)) {
          pollAllEmailsNow();
        }
      },
    );
  }

  // -------------------- Native & Platform Event Handling --------------------

  Future<void> _handleNativeEvent(Map<String, dynamic> event) async {
    final type = event['type'] as String? ?? '';

    if (type == 'notification') {
      final pkg = event['packageName'] as String? ?? '';
      final sender = (event['title'] as String? ?? '').trim();
      final body = (event['text'] as String? ?? '').trim();
      if (body.isEmpty && sender.isEmpty) return;

      final source = MessageSource.detectFromPlatformId(pkg);
      if (source != MessageSource.other && !_settings.enabledSources.contains(source)) {
        return;
      }

      final tsMs = (event['timestamp'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch;
      final captured = await ingestRawMessage(
        source: source,
        sourcePackage: pkg,
        sender: sender.isEmpty ? source.label(zh: _settings.isZh) : sender,
        subject: '',
        body: body,
        receivedAt: DateTime.fromMillisecondsSinceEpoch(tsMs),
        originDevice: Platform.operatingSystem,
      );

      // If LAN push is enabled (e.g., on Android), forward to paired Windows PC!
      if (captured != null &&
          _settings.lanSyncPushEnabled &&
          _settings.lanSyncTargetHost.trim().isNotEmpty) {
        unawaited(
          lanSync.pushMessage(
            targetHost: _settings.lanSyncTargetHost,
            targetPort: _settings.lanSyncTargetPort,
            token: _settings.lanSyncToken,
            message: captured,
          ),
        );
      }
    } else if (type == 'shared_text' || type == 'hotkey_capture') {
      final text = (event['text'] as String? ?? '').trim();
      if (text.isEmpty) return;
      final sourceHint = event['sourceHint'] as String? ?? '';
      final detectedSource = sourceHint.isNotEmpty
          ? MessageSource.detectFromPlatformId(sourceHint)
          : MessageSource.manual;
      await ingestRawMessage(
        source: detectedSource == MessageSource.other
            ? MessageSource.manual
            : detectedSource,
        sender: type == 'hotkey_capture'
            ? (_settings.isZh ? '快捷键捕获' : 'Quick Capture')
            : (_settings.isZh ? '系统分享' : 'Shared Message'),
        subject: '',
        body: text,
        originDevice: Platform.operatingSystem,
        forceCreateTask: true,
      );
      _statusBanner = _settings.isZh
          ? '已通过快捷捕获分析并生成提醒！'
          : 'Captured & analyzed message via quick capture!';
      notifyListeners();
    } else if (type == 'alarm_action') {
      final action = event['action'] as String? ?? '';
      final taskId = event['taskId'] as String? ?? '';
      if (_activeCallTask?.id == taskId || taskId.startsWith('demo-call-')) {
        _activeCallTask = null;
        notifyListeners();
      }
      final task = db.getTaskById(taskId);
      if (task == null) return;
      if (action == 'done') {
        await markTaskDone(task.id);
      } else if (action == 'dismiss') {
        await dismissTask(task.id);
      } else if (action == 'snooze') {
        final mins = (event['minutes'] as num?)?.toInt() ?? _settings.defaultSnoozeMinutes;
        await snoozeTask(task.id, Duration(minutes: mins));
      } else if (action == 'open_remark') {
        _pendingEditTaskId = task.id;
        notifyListeners();
      }
    }
  }

  Future<void> _handleLanSyncedMessage(CapturedMessage msg) async {
    await ingestRawMessage(
      source: msg.source,
      sourcePackage: msg.sourcePackage,
      sender: msg.sender,
      subject: msg.subject,
      body: msg.body,
      receivedAt: msg.receivedAt,
      originDevice: 'lan_sync (${msg.originDevice})',
    );
  }

  // -------------------- Windows Background Watchers --------------------

  Future<void> _tickWindowsWatchers() async {
    if (!Platform.isWindows) return;

    // 1. Windows 10/11 Action Center Notification DB (`wpndatabase.db`)
    if (_settings.watchWindowsNotifications) {
      final toasts = await windowsToastReader.pollNewNotifications(
        enabledSources: _settings.enabledSources,
      );
      for (final toast in toasts) {
        await ingestRawMessage(
          source: toast.source,
          sourcePackage: toast.appId,
          sender: toast.sender,
          subject: '',
          body: toast.body,
          receivedAt: toast.arrivalTime,
          originDevice: 'windows_toast',
        );
      }
    }

    // 2. Safe read-only Win32 desktop chat window unread title monitor (WeChat PC / QQ PC)
    if (_settings.watchDesktopChatWindows) {
      final windows = await nativeBridge.getDesktopChatWindows();
      for (final w in windows) {
        final cls = w['className'] ?? '';
        final title = (w['title'] ?? '').trim();
        if (title.isEmpty) continue;
        final prev = _lastDesktopWindowTitles[cls];
        _lastDesktopWindowTitles[cls] = title;
        // Detect new unread counter badges in window titles such as "WeChat (3)" or "微信 (2)" or "QQ - 1 new message"
        if (prev != null &&
            prev != title &&
            RegExp(r'(\(\d+\)|\[\d+\]|新消息|new message|unread)', caseSensitive: false)
                .hasMatch(title)) {
          final src = MessageSource.detectFromPlatformId('$cls $title');
          if (_settings.enabledSources.contains(src)) {
            await ingestRawMessage(
              source: src,
              sourcePackage: cls,
              sender: src.label(zh: _settings.isZh),
              subject: title,
              body: _settings.isZh
                  ? '检测到桌面端有新未读消息：$title（选中文字复制后按 Ctrl+Alt+H 可立即提取时间并设闹钟）'
                  : 'New unread activity detected on desktop: $title (Copy text + press Ctrl+Alt+H to extract exact time)',
              originDevice: 'windows_desktop',
            );
          }
        }
      }
    }

    // 3. Opt-in Smart Clipboard Watcher
    if (_settings.watchClipboardSmart) {
      try {
        final clip = await Clipboard.getData(Clipboard.kTextPlain);
        final text = clip?.text?.trim() ?? '';
        if (text.length >= 8 &&
            text.length <= 1500 &&
            text != _lastClipboardText) {
          _lastClipboardText = text;
          // Only ingest clipboard automatically if it contains a clear time/schedule cue
          final extractedTime =
              analyzer.localParser.extractDateTime(text, DateTime.now());
          if (extractedTime != null) {
            await ingestRawMessage(
              source: MessageSource.manual,
              sender: _settings.isZh ? '剪贴板智能识别' : 'Smart Clipboard',
              subject: '',
              body: text,
              originDevice: 'windows_clipboard',
            );
          }
        }
      } catch (_) {}
    }
  }

  // -------------------- Direct IMAP Email Polling --------------------

  Future<void> pollAllEmailsNow() async {
    if (_isSyncingEmails) return;
    final enabled = _emailAccounts.where((a) => a.enabled).toList();
    if (enabled.isEmpty) return;

    _isSyncingEmails = true;
    notifyListeners();

    try {
      for (final acc in enabled) {
        try {
          final (emails, maxUid) = await emailService.fetchNewEmails(acc);
          int imported = 0;
          for (final mail in emails) {
            final saved = await ingestRawMessage(
              source: MessageSource.email,
              sourcePackage: acc.imapHost,
              sender: mail.from,
              subject: mail.subject,
              body: mail.body,
              receivedAt: mail.date,
              originDevice: 'imap:${acc.email}',
            );
            if (saved != null) imported++;
          }
          final updated = acc.copyWith(
            lastSeenUid: maxUid,
            lastCheckedAt: DateTime.now(),
            lastStatus: _settings.isZh
                ? '同步成功（新增 $imported 封）'
                : 'Synced OK ($imported new)',
          );
          db.upsertEmailAccount(updated);
        } catch (e) {
          final updated = acc.copyWith(
            lastCheckedAt: DateTime.now(),
            lastStatus: _settings.isZh ? '同步出错：$e' : 'Error: $e',
          );
          db.upsertEmailAccount(updated);
        }
      }
      _emailAccounts = db.getEmailAccounts();
    } finally {
      _isSyncingEmails = false;
      notifyListeners();
    }
  }

  Future<void> saveEmailAccount(EmailAccount account) async {
    db.upsertEmailAccount(account);
    _emailAccounts = db.getEmailAccounts();
    notifyListeners();
  }

  Future<void> deleteEmailAccount(String id) async {
    db.deleteEmailAccount(id);
    _emailAccounts = db.getEmailAccounts();
    notifyListeners();
  }

  // -------------------- Core Message Ingestion & Analysis --------------------

  /// Ingests a message from any platform, deduplicates, runs the Hybrid Analyzer,
  /// saves to SQLite, and auto-creates a ReminderTask & Alarm if useful.
  Future<CapturedMessage?> ingestRawMessage({
    required MessageSource source,
    String sourcePackage = '',
    required String sender,
    String subject = '',
    required String body,
    DateTime? receivedAt,
    String originDevice = 'local',
    bool forceCreateTask = false,
    bool skipDedupe = false,
  }) async {
    final ts = receivedAt ?? DateTime.now();
    final dedupeHash = AnalyzerService.buildDedupeHash(
      source: source,
      sender: sender,
      subject: subject,
      body: body,
      receivedAt: ts,
    );

    if (!skipDedupe && db.hasMessageHash(dedupeHash)) {
      return null;
    }

    final analysis = await analyzer.analyzeMessage(
      source: source,
      sender: sender,
      subject: subject,
      body: body,
      settings: _settings,
      referenceTime: ts,
    );

    final msgId = _uuid.v4();
    String? linkedTaskId;

    if (analysis.isUseful || forceCreateTask) {
      final now = DateTime.now();
      final taskId = _uuid.v4();
      linkedTaskId = taskId;

      final task = ReminderTask(
        id: taskId,
        title: analysis.suggestedTitle,
        remark: analysis.suggestedRemark,
        source: source,
        sender: sender,
        originalMessage: subject.isEmpty ? body : '$subject\n$body',
        sourceMessageId: msgId,
        eventTime: analysis.eventTime,
        triggerTime: analysis.triggerTime,
        alertMode: forceCreateTask && analysis.alertMode == AlertMode.silent
            ? AlertMode.notice
            : analysis.alertMode,
        importanceScore: analysis.importanceScore,
        category: analysis.category,
        status: TaskStatus.pending,
        alarmTriggered: false,
        createdAt: now,
        updatedAt: now,
      );

      db.upsertTask(task);
      await _schedulePlatformAlarmIfNeeded(task);
    }

    final captured = CapturedMessage(
      id: msgId,
      dedupeHash: dedupeHash,
      source: source,
      sourcePackage: sourcePackage,
      sender: sender,
      subject: subject,
      body: body,
      receivedAt: ts,
      originDevice: originDevice,
      isUseful: analysis.isUseful || forceCreateTask,
      importanceScore: analysis.importanceScore,
      analysisSummary: analysis.reason,
      analysisEngine: analysis.engine,
      linkedTaskId: linkedTaskId,
    );

    db.upsertMessage(captured);
    _reloadFromDb();
    notifyListeners();
    return captured;
  }

  /// Re-runs analysis on a captured message (optionally forcing AI) and creates/updates its reminder.
  Future<ReminderTask> createOrUpdateTaskFromMessage(
    CapturedMessage msg, {
    bool forceAi = false,
  }) async {
    final analysis = await analyzer.analyzeMessage(
      source: msg.source,
      sender: msg.sender,
      subject: msg.subject,
      body: msg.body,
      settings: _settings,
      forceAi: forceAi,
    );

    final now = DateTime.now();
    final existing =
        msg.linkedTaskId != null ? db.getTaskById(msg.linkedTaskId!) : null;
    final task = (existing ??
            ReminderTask(
              id: _uuid.v4(),
              title: analysis.suggestedTitle,
              remark: analysis.suggestedRemark,
              source: msg.source,
              sender: msg.sender,
              originalMessage: msg.fullText,
              sourceMessageId: msg.id,
              createdAt: now,
              updatedAt: now,
            ))
        .copyWith(
      title: analysis.suggestedTitle,
      remark: existing != null && existing.remark.isNotEmpty
          ? existing.remark
          : analysis.suggestedRemark,
      eventTime: analysis.eventTime,
      triggerTime: analysis.triggerTime,
      alertMode: analysis.alertMode == AlertMode.silent
          ? AlertMode.notice
          : analysis.alertMode,
      importanceScore: analysis.importanceScore,
      category: analysis.category,
      status: TaskStatus.pending,
      alarmTriggered: false,
      updatedAt: now,
    );

    db.upsertTask(task);
    db.upsertMessage(
      msg.copyWith(
        isUseful: true,
        importanceScore: analysis.importanceScore,
        analysisSummary: analysis.reason,
        analysisEngine: analysis.engine,
        linkedTaskId: task.id,
      ),
    );
    await _schedulePlatformAlarmIfNeeded(task);
    _reloadFromDb();
    notifyListeners();
    return task;
  }

  void deleteMessage(String id) {
    db.deleteMessage(id);
    _reloadFromDb();
    notifyListeners();
  }

  int clearNoiseMessages() {
    final maxScore = (_settings.noticeThresholdScore - 1).clamp(0, 99);
    final removed = db.clearLowPriorityMessages(maxScore: maxScore);
    // Reset transient dedupe caches so newly tested or repeated messages are captured cleanly
    _lastClipboardText = '';
    _lastDesktopWindowTitles.clear();
    unawaited(nativeBridge.clearNotificationDedupe());
    _reloadFromDb();
    notifyListeners();
    return removed;
  }

  // -------------------- Reminder Task & Remark CRUD --------------------

  Future<void> saveTask(ReminderTask task) async {
    final now = DateTime.now();
    var updated = task.copyWith(updatedAt: now);

    // The editor always saves alarmTriggered = false. If the reminder already rang
    // and its time did not change, keep it marked, or it would ring a second time.
    final previous = db.getTaskById(task.id);
    final sameTime = previous?.triggerTime?.millisecondsSinceEpoch ==
        task.triggerTime?.millisecondsSinceEpoch;
    if (previous != null &&
        previous.alarmTriggered &&
        !task.alarmTriggered &&
        sameTime &&
        task.triggerTime != null &&
        !task.triggerTime!.isAfter(now)) {
      updated = updated.copyWith(alarmTriggered: true);
    }

    db.upsertTask(updated);
    if (updated.isActive) {
      await _schedulePlatformAlarmIfNeeded(updated);
    } else {
      await nativeBridge.cancelNativeAlarm(updated.id);
    }
    _reloadFromDb();
    notifyListeners();
  }

  Future<void> markTaskDone(String taskId) async {
    final existing = db.getTaskById(taskId);
    if (existing == null) return;
    await nativeBridge.cancelNativeAlarm(taskId);
    if (_activeCallTask?.id == taskId) {
      _activeCallTask = null;
      await nativeBridge.stopCallAlert();
    }
    db.upsertTask(
      existing.copyWith(
        status: TaskStatus.done,
        alarmTriggered: true,
        updatedAt: DateTime.now(),
      ),
    );
    _reloadFromDb();
    notifyListeners();
  }

  Future<void> snoozeTask(String taskId, Duration delay) async {
    final existing = db.getTaskById(taskId);
    if (existing == null) return;
    if (_activeCallTask?.id == taskId) {
      _activeCallTask = null;
      await nativeBridge.stopCallAlert();
    }
    final nextTrigger = DateTime.now().add(delay);
    final updated = existing.copyWith(
      status: TaskStatus.snoozed,
      triggerTime: nextTrigger,
      alarmTriggered: false,
      updatedAt: DateTime.now(),
    );
    db.upsertTask(updated);
    await _schedulePlatformAlarmIfNeeded(updated);
    _reloadFromDb();
    notifyListeners();
  }

  Future<void> dismissTask(String taskId) async {
    final existing = db.getTaskById(taskId);
    if (existing == null) return;
    await nativeBridge.cancelNativeAlarm(taskId);
    if (_activeCallTask?.id == taskId) {
      _activeCallTask = null;
      await nativeBridge.stopCallAlert();
    }
    db.upsertTask(
      existing.copyWith(
        status: TaskStatus.dismissed,
        alarmTriggered: true,
        updatedAt: DateTime.now(),
      ),
    );
    _reloadFromDb();
    notifyListeners();
  }

  Future<void> deleteTask(String taskId) async {
    await nativeBridge.cancelNativeAlarm(taskId);
    if (_activeCallTask?.id == taskId) {
      _activeCallTask = null;
      await nativeBridge.stopCallAlert();
    }
    db.deleteTask(taskId);
    _reloadFromDb();
    notifyListeners();
  }

  // -------------------- Reminder Scheduler & Call-Style Alarm --------------------

  String _formatEventTimeForCall(ReminderTask task) {
    final dt = task.eventTime ?? task.triggerTime;
    if (dt == null) return '';
    return DateFormat('yyyy-MM-dd HH:mm').format(dt);
  }

  /// Sets the native Android alarm for a task, or cancels it when the task should
  /// no longer ring natively (inactive, no time, silent, or time already passed),
  /// so an edit never leaves an old native alarm behind.
  Future<void> _schedulePlatformAlarmIfNeeded(ReminderTask task) async {
    final shouldRingNatively = task.isActive &&
        task.triggerTime != null &&
        task.alertMode != AlertMode.silent &&
        task.triggerTime!.isAfter(DateTime.now());
    if (!shouldRingNatively) {
      await nativeBridge.cancelNativeAlarm(task.id);
      return;
    }

    if (nativeBridge.isAndroid) {
      await nativeBridge.scheduleNativeAlarm(
        taskId: task.id,
        title: task.title,
        remark: task.remark,
        originalMessage: task.originalMessage,
        eventTimeText: _formatEventTimeForCall(task),
        sourceLabel: task.source.label(zh: _settings.isZh),
        sender: task.sender,
        triggerAtMs: task.triggerTime!.millisecondsSinceEpoch,
        isCallStyle: task.alertMode == AlertMode.call,
        speakAloud: _settings.enableVoiceReadout,
        vibrate: _settings.enableVibration,
        languageCode: _settings.languageCode,
      );
    }
  }

  /// On Android, a reminder this late is shown as "missed" instead of ringing.
  static const Duration missedAfter = Duration(minutes: 10);

  /// On Android, how long Dart waits for a pending native alarm before taking over.
  /// Longer when Android refused exact alarms, because those can fire late.
  static const Duration nativeGraceExact = Duration(minutes: 2);
  static const Duration nativeGraceInexact = Duration(minutes: 15);

  bool _schedulerBusy = false;

  /// Delivers every active task whose trigger time has passed.
  /// Runs every 2 seconds from [init]; tests call it directly.
  ///
  /// On Android the native alarm owns ringing. Dart asks it what happened and
  /// only rings when the native alarm never had the task or was lost. Other
  /// platforms ring from here, as before.
  @visibleForTesting
  Future<void> tickReminderScheduler() async {
    if (_schedulerBusy || _activeCallTask != null) return;
    _schedulerBusy = true;
    try {
      await _deliverDueTasks();
    } finally {
      _schedulerBusy = false;
    }
  }

  Future<void> _deliverDueTasks() async {
    final now = DateTime.now();
    final due = _tasks
        .where((t) =>
            t.isActive &&
            !t.alarmTriggered &&
            t.triggerTime != null &&
            !t.triggerTime!.isAfter(now))
        .toList();

    for (final snapshot in due) {
      var delivery = _Delivery.ring;
      if (snapshot.alertMode == AlertMode.silent) {
        delivery = _Delivery.quiet;
      } else if (nativeBridge.isAndroid) {
        final native = await nativeBridge.getNativeAlarmState(snapshot.id);
        // The task may have been snoozed, edited or finished while we waited.
        final current = db.getTaskById(snapshot.id);
        if (current == null ||
            current.updatedAt != snapshot.updatedAt ||
            current.alarmTriggered ||
            !current.isActive) {
          continue;
        }
        delivery = _androidDelivery(snapshot, native, DateTime.now());
        if (delivery == _Delivery.wait) continue;
        if (native.status == NativeAlarmStatus.pending) {
          // Dart is taking over a lost native alarm; make sure it cannot ring later too.
          await nativeBridge.cancelNativeAlarm(snapshot.id);
        }
      }

      // Mark triggered first so it does not repeat every 2 seconds.
      final marked = snapshot.copyWith(alarmTriggered: true, updatedAt: DateTime.now());
      db.upsertTask(marked);
      _reloadFromDb();

      switch (delivery) {
        case _Delivery.quiet:
        case _Delivery.wait:
          notifyListeners();
        case _Delivery.missed:
          await _showMissedNotice(marked);
          notifyListeners();
        case _Delivery.ring:
          if (marked.alertMode == AlertMode.call) {
            await triggerCallAlarmForTask(marked);
            return;
          }
          await nativeBridge.showStandardNotice(
            title: '${marked.source.label(zh: _settings.isZh)} · ${marked.title}',
            body: marked.remark.isNotEmpty ? marked.remark : marked.originalMessage,
            taskId: marked.id,
          );
          if (_settings.enableVoiceReadout && Platform.isWindows) {
            await nativeBridge.speakText(
              '${marked.title}. ${marked.remark}',
              languageCode: _settings.languageCode,
            );
          }
          notifyListeners();
      }
    }
  }

  /// Decides what Dart does with a due task on Android, from the native alarm state.
  _Delivery _androidDelivery(
    ReminderTask task,
    NativeAlarmState native,
    DateTime now,
  ) {
    final lateBy = now.difference(task.triggerTime!);
    final ringOrMissed = lateBy > missedAfter ? _Delivery.missed : _Delivery.ring;
    switch (native.status) {
      case NativeAlarmStatus.fired:
        // Native rang it, for this exact time: nothing more to do.
        if (native.triggerAtMs == task.triggerTime!.millisecondsSinceEpoch) {
          return _Delivery.quiet;
        }
        // It rang for an earlier time (task was snoozed or edited since).
        return ringOrMissed;
      case NativeAlarmStatus.pending:
        final grace = native.exactAllowed ? nativeGraceExact : nativeGraceInexact;
        // Still within its window: native will ring it.
        if (lateBy < grace) return _Delivery.wait;
        // Native alarm was lost (force-stop, battery killer): Dart takes over.
        return ringOrMissed;
      case NativeAlarmStatus.unknown:
        return _Delivery.wait;
      case NativeAlarmStatus.none:
        return ringOrMissed;
    }
  }

  Future<void> _showMissedNotice(ReminderTask task) async {
    final zh = _settings.isZh;
    final due = DateFormat('yyyy-MM-dd HH:mm').format(task.triggerTime!);
    final detail = task.remark.isNotEmpty ? task.remark : task.originalMessage;
    await nativeBridge.showStandardNotice(
      title: zh ? '错过的提醒 · ${task.title}' : 'Missed reminder · ${task.title}',
      body: zh ? '提醒时间 $due\n$detail' : 'Was due at $due\n$detail',
      taskId: task.id,
    );
  }

  /// Immediately rings the full-screen Call-Style Alarm for a task.
  /// On Android, launches the native full-screen opaque CallAlarmActivity directly
  /// without stacking a second Flutter overlay underneath.
  /// On Windows / desktop / tests, renders the 100% opaque Flutter CallAlarmOverlay.
  Future<void> triggerCallAlarmForTask(ReminderTask task) async {
    if (!nativeBridge.isAndroid) {
      _activeCallTask = task;
      notifyListeners();
    } else {
      _activeCallTask = null;
      notifyListeners();
    }

    await nativeBridge.triggerImmediateCallAlarm(
      taskId: task.id,
      title: task.title,
      remark: task.remark,
      originalMessage: task.originalMessage,
      eventTimeText: _formatEventTimeForCall(task),
      sourceLabel: task.source.label(zh: _settings.isZh),
      sender: task.sender,
      speakAloud: _settings.enableVoiceReadout,
      vibrate: _settings.enableVibration,
      languageCode: _settings.languageCode,
      windowsWavPath: _windowsWavPath,
    );
  }

  /// Launches a Call-Style Alarm using the user's real latest extracted reminder
  /// when available, or a realistic sample call if no reminders exist yet.
  Future<void> triggerTestCallAlarm() async {
    if (activeTasks.isNotEmpty) {
      await triggerCallAlarmForTask(activeTasks.first);
      return;
    }
    final now = DateTime.now();
    final demoTask = ReminderTask(
      id: 'demo-call-${now.millisecondsSinceEpoch}',
      title: _settings.isZh
          ? '产品项目评审会议（10分钟后开始）'
          : 'Product Review Meeting (Starts in 10 min)',
      remark: _settings.isZh
          ? '记得带上 Q4 进度 PPT，并在腾讯会议提前 5 分钟入会。'
          : 'Bring Q4 roadmap slides and join the Zoom call 5 minutes early.',
      source: MessageSource.wechat,
      sender: _settings.isZh ? '王经理 (微信)' : 'Alex Manager (WeChat)',
      originalMessage: _settings.isZh
          ? '大家明天下午3点准时开产品评审会，别忘了准备进度PPT。'
          : 'Reminder: Product review meeting tomorrow at 3:00 PM sharp. Please bring Q4 slides.',
      eventTime: now.add(const Duration(minutes: 10)),
      triggerTime: now,
      alertMode: AlertMode.call,
      importanceScore: 95,
      category: TaskCategory.meeting,
      status: TaskStatus.pending,
      alarmTriggered: true,
      createdAt: now,
      updatedAt: now,
    );
    await triggerCallAlarmForTask(demoTask);
  }

  Future<void> stopActiveCallOverlay() async {
    _activeCallTask = null;
    await nativeBridge.stopCallAlert();
    notifyListeners();
  }

  Future<void> speakActiveCallAgain() async {
    final task = _activeCallTask;
    if (task == null) return;
    final text = _settings.isZh
        ? '重要日程提醒，${task.title}。${task.remark}'
        : 'Important reminder: ${task.title}. ${task.remark}';
    await nativeBridge.speakText(text, languageCode: _settings.languageCode);
  }

  // -------------------- Settings Management --------------------

  Future<void> updateSettings(AppSettings next) async {
    final lanServerChanged =
        next.lanSyncServerEnabled != _settings.lanSyncServerEnabled ||
        next.lanSyncPort != _settings.lanSyncPort ||
        next.lanSyncToken != _settings.lanSyncToken;
    final pollChanged =
        next.emailPollIntervalMinutes != _settings.emailPollIntervalMinutes;

    _settings = next;
    db.saveSettings(_settings);
    notifyListeners();

    await _applyPlatformConfigurations();

    if (lanServerChanged) {
      if (_settings.lanSyncServerEnabled) {
        await lanSync.startServer(
          port: _settings.lanSyncPort,
          token: _settings.lanSyncToken,
          zh: _settings.isZh,
        );
      } else {
        await lanSync.stopServer();
      }
      notifyListeners();
    }

    if (pollChanged) {
      _restartEmailPollTimer();
    }
  }
}
