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
import 'app_updater_service.dart';
import 'database_service.dart';
import 'imap_email_service.dart';
import 'lan_sync_service.dart';
import 'local_nlp_parser.dart';
import 'native_platform_bridge.dart';
import 'ringtone_generator.dart';
import 'secret_store.dart';
import 'speech_service.dart';
import 'update_service.dart';
import 'windows_toast_reader.dart';

/// The app's single source of truth: it stores messages and reminders, runs
/// the capture engines (Android notifications, Windows toasts, IMAP, LAN sync),
/// rings call-style alarms and keeps the app up to date.
class AppController extends ChangeNotifier {
  final DatabaseService db;
  final AnalyzerService analyzer;
  final ImapEmailService emailService;
  final LanSyncService lanSync;
  final NativePlatformBridge nativeBridge;
  final WindowsToastReader windowsToastReader;
  final UpdateService updateService;
  final AppUpdaterService appUpdater;
  final SpeechService speechService;
  final SecretStore? _secretsOverride;
  late final SecretStore secrets;

  /// Reminders more than this late (app closed, PC asleep, phone off) are
  /// summarised in one notice instead of ringing one call after another.
  static const missedAlarmGrace = Duration(minutes: 10);

  /// On Android the system alarm rings reminders itself; the in-app scheduler
  /// only steps in if the native alarm hasn't reported back after this long.
  static const androidNativeFallbackDelay = Duration(seconds: 30);

  /// An unanswered in-app call stops ringing after this long and snoozes.
  static const callRingTimeout = Duration(seconds: 60);
  static const autoSnoozeDelay = Duration(minutes: 5);
  static const maxAutoSnoozes = 3;

  static const _toastWatermarkKey = 'windows_toast_last_record_id';
  static const _demoCallPrefix = 'demo-call-';
  static final _unreadTitle = RegExp(
    r'(\(\d+\)|\[\d+\]|新消息|new message|unread)',
    caseSensitive: false,
  );

  AppController({
    DatabaseService? db,
    AnalyzerService? analyzer,
    ImapEmailService? emailService,
    LanSyncService? lanSync,
    NativePlatformBridge? nativeBridge,
    WindowsToastReader? windowsToastReader,
    UpdateService? updateService,
    AppUpdaterService? appUpdater,
    SpeechService? speechService,
    SecretStore? secrets,
  }) : _secretsOverride = secrets,
       db = db ?? DatabaseService(),
       analyzer = analyzer ?? AnalyzerService(),
       emailService = emailService ?? ImapEmailService(),
       lanSync = lanSync ?? LanSyncService(),
       nativeBridge = nativeBridge ?? NativePlatformBridge(),
       windowsToastReader = windowsToastReader ?? WindowsToastReader(),
       updateService = updateService ?? UpdateService(),
       appUpdater = appUpdater ?? AppUpdaterService(),
       speechService = speechService ?? SpeechService();

  final _uuid = const Uuid();
  final _secretCache = <String, String>{};
  final _autoSnoozeCounts = <String, int>{};
  final _lastDesktopWindowTitles = <String, String>{};

  AppSettings _settings = const AppSettings();
  List<CapturedMessage> _messages = [];
  List<ReminderTask> _tasks = [];
  List<EmailAccount> _emailAccounts = [];
  PlatformPermissionStatus _platformStatus = const PlatformPermissionStatus();
  TtsDiagnostics _ttsDiagnostics = const TtsDiagnostics();
  List<String> _localLanIps = [];
  UpdateCheckResult? _latestUpdate;
  InAppUpdateProgress _updateProgress = const InAppUpdateProgress();
  ReminderTask? _activeCallTask;
  String? _pendingEditTaskId;
  String? _windowsWavPath;
  String? _lanServerError;
  String _statusBanner = '';
  String _lastClipboardText = '';
  bool _isCheckingUpdate = false;
  bool _updateBannerDismissed = false;
  bool _isSyncingEmails = false;
  bool _initialized = false;
  bool _inMemoryMode = false;
  int _savedToastWatermark = -1;
  DateTime? _lastMessagePrune;
  final _timers = <Timer>[];
  Timer? _emailPollTimer;
  Timer? _callTimeoutTimer;

  // ───────────────────────── Getters ─────────────────────────

  bool get initialized => _initialized;
  AppSettings get settings => _settings;
  List<CapturedMessage> get messages => List.unmodifiable(_messages);
  List<ReminderTask> get tasks => List.unmodifiable(_tasks);
  List<EmailAccount> get emailAccounts => List.unmodifiable(_emailAccounts);
  PlatformPermissionStatus get platformStatus => _platformStatus;
  TtsDiagnostics get ttsDiagnostics => _ttsDiagnostics;
  List<String> get localLanIps => List.unmodifiable(_localLanIps);
  UpdateCheckResult? get latestUpdate => _latestUpdate;
  InAppUpdateProgress get updateProgress => _updateProgress;
  bool get isCheckingUpdate => _isCheckingUpdate;
  bool get isUpdatingInApp => _updateProgress.isBusy;
  bool get showUpdateBanner =>
      !_updateBannerDismissed && (_latestUpdate?.hasAnyUpdate ?? false);
  ReminderTask? get activeCallTask => _activeCallTask;
  String? get pendingEditTaskId => _pendingEditTaskId;
  bool get isSyncingEmails => _isSyncingEmails;
  String get statusBanner => _statusBanner;

  /// Why the LAN Sync receiver isn't running (e.g. PIN too short), if it failed.
  String? get lanServerError => _lanServerError;

  List<ReminderTask> get activeTasks =>
      _tasks.where((t) => t.isActive).toList();
  List<ReminderTask> get completedTasks =>
      _tasks.where((t) => !t.isActive).toList();
  int get activeCallAlarmCount =>
      activeTasks.where((t) => t.alertMode == AlertMode.call).length;
  int get usefulMessageCount => _messages.where((m) => m.isUseful).length;

  void clearPendingEditTaskId() => _pendingEditTaskId = null;

  bool get _zh => _settings.isZh;
  String _t(String zh, String en) => _zh ? zh : en;

  void _reload() {
    _messages = db.getMessages(limit: 250);
    _tasks = db.getTasks(limit: 300);
    _emailAccounts = _loadEmailAccounts();
  }

  void _refresh() {
    _reload();
    notifyListeners();
  }

  // ───────────────────────── Lifecycle ─────────────────────────

  Future<void> init({bool inMemory = false}) async {
    if (_initialized) return;
    _inMemoryMode = inMemory;
    if (!inMemory) {
      await db.open();
    } else if (!db.isOpen) {
      db.openInMemory(); // tests may hand in a database they already filled
    }
    secrets =
        _secretsOverride ??
        (inMemory ? MemorySecretStore() : PlatformSecretStore());
    await _loadSecretsAndMigrate();
    _reload();
    if (!inMemory) await _startPlatformServices();
    _initialized = true;
    notifyListeners();
  }

  Future<void> _startPlatformServices() async {
    if (Platform.isWindows) {
      _windowsWavPath = await RingtoneGenerator.ensureRingtoneWavFile();
    }
    _localLanIps = await LanSyncService.getLocalIpv4Addresses();
    nativeBridge
      ..onNativeEvent = _handleNativeEvent
      ..startListening();
    await refreshPlatformStatus();
    await _applyPlatformConfigurations();

    if (Platform.isAndroid) {
      await nativeBridge.requestRebindNotificationListener();
      await drainAndroidPendingEvents();
      // Safety net in case the event channel pauses in the background.
      _every(const Duration(seconds: 3), drainAndroidPendingEvents);
    }

    lanSync.onMessageReceived = _handleLanSyncedMessage;
    if (_settings.lanSyncServerEnabled) await _startLanServer();

    _every(const Duration(seconds: 2), _tickReminderScheduler);
    if (Platform.isWindows) await _startWindowsWatchers();

    _restartEmailPollTimer();
    _after(const Duration(seconds: 5), () {
      if (_emailAccounts.any((a) => a.enabled)) pollAllEmailsNow();
    });
    if (_settings.autoCheckUpdates) {
      _after(const Duration(seconds: 3), () => checkForUpdates(silent: true));
    }
  }

  void _every(Duration d, FutureOr<void> Function() run) =>
      _timers.add(Timer.periodic(d, (_) => run()));

  void _after(Duration d, FutureOr<void> Function() run) =>
      Future<void>.delayed(d, () {
        if (_initialized) unawaited(Future.sync(run));
      });

  /// Called when the app returns to the foreground.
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

  /// Handles notifications and alarm actions buffered while the UI was asleep.
  Future<void> drainAndroidPendingEvents() async {
    if (!Platform.isAndroid) return;
    for (final evt in await nativeBridge.drainPendingEvents()) {
      await _handleNativeEvent(evt);
    }
  }

  @override
  void dispose() {
    for (final t in [..._timers, ?_emailPollTimer, ?_callTimeoutTimer]) {
      t.cancel();
    }
    lanSync.stopServer();
    nativeBridge.dispose();
    db.close();
    super.dispose();
  }

  Future<void> refreshPlatformStatus() async {
    _platformStatus = await nativeBridge.getStatus();
    _ttsDiagnostics = await nativeBridge.getTtsDiagnostics();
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

  Future<void> _startLanServer() async {
    final (ok, message) = await lanSync.startServer(
      port: _settings.lanSyncPort,
      token: _settings.lanSyncToken,
      zh: _zh,
    );
    _lanServerError = ok ? null : message;
  }

  // ───────────────────────── Updates ─────────────────────────

  /// Checks GitHub Releases for a newer version.
  Future<UpdateCheckResult> checkForUpdates({bool silent = false}) async {
    if (_isCheckingUpdate && _latestUpdate != null) return _latestUpdate!;
    _isCheckingUpdate = true;
    if (!silent) notifyListeners();
    try {
      final result = await updateService.checkGitHub(
        channel: _settings.updateChannel,
      );
      _latestUpdate = result;
      final staleTarget = _updateProgress.targetTag;
      if (!_updateProgress.isBusy &&
          staleTarget != null &&
          staleTarget != result.latestReleaseTag) {
        _updateProgress = const InAppUpdateProgress();
      }
      if (result.hasAnyUpdate) _updateBannerDismissed = false;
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

  void _setProgress(InAppUpdateProgress p) {
    _updateProgress = p;
    notifyListeners();
  }

  /// Downloads and verifies (header + SHA-256) the latest package, then hands
  /// it to the system installer (`.apk` on Android, `-setup.exe` on Windows).
  Future<NativeInstallStatus> startInAppUpdate() async {
    final upd = _latestUpdate;
    final url = upd?.directDownloadUrl;
    if (upd == null || !upd.canInstallInApp || url == null) {
      await openUpdateDownload();
      return NativeInstallStatus.unsupported;
    }
    if (_updateProgress.isBusy) return NativeInstallStatus.launched;

    final name = upd.directDownloadFileName?.trim() ?? '';
    try {
      final pkg = await appUpdater.downloadAndVerifyPackage(
        downloadUrl: url,
        fileName: name.isNotEmpty ? name : Uri.parse(url).pathSegments.last,
        sha256SumsUrl: upd.sha256SumsUrl,
        targetTag: upd.latestReleaseTag,
        onProgress: _setProgress,
      );
      _setProgress(
        _updateProgress.copyWith(
          stage: InAppUpdateStage.installing,
          filePath: pkg.path,
          clearError: true,
        ),
      );
      final res = await nativeBridge.installUpdatePackage(pkg.path);
      _setProgress(switch (res.status) {
        NativeInstallStatus.launched => _updateProgress.copyWith(
          stage: InAppUpdateStage.completed,
          clearError: true,
        ),
        NativeInstallStatus.permissionRequired => _updateProgress.copyWith(
          stage: InAppUpdateStage.permissionRequired,
          clearError: true,
        ),
        _ => _updateProgress.copyWith(
          stage: InAppUpdateStage.failed,
          errorMessage: res.message ?? 'Installer launch failed',
        ),
      });
      return res.status;
    } catch (e) {
      _setProgress(
        _updateProgress.copyWith(
          stage: InAppUpdateStage.failed,
          targetTag: upd.latestReleaseTag,
          errorMessage: '$e',
        ),
      );
      return NativeInstallStatus.error;
    }
  }

  Future<bool> openInstallPermissionSettings() =>
      nativeBridge.openInstallPermissionSettings();

  Future<bool> openUpdateDownload() =>
      nativeBridge.openUrl(_latestUpdate?.bestUpdateUrl ?? AppInfo.releasesUrl);

  Future<bool> openReleasePage() => nativeBridge.openUrl(
    _latestUpdate?.releasePageUrl ?? AppInfo.releasesUrl,
  );

  // ───────────────────── Secrets (passwords & API keys) ─────────────────────

  /// Settings fields that hold secrets, keyed by their secure-storage key.
  static final _settingsSecrets =
      <
        String,
        (
          String Function(AppSettings),
          AppSettings Function(AppSettings, String),
        )
      >{
        SecretStore.aiApiKey: (
          (s) => s.aiApiKey,
          (s, v) => s.copyWith(aiApiKey: v),
        ),
        SecretStore.ttsApiKey: (
          (s) => s.ttsApiKey,
          (s, v) => s.copyWith(ttsApiKey: v),
        ),
      };

  /// Loads API keys and email passwords from secure storage, moving any still
  /// in the SQLite database (v1.3.0 and earlier) into it.
  Future<void> _loadSecretsAndMigrate() async {
    final stored = db.loadSettings();
    var live = stored;
    var dbCopy = stored;
    for (final MapEntry(:key, value: (read, write))
        in _settingsSecrets.entries) {
      var value = read(stored);
      if (value.isEmpty) {
        value = await _tryReadSecret(key) ?? '';
      } else if (await _tryWriteSecret(key, value)) {
        dbCopy = write(dbCopy, '');
      }
      if (value.isNotEmpty) _secretCache[key] = value;
      live = write(live, value);
    }
    (live, dbCopy) = _migrateLanToken(live, dbCopy);
    if (!identical(dbCopy, stored)) db.saveSettings(dbCopy);
    _settings = live;
    await _migrateEmailPasswords();
  }

  /// Replaces the public PIN every install shipped with. A phone that only
  /// sends to a PC keeps it (with a warning) until the PC shows its new PIN,
  /// so syncing doesn't break silently.
  (AppSettings, AppSettings) _migrateLanToken(
    AppSettings live,
    AppSettings db,
  ) {
    final token = live.lanSyncToken.trim();
    final zh = live.isZh;
    if (token == LanSyncService.legacyDefaultToken &&
        !live.lanSyncServerEnabled &&
        live.lanSyncTargetHost.trim().isNotEmpty) {
      _statusBanner = zh ? '安全提醒：局域网同步仍在使用旧的公开 PIN。请在电脑上查看新的 PIN 并填到这里。' : 'Security: LAN Sync still uses the old public PIN. Enter the new PIN shown on your PC.';
      return (live, db);
    }
    if (LanSyncService.isUsableToken(token)) return (live, db);
    final fresh = LanSyncService.generateToken();
    if (live.lanSyncServerEnabled) {
      _statusBanner = zh
          ? '为了安全，局域网同步 PIN 已更换为 $fresh，请在手机上更新。'
          : 'For security, your LAN Sync PIN changed to $fresh. Enter it on your phone.';
    }
    return (
      live.copyWith(lanSyncToken: fresh),
      db.copyWith(lanSyncToken: fresh),
    );
  }

  Future<void> _migrateEmailPasswords() async {
    for (final acc in db.getEmailAccounts()) {
      final key = SecretStore.emailPasswordKey(acc.id);
      if (acc.password.isEmpty) {
        final pw = await _tryReadSecret(key);
        if (pw != null && pw.isNotEmpty) _secretCache[key] = pw;
        continue;
      }
      _secretCache[key] = acc.password;
      if (await _tryWriteSecret(key, acc.password)) {
        db.upsertEmailAccount(acc.copyWith(password: ''));
      }
    }
  }

  Future<String?> _tryReadSecret(String key) async {
    try {
      return await secrets.read(key);
    } catch (e) {
      debugPrint('Secure storage read failed for $key: $e');
      return null;
    }
  }

  /// Writes a secret and reads it back. Returns false if secure storage isn't
  /// working, so the caller keeps its plain-text copy and nothing is lost.
  Future<bool> _tryWriteSecret(String key, String value) async {
    try {
      await secrets.write(key, value);
      return await secrets.read(key) == value;
    } catch (e) {
      debugPrint('Secure storage write failed for $key: $e');
      return false;
    }
  }

  Future<void> _deleteSecret(String key) async {
    _secretCache.remove(key);
    try {
      await secrets.delete(key);
    } catch (_) {}
  }

  List<EmailAccount> _loadEmailAccounts() => [
    for (final a in db.getEmailAccounts())
      switch (_secretCache[SecretStore.emailPasswordKey(a.id)]) {
        final pw? when a.password.isEmpty => a.copyWith(password: pw),
        _ => a,
      },
  ];

  /// Saves an account, keeping its password in secure storage only.
  Future<void> _persistEmailAccount(EmailAccount account) async {
    final key = SecretStore.emailPasswordKey(account.id);
    var dbCopy = account;
    if (account.password.isNotEmpty) {
      _secretCache[key] = account.password;
      if (await _tryWriteSecret(key, account.password)) {
        dbCopy = account.copyWith(password: '');
      }
    }
    db.upsertEmailAccount(dbCopy);
  }

  /// Saves settings, keeping API keys in secure storage only.
  Future<void> _persistSettings(AppSettings next) async {
    var dbCopy = next;
    for (final MapEntry(:key, value: (read, write))
        in _settingsSecrets.entries) {
      final value = read(next);
      if (value.isEmpty) {
        await _deleteSecret(key);
        continue;
      }
      _secretCache[key] = value;
      if (await _tryWriteSecret(key, value)) dbCopy = write(dbCopy, '');
    }
    db.saveSettings(dbCopy);
  }

  // ───────────────────────── Native events ─────────────────────────

  Future<void> _handleNativeEvent(Map<String, dynamic> event) async {
    switch (event['type']) {
      case 'notification':
        await _onNotification(event);
      case 'shared_text' || 'hotkey_capture':
        await _onQuickCapture(event);
      case 'alarm_fired':
        _onNativeAlarmFired(event['taskId'] as String? ?? '');
      case 'alarm_action':
        await _onAlarmAction(event);
    }
  }

  Future<void> _onNotification(Map<String, dynamic> event) async {
    final pkg = event['packageName'] as String? ?? '';
    final sender = (event['title'] as String? ?? '').trim();
    final body = (event['text'] as String? ?? '').trim();
    if (body.isEmpty && sender.isEmpty) return;

    final source = MessageSource.detectFromPlatformId(pkg);
    if (source != MessageSource.other &&
        !_settings.enabledSources.contains(source)) {
      return;
    }
    final ts = (event['timestamp'] as num?)?.toInt();
    final captured = await ingestRawMessage(
      source: source,
      sourcePackage: pkg,
      sender: sender.isEmpty ? source.label(zh: _zh) : sender,
      body: body,
      receivedAt: ts == null ? null : DateTime.fromMillisecondsSinceEpoch(ts),
      originDevice: Platform.operatingSystem,
    );
    if (captured != null) _forwardToPairedPc(captured);
  }

  /// Forwards a phone capture to the paired PC when LAN push is on.
  void _forwardToPairedPc(CapturedMessage message) {
    final host = _settings.lanSyncTargetHost;
    if (!_settings.lanSyncPushEnabled || host.trim().isEmpty) return;
    unawaited(
      lanSync.pushMessage(
        targetHost: host,
        targetPort: _settings.lanSyncTargetPort,
        token: _settings.lanSyncToken,
        message: message,
      ),
    );
  }

  Future<void> _onQuickCapture(Map<String, dynamic> event) async {
    final text = (event['text'] as String? ?? '').trim();
    if (text.isEmpty) return;
    final hint = event['sourceHint'] as String? ?? '';
    final detected = hint.isEmpty
        ? MessageSource.manual
        : MessageSource.detectFromPlatformId(hint);
    await ingestRawMessage(
      source: detected == MessageSource.other ? MessageSource.manual : detected,
      sender: event['type'] == 'hotkey_capture'
          ? _t('快捷键捕获', 'Quick Capture')
          : _t('系统分享', 'Shared Message'),
      body: text,
      originDevice: Platform.operatingSystem,
      forceCreateTask: true,
    );
    _statusBanner = _t(
      '已通过快捷捕获分析并生成提醒！',
      'Captured & analyzed message via quick capture!',
    );
    notifyListeners();
  }

  /// The Android system alarm rang this reminder; stop the in-app scheduler
  /// from ringing it a second time.
  void _onNativeAlarmFired(String taskId) {
    final task = db.getTaskById(taskId);
    final trigger = task?.triggerTime;
    if (task == null || task.alarmTriggered || trigger == null) return;
    final firedAt = DateTime.now().add(const Duration(minutes: 1));
    if (trigger.isAfter(firedAt)) return; // already rescheduled
    db.upsertTask(
      task.copyWith(alarmTriggered: true, updatedAt: DateTime.now()),
    );
    _refresh();
  }

  Future<void> _onAlarmAction(Map<String, dynamic> event) async {
    final taskId = event['taskId'] as String? ?? '';
    if (_activeCallTask?.id == taskId || taskId.startsWith(_demoCallPrefix)) {
      _clearActiveCall();
      notifyListeners();
    }
    final task = db.getTaskById(taskId);
    if (task == null) return;
    switch (event['action']) {
      case 'done':
        await markTaskDone(task.id);
      case 'dismiss':
        await dismissTask(task.id);
      case 'snooze':
        final mins =
            (event['minutes'] as num?)?.toInt() ??
            _settings.defaultSnoozeMinutes;
        final untilMs = (event['snoozeUntilMs'] as num?)?.toInt();
        await snoozeTask(
          task.id,
          Duration(minutes: mins),
          until: untilMs == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(untilMs),
          // The lock-screen call already re-armed the system alarm itself.
          rescheduleNative: untilMs == null,
        );
      case 'open_remark':
        _pendingEditTaskId = task.id;
        notifyListeners();
    }
  }

  Future<void> _handleLanSyncedMessage(CapturedMessage msg) => ingestRawMessage(
    source: msg.source,
    sourcePackage: msg.sourcePackage,
    sender: msg.sender,
    subject: msg.subject,
    body: msg.body,
    receivedAt: msg.receivedAt,
    originDevice: 'lan_sync (${msg.originDevice})',
  );

  // ───────────────────────── Windows watchers ─────────────────────────

  /// Resumes from the last notification read before the app closed, so
  /// messages that arrived meanwhile aren't skipped. The first launch just
  /// marks where Windows' notification list currently ends.
  Future<void> _startWindowsWatchers() async {
    final savedId = int.tryParse(db.getKv(_toastWatermarkKey) ?? '');
    if (savedId != null) {
      windowsToastReader.resumeFrom(savedId);
    } else {
      await windowsToastReader.pollNewNotifications(
        enabledSources: _settings.enabledSources,
      );
      _saveToastWatermark();
    }
    _every(const Duration(seconds: 4), _tickWindowsWatchers);
  }

  void _saveToastWatermark() {
    final id = windowsToastReader.lastRecordId;
    if (id == _savedToastWatermark) return;
    _savedToastWatermark = id;
    db.setKv(_toastWatermarkKey, '$id');
  }

  Future<void> _tickWindowsWatchers() async {
    if (!Platform.isWindows) return;
    if (_settings.watchWindowsNotifications) await _pollWindowsToasts();
    if (_settings.watchDesktopChatWindows) await _pollDesktopChatWindows();
    if (_settings.watchClipboardSmart) await _pollClipboard();
  }

  /// Windows Action Center notifications (`wpndatabase.db`).
  Future<void> _pollWindowsToasts() async {
    final toasts = await windowsToastReader.pollNewNotifications(
      enabledSources: _settings.enabledSources,
      isOwnNotice: nativeBridge.isOwnNotice,
    );
    for (final toast in toasts) {
      await ingestRawMessage(
        source: toast.source,
        sourcePackage: toast.appId,
        sender: toast.sender,
        body: toast.body,
        receivedAt: toast.arrivalTime,
        originDevice: 'windows_toast',
      );
    }
    _saveToastWatermark();
  }

  /// Read-only check of WeChat / QQ desktop window titles for unread badges
  /// such as "WeChat (3)", "微信 (2)" or "QQ - 1 new message".
  Future<void> _pollDesktopChatWindows() async {
    for (final w in await nativeBridge.getDesktopChatWindows()) {
      final cls = w['className'] ?? '';
      final title = (w['title'] ?? '').trim();
      if (title.isEmpty) continue;
      final prev = _lastDesktopWindowTitles[cls];
      _lastDesktopWindowTitles[cls] = title;
      if (prev == null || prev == title || !_unreadTitle.hasMatch(title)) {
        continue;
      }
      final src = MessageSource.detectFromPlatformId('$cls $title');
      if (!_settings.enabledSources.contains(src)) continue;
      await ingestRawMessage(
        source: src,
        sourcePackage: cls,
        sender: src.label(zh: _zh),
        subject: title,
        body: _t(
          '检测到桌面端有新未读消息：$title（选中文字复制后按 Ctrl+Alt+H 可立即提取时间并设闹钟）',
          'New unread activity detected on desktop: $title (Copy text + press Ctrl+Alt+H to extract exact time)',
        ),
        originDevice: 'windows_desktop',
      );
    }
  }

  /// Opt-in: picks up copied text only when it contains a clear time cue.
  Future<void> _pollClipboard() async {
    try {
      final text =
          (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
      if (text.length < 8 || text.length > 1500 || text == _lastClipboardText) {
        return;
      }
      _lastClipboardText = text;
      if (analyzer.localParser.extractDateTime(text, DateTime.now()) == null) {
        return;
      }
      await ingestRawMessage(
        source: MessageSource.manual,
        sender: _t('剪贴板智能识别', 'Smart Clipboard'),
        body: text,
        originDevice: 'windows_clipboard',
      );
    } catch (_) {}
  }

  // ───────────────────────── Email (IMAP) ─────────────────────────

  void _restartEmailPollTimer() {
    _emailPollTimer?.cancel();
    final mins = _settings.emailPollIntervalMinutes.clamp(1, 60);
    _emailPollTimer = Timer.periodic(Duration(minutes: mins), (_) {
      if (_emailAccounts.any((a) => a.enabled)) pollAllEmailsNow();
    });
  }

  Future<void> pollAllEmailsNow() async {
    if (_isSyncingEmails) return;
    final enabled = _emailAccounts.where((a) => a.enabled).toList();
    if (enabled.isEmpty) return;
    _isSyncingEmails = true;
    notifyListeners();
    try {
      for (final acc in enabled) {
        await _syncEmailAccount(acc);
      }
      _emailAccounts = _loadEmailAccounts();
    } finally {
      _isSyncingEmails = false;
      notifyListeners();
    }
  }

  Future<void> _syncEmailAccount(EmailAccount acc) async {
    try {
      final (emails, maxUid) = await emailService.fetchNewEmails(acc);
      var imported = 0;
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
      await _updateEmailStatus(
        acc.id,
        _t('同步成功（新增 $imported 封）', 'Synced OK ($imported new)'),
        // Only advance the UID if the account still points at the same inbox.
        lastSeenUid: (current) =>
            current.imapHost == acc.imapHost && current.email == acc.email
            ? maxUid
            : current.lastSeenUid,
      );
    } catch (e) {
      await _updateEmailStatus(acc.id, _t('同步出错：$e', 'Error: $e'));
    }
  }

  /// Re-reads the account (it may have been edited or deleted while syncing)
  /// and records the result of the sync on it.
  Future<void> _updateEmailStatus(
    String id,
    String status, {
    int Function(EmailAccount current)? lastSeenUid,
  }) async {
    final current = _loadEmailAccounts().where((a) => a.id == id).firstOrNull;
    if (current == null) return;
    await _persistEmailAccount(
      current.copyWith(
        lastSeenUid: lastSeenUid?.call(current),
        lastCheckedAt: DateTime.now(),
        lastStatus: status,
      ),
    );
  }

  Future<void> saveEmailAccount(EmailAccount account) async {
    await _persistEmailAccount(account);
    _emailAccounts = _loadEmailAccounts();
    notifyListeners();
  }

  Future<void> deleteEmailAccount(String id) async {
    db.deleteEmailAccount(id);
    await _deleteSecret(SecretStore.emailPasswordKey(id));
    _emailAccounts = _loadEmailAccounts();
    notifyListeners();
  }

  // ───────────────────────── Message ingestion ─────────────────────────

  /// Saves a message from any source (skipping recent duplicates), analyzes it,
  /// and creates a reminder with an alarm when it looks useful.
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
    final hash = AnalyzerService.buildDedupeHash(
      source: source,
      sender: sender,
      subject: subject,
      body: body,
      receivedAt: ts,
    );
    if (!skipDedupe &&
        db.hasRecentMessageHash(hash, ts, AnalyzerService.dedupeWindow)) {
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
    final useful = analysis.isUseful || forceCreateTask;
    String? taskId;
    if (useful) {
      final task = _newTaskFromAnalysis(
        analysis,
        source: source,
        sender: sender,
        originalMessage: subject.isEmpty ? body : '$subject\n$body',
        messageId: msgId,
        promoteSilent: forceCreateTask,
      );
      taskId = task.id;
      db.upsertTask(task);
      await _scheduleNativeAlarm(task);
    }

    final captured = CapturedMessage(
      id: msgId,
      dedupeHash: hash,
      source: source,
      sourcePackage: sourcePackage,
      sender: sender,
      subject: subject,
      body: body,
      receivedAt: ts,
      originDevice: originDevice,
      isUseful: useful,
      importanceScore: analysis.importanceScore,
      analysisSummary: analysis.reason,
      analysisEngine: analysis.engine,
      linkedTaskId: taskId,
    );
    db.upsertMessage(captured);
    _refresh();
    return captured;
  }

  /// A message about something already over (an old email, a notification
  /// read late) is saved as a reminder but doesn't ring or count as missed.
  ReminderTask _newTaskFromAnalysis(
    MessageAnalysisResult analysis, {
    required MessageSource source,
    required String sender,
    required String originalMessage,
    required String messageId,
    required bool promoteSilent,
  }) {
    final now = DateTime.now();
    final trigger = analysis.triggerTime;
    return ReminderTask(
      id: _uuid.v4(),
      title: analysis.suggestedTitle,
      remark: analysis.suggestedRemark,
      source: source,
      sender: sender,
      originalMessage: originalMessage,
      sourceMessageId: messageId,
      eventTime: analysis.eventTime,
      triggerTime: trigger,
      alertMode: promoteSilent
          ? _noticeAtLeast(analysis.alertMode)
          : analysis.alertMode,
      importanceScore: analysis.importanceScore,
      category: analysis.category,
      status: TaskStatus.pending,
      alarmTriggered:
          trigger != null && now.difference(trigger) > missedAlarmGrace,
      createdAt: now,
      updatedAt: now,
    );
  }

  static AlertMode _noticeAtLeast(AlertMode m) =>
      m == AlertMode.silent ? AlertMode.notice : m;

  /// Re-analyzes a message (optionally forcing AI) and creates or refreshes
  /// its reminder, keeping any remark the user already wrote.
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
    final linkedId = msg.linkedTaskId;
    final existing = linkedId == null ? null : db.getTaskById(linkedId);
    final base =
        existing ??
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
        );
    final task = base.copyWith(
      title: analysis.suggestedTitle,
      remark: base.remark.isNotEmpty && existing != null
          ? base.remark
          : analysis.suggestedRemark,
      eventTime: analysis.eventTime,
      triggerTime: analysis.triggerTime,
      alertMode: _noticeAtLeast(analysis.alertMode),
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
    await _scheduleNativeAlarm(task);
    _refresh();
    return task;
  }

  void deleteMessage(String id) {
    db.deleteMessage(id);
    _refresh();
  }

  /// Removes low-priority messages and resets the dedupe caches, so repeated
  /// test messages are captured again.
  int clearNoiseMessages() {
    final maxScore = (_settings.noticeThresholdScore - 1).clamp(0, 99);
    final removed = db.clearLowPriorityMessages(maxScore: maxScore);
    _lastClipboardText = '';
    _lastDesktopWindowTitles.clear();
    unawaited(nativeBridge.clearNotificationDedupe());
    _refresh();
    return removed;
  }

  /// Deletes captured messages older than the retention setting (messages
  /// linked to a reminder are kept). Runs at startup and then once a day.
  int pruneOldMessages({DateTime? now}) {
    final at = now ?? DateTime.now();
    _lastMessagePrune = at;
    final days = _settings.messageRetentionDays;
    if (days <= 0) return 0;
    final removed = db.deleteMessagesOlderThan(
      at.subtract(Duration(days: days)),
    );
    if (removed > 0) _refresh();
    return removed;
  }

  // ───────────────────────── Reminders ─────────────────────────

  Future<void> saveTask(ReminderTask task) async {
    final updated = task.copyWith(updatedAt: DateTime.now());
    db.upsertTask(updated);
    if (updated.isActive) {
      await _scheduleNativeAlarm(updated);
    } else {
      await nativeBridge.cancelNativeAlarm(updated.id);
    }
    _refresh();
  }

  Future<void> markTaskDone(String taskId) =>
      _closeTask(taskId, TaskStatus.done);

  Future<void> dismissTask(String taskId) =>
      _closeTask(taskId, TaskStatus.dismissed);

  Future<void> _closeTask(String taskId, TaskStatus status) async {
    final existing = db.getTaskById(taskId);
    if (existing == null) return;
    await nativeBridge.cancelNativeAlarm(taskId);
    await _hangUpIfRinging(taskId);
    db.upsertTask(
      existing.copyWith(
        status: status,
        alarmTriggered: true,
        updatedAt: DateTime.now(),
      ),
    );
    _refresh();
  }

  /// Snoozes a reminder by [delay], or until [until] when the snooze was
  /// chosen earlier on the Android lock-screen call (so a late drain of that
  /// event doesn't push the reminder further out).
  Future<void> snoozeTask(
    String taskId,
    Duration delay, {
    DateTime? until,
    bool userInitiated = true,
    bool rescheduleNative = true,
  }) async {
    final existing = db.getTaskById(taskId);
    if (existing == null) return;
    if (userInitiated) _autoSnoozeCounts.remove(taskId);
    await _hangUpIfRinging(taskId);
    final updated = existing.copyWith(
      status: TaskStatus.snoozed,
      triggerTime: until ?? DateTime.now().add(delay),
      alarmTriggered: false,
      updatedAt: DateTime.now(),
    );
    db.upsertTask(updated);
    if (rescheduleNative) await _scheduleNativeAlarm(updated);
    _refresh();
  }

  Future<void> deleteTask(String taskId) async {
    await nativeBridge.cancelNativeAlarm(taskId);
    await _hangUpIfRinging(taskId);
    db.deleteTask(taskId);
    _refresh();
  }

  // ───────────────────────── Scheduler ─────────────────────────

  Future<void> _tickReminderScheduler() async {
    final last = _lastMessagePrune;
    if (last == null ||
        DateTime.now().difference(last) > const Duration(days: 1)) {
      pruneOldMessages();
    }
    if (_activeCallTask == null) await runReminderSchedulerTick(DateTime.now());
  }

  /// One pass of the in-app reminder scheduler. Public for tests.
  ///
  /// * Due reminders ring (call) or show a notice, one call at a time.
  /// * Reminders more than [missedAlarmGrace] late are summarised in a single
  ///   "missed" notice instead of ringing back to back.
  /// * On Android the native alarm owns ringing; this is only a fallback
  ///   after [androidNativeFallbackDelay].
  @visibleForTesting
  Future<void> runReminderSchedulerTick(DateTime now) async {
    final missed = <ReminderTask>[];
    final notices = <ReminderTask>[];
    ReminderTask? toRing;

    for (final task in _tasks) {
      final trigger = task.triggerTime;
      if (!task.isActive ||
          task.alarmTriggered ||
          trigger == null ||
          trigger.isAfter(now) ||
          task.alertMode == AlertMode.silent) {
        continue;
      }
      final lateBy = now.difference(trigger);
      if (lateBy > missedAlarmGrace) {
        missed.add(task);
      } else if (Platform.isAndroid && lateBy < androidNativeFallbackDelay) {
        continue; // give the system alarm a chance to ring and report back
      } else if (task.alertMode == AlertMode.call) {
        toRing ??= task;
      } else {
        notices.add(task);
      }
    }
    if (missed.isEmpty && notices.isEmpty && toRing == null) return;

    for (final task in [...missed, ...notices, ?toRing]) {
      db.upsertTask(task.copyWith(alarmTriggered: true, updatedAt: now));
    }
    _reload();

    if (missed.isNotEmpty) await _showMissedRemindersNotice(missed);
    for (final task in notices) {
      await _showTaskNotice(task);
    }
    if (toRing != null) {
      await triggerCallAlarmForTask(
        toRing.copyWith(alarmTriggered: true, updatedAt: now),
      );
    }
    notifyListeners();
  }

  Future<void> _showTaskNotice(ReminderTask task) async {
    await nativeBridge.showStandardNotice(
      title: '${task.source.label(zh: _zh)} · ${task.title}',
      body: task.remark.isNotEmpty ? task.remark : task.originalMessage,
      taskId: task.id,
    );
    if (_settings.effectiveAutoSpeak && Platform.isWindows) {
      await _speakTask(task);
    }
  }

  Future<void> _showMissedRemindersNotice(List<ReminderTask> missed) async {
    final n = missed.length;
    final titles = missed.take(5).map((t) => '• ${t.title}').join('\n');
    final more = n > 5 ? _t('\n…还有 ${n - 5} 条', '\n…and ${n - 5} more') : '';
    final headline = 'You missed $n reminder${n == 1 ? '' : 's'}';
    _statusBanner = _t('你错过了 $n 条提醒', headline);
    await nativeBridge.showStandardNotice(
      title: _t('错过了 $n 条提醒', headline),
      body: '$titles$more',
      taskId: 'missed-summary',
    );
  }

  String _eventTimeText(ReminderTask task) {
    final dt = task.eventTime ?? task.triggerTime;
    return dt == null ? '' : DateFormat('yyyy-MM-dd HH:mm').format(dt);
  }

  /// Arms the Android system alarm for a future, non-silent reminder.
  Future<void> _scheduleNativeAlarm(ReminderTask task) async {
    final trigger = task.triggerTime;
    if (!Platform.isAndroid ||
        !task.isActive ||
        trigger == null ||
        task.alertMode == AlertMode.silent ||
        !trigger.isAfter(DateTime.now())) {
      return;
    }
    final script = SpeechScriptBuilder.buildCallScript(task, uiZh: _zh);
    await nativeBridge.scheduleNativeAlarm(
      taskId: task.id,
      title: task.title,
      remark: task.remark,
      originalMessage: task.originalMessage,
      eventTimeText: _eventTimeText(task),
      spokenText: script.text,
      spokenLang: script.languageCode,
      sourceLabel: task.source.label(zh: _zh),
      sender: task.sender,
      triggerAtMs: trigger.millisecondsSinceEpoch,
      isCallStyle: task.alertMode == AlertMode.call,
      playRingtone: _settings.effectivePlayRingtone,
      speakAloud: _settings.effectiveAutoSpeak,
      vibrate: _settings.effectiveVibrate,
      languageCode: _settings.languageCode,
    );
  }

  // ───────────────────────── Call-style alarm ─────────────────────────

  void _clearActiveCall() {
    _activeCallTask = null;
    _callTimeoutTimer?.cancel();
    _callTimeoutTimer = null;
  }

  Future<void> _hangUpIfRinging(String taskId) async {
    if (_activeCallTask?.id != taskId) return;
    _clearActiveCall();
    await nativeBridge.stopCallAlert();
  }

  /// An in-app (Windows) call rang for [callRingTimeout] unanswered: stop
  /// ringing and snooze, up to [maxAutoSnoozes] times, then report it missed.
  Future<void> _onCallRingTimeout(String taskId) async {
    final task = _activeCallTask;
    if (task?.id != taskId) return;
    if (taskId.startsWith(_demoCallPrefix)) return stopActiveCallOverlay();

    final count = (_autoSnoozeCounts[taskId] ?? 0) + 1;
    if (count <= maxAutoSnoozes) {
      _autoSnoozeCounts[taskId] = count;
      return snoozeTask(taskId, autoSnoozeDelay, userInitiated: false);
    }
    _autoSnoozeCounts.remove(taskId);
    _clearActiveCall();
    await nativeBridge.stopCallAlert();
    await _showMissedRemindersNotice([task!]);
    notifyListeners();
  }

  /// Rings the full-screen call alarm for [task] right away. Android shows its
  /// native CallAlarmActivity (which handles its own timeout); other platforms
  /// show the Flutter CallAlarmOverlay.
  Future<void> triggerCallAlarmForTask(ReminderTask task) async {
    _clearActiveCall();
    if (!Platform.isAndroid) {
      _activeCallTask = task;
      _callTimeoutTimer = Timer(
        callRingTimeout,
        () => _onCallRingTimeout(task.id),
      );
    }
    notifyListeners();

    final script = SpeechScriptBuilder.buildCallScript(task, uiZh: _zh);
    await nativeBridge.triggerImmediateCallAlarm(
      taskId: task.id,
      title: task.title,
      remark: task.remark,
      originalMessage: task.originalMessage,
      eventTimeText: _eventTimeText(task),
      spokenText: script.text,
      spokenLang: script.languageCode,
      neuralAudioPath: _settings.effectiveAutoSpeak
          ? await _neuralWav(script.text)
          : null,
      sourceLabel: task.source.label(zh: _zh),
      sender: task.sender,
      playRingtone: _settings.effectivePlayRingtone,
      speakAloud: _settings.effectiveAutoSpeak,
      vibrate: _settings.effectiveVibrate,
      languageCode: _settings.languageCode,
      windowsWavPath: _windowsWavPath,
    );
  }

  /// Rings a made-up sample call after [delay] (so the screen can be locked
  /// first). Answering or ignoring it never changes a real reminder.
  Future<void> triggerTestCallAlarm({
    Duration delay = const Duration(seconds: 5),
  }) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    final now = DateTime.now();
    await triggerCallAlarmForTask(
      ReminderTask(
        id: '$_demoCallPrefix${now.millisecondsSinceEpoch}',
        title: _t(
          '产品项目评审会议（10分钟后开始）',
          'Product Review Meeting (Starts in 10 min)',
        ),
        remark: _t(
          '记得带上 Q4 进度 PPT，并在腾讯会议提前 5 分钟入会。',
          'Bring Q4 roadmap slides and join the Zoom call 5 minutes early.',
        ),
        source: MessageSource.wechat,
        sender: _t('王经理 (微信)', 'Alex Manager (WeChat)'),
        originalMessage: _t(
          '大家明天下午3点准时开产品评审会，别忘了准备进度PPT。',
          'Reminder: Product review meeting tomorrow at 3:00 PM sharp. Please bring Q4 slides.',
        ),
        eventTime: now.add(const Duration(minutes: 10)),
        triggerTime: now,
        alertMode: AlertMode.call,
        importanceScore: 95,
        category: TaskCategory.meeting,
        status: TaskStatus.pending,
        alarmTriggered: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<void> stopActiveCallOverlay() async {
    _clearActiveCall();
    await nativeBridge.stopCallAlert();
    notifyListeners();
  }

  Future<void> speakActiveCallAgain() async {
    final task = _activeCallTask;
    if (task != null) await _speakTask(task);
  }

  /// Reads a reminder's title, time, remark and original message aloud.
  Future<void> _speakTask(ReminderTask task) async {
    final script = SpeechScriptBuilder.buildCallScript(task, uiZh: _zh);
    await nativeBridge.speakText(
      script.text,
      languageCode: script.languageCode,
      audioFilePath: await _neuralWav(script.text),
    );
  }

  Future<String?> _neuralWav(String text) async =>
      _settings.isNeuralTtsConfigured
      ? speechService.synthesizeNeuralWav(text: text, settings: _settings)
      : null;

  // ───────────────────────── Settings ─────────────────────────

  Future<void> updateSettings(AppSettings next) async {
    final prev = _settings;
    final lanChanged =
        next.lanSyncServerEnabled != prev.lanSyncServerEnabled ||
        next.lanSyncPort != prev.lanSyncPort ||
        next.lanSyncToken != prev.lanSyncToken;
    final channelChanged = next.updateChannel != prev.updateChannel;
    // Android alarms carry these with them, so re-arm scheduled ones on change.
    final alarmStyleChanged =
        next.alarmSoundMode != prev.alarmSoundMode ||
        next.enableVoiceReadout != prev.enableVoiceReadout ||
        next.languageCode != prev.languageCode;

    _settings = next;
    if (channelChanged) {
      _latestUpdate = null;
      if (!_updateProgress.isBusy) {
        _updateProgress = const InAppUpdateProgress();
      }
    }
    await _persistSettings(next);
    if (next.messageRetentionDays != prev.messageRetentionDays) {
      pruneOldMessages();
    }
    notifyListeners();
    await _applyPlatformConfigurations();

    if (alarmStyleChanged) {
      for (final task in activeTasks.where((t) => !t.alarmTriggered)) {
        await _scheduleNativeAlarm(task);
      }
    }
    if (lanChanged) await _restartLanServer();
    if (next.emailPollIntervalMinutes != prev.emailPollIntervalMinutes) {
      _restartEmailPollTimer();
    }
    if (channelChanged && !_inMemoryMode) unawaited(checkForUpdates());
  }

  Future<void> _restartLanServer() async {
    if (_settings.lanSyncServerEnabled) {
      await _startLanServer();
    } else {
      await lanSync.stopServer();
      _lanServerError = null;
    }
    notifyListeners();
  }
}
