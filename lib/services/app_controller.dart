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
import 'native_platform_bridge.dart';
import 'ringtone_generator.dart';
import 'speech_service.dart';
import 'secret_store.dart';
import 'update_service.dart';
import 'windows_toast_reader.dart';

/// Central application controller coordinating storage, platform capture engines,
/// IMAP email polling, LAN sync, hybrid message analysis, GitHub updates, speech, and call-style alarms.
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
  final Uuid _uuid = const Uuid();

  AppSettings _settings = const AppSettings();
  List<CapturedMessage> _messages = [];
  List<ReminderTask> _tasks = [];
  List<EmailAccount> _emailAccounts = [];
  PlatformPermissionStatus _platformStatus = const PlatformPermissionStatus();
  TtsDiagnostics _ttsDiagnostics = const TtsDiagnostics();
  List<String> _localLanIps = [];

  UpdateCheckResult? _latestUpdate;
  InAppUpdateProgress _updateProgress = const InAppUpdateProgress();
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
  Timer? _callTimeoutTimer;
  final Map<String, int> _autoSnoozeCounts = {};
  bool _initialized = false;
  bool _inMemoryMode = false;

  final SecretStore? _secretsOverride;
  late final SecretStore secrets;

  /// Passwords / API key read from [secrets] at startup, keyed like the store.
  final Map<String, String> _secretCache = {};

  /// Reminders more than this late (app closed, PC asleep, phone off) are
  /// summarised in one notice instead of ringing one call after another.
  static const Duration missedAlarmGrace = Duration(minutes: 10);

  /// On Android the system AlarmManager rings reminders itself. The in-app
  /// scheduler only steps in as a fallback once this much time has passed
  /// without the native alarm reporting that it fired.
  static const Duration androidNativeFallbackDelay = Duration(seconds: 30);

  /// An unanswered call alarm stops ringing after this long and snoozes.
  static const Duration callRingTimeout = Duration(seconds: 60);
  static const Duration autoSnoozeDelay = Duration(minutes: 5);
  static const int maxAutoSnoozes = 3;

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
  })  : _secretsOverride = secrets,
        db = db ?? DatabaseService(),
        analyzer = analyzer ?? AnalyzerService(),
        emailService = emailService ?? ImapEmailService(),
        lanSync = lanSync ?? LanSyncService(),
        nativeBridge = nativeBridge ?? NativePlatformBridge(),
        windowsToastReader = windowsToastReader ?? WindowsToastReader(),
        updateService = updateService ?? UpdateService(),
        appUpdater = appUpdater ?? AppUpdaterService(),
        speechService = speechService ?? SpeechService();

  // -------------------- Public Getters --------------------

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
  String? _lanServerError;

  Future<void> _startLanServer() async {
    final (ok, message) = await lanSync.startServer(
      port: _settings.lanSyncPort,
      token: _settings.lanSyncToken,
      zh: _settings.isZh,
    );
    _lanServerError = ok ? null : message;
  }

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
    _inMemoryMode = inMemory;

    if (inMemory) {
      // Tests may hand in a database they already opened and filled.
      if (!db.isOpen) db.openInMemory();
    } else {
      await db.open();
    }

    secrets = _secretsOverride ??
        (inMemory ? MemorySecretStore() : PlatformSecretStore());
    await _loadSecretsAndMigrate();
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
        // Periodic lightweight drain safety-net in case EventChannel pauses in background
        _androidDrainTimer = Timer.periodic(
          const Duration(seconds: 3),
          (_) => drainAndroidPendingEvents(),
        );
      }

      // Wire LAN sync callback & start server if enabled
      lanSync.onMessageReceived = _handleLanSyncedMessage;
      if (_settings.lanSyncServerEnabled) {
        await _startLanServer();
      }

      // Start background timers
      _schedulerTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _tickReminderScheduler(),
      );

      if (Platform.isWindows) {
        // Pick up from the last notification read before the app closed, so
        // messages that arrived meanwhile aren't skipped. The first launch
        // just marks where Windows' notification list currently ends.
        final savedToastId = int.tryParse(db.getKv(_toastWatermarkKey) ?? '');
        if (savedToastId != null) {
          windowsToastReader.resumeFrom(savedToastId);
        } else {
          await windowsToastReader.pollNewNotifications(
            enabledSources: _settings.enabledSources,
          );
          _saveToastWatermark();
        }
        _windowsWatcherTimer = Timer.periodic(
          const Duration(seconds: 4),
          (_) => _tickWindowsWatchers(),
        );
      }

      _restartEmailPollTimer();
      // Check mail soon after launch instead of waiting a full interval.
      Future<void>.delayed(const Duration(seconds: 5), () {
        if (_initialized && _emailAccounts.any((a) => a.enabled)) {
          unawaited(pollAllEmailsNow());
        }
      });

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
      final result = await updateService.checkGitHub(
        channel: _settings.updateChannel,
      );
      _latestUpdate = result;
      if (!_updateProgress.isBusy &&
          _updateProgress.targetTag != null &&
          _updateProgress.targetTag != result.latestReleaseTag) {
        _updateProgress = const InAppUpdateProgress();
      }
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

  /// Downloads, verifies (header + SHA-256), and launches the native in-app installer
  /// for the latest Release / Pre-release package (`.apk` on Android, `-setup.exe` on Windows).
  Future<NativeInstallStatus> startInAppUpdate() async {
    final upd = _latestUpdate;
    if (upd == null || !upd.canInstallInApp || upd.directDownloadUrl == null) {
      await openUpdateDownload();
      return NativeInstallStatus.unsupported;
    }
    if (_updateProgress.isBusy) {
      return NativeInstallStatus.launched;
    }

    final url = upd.directDownloadUrl!;
    final fileName = (upd.directDownloadFileName ?? '').trim().isNotEmpty
        ? upd.directDownloadFileName!.trim()
        : Uri.parse(url).pathSegments.last;

    try {
      final pkgFile = await appUpdater.downloadAndVerifyPackage(
        downloadUrl: url,
        fileName: fileName,
        targetTag: upd.latestReleaseTag,
        onProgress: (prog) {
          _updateProgress = prog;
          notifyListeners();
        },
      );

      _updateProgress = _updateProgress.copyWith(
        stage: InAppUpdateStage.installing,
        filePath: pkgFile.path,
        clearError: true,
      );
      notifyListeners();

      final installRes = await nativeBridge.installUpdatePackage(pkgFile.path);
      if (installRes.status == NativeInstallStatus.launched) {
        _updateProgress = _updateProgress.copyWith(
          stage: InAppUpdateStage.completed,
          filePath: pkgFile.path,
          clearError: true,
        );
      } else if (installRes.status == NativeInstallStatus.permissionRequired) {
        _updateProgress = _updateProgress.copyWith(
          stage: InAppUpdateStage.permissionRequired,
          filePath: pkgFile.path,
          clearError: true,
        );
      } else {
        _updateProgress = _updateProgress.copyWith(
          stage: InAppUpdateStage.failed,
          filePath: pkgFile.path,
          errorMessage: installRes.message ?? 'Installer launch failed',
        );
      }
      notifyListeners();
      return installRes.status;
    } catch (e) {
      _updateProgress = _updateProgress.copyWith(
        stage: InAppUpdateStage.failed,
        targetTag: upd.latestReleaseTag,
        errorMessage: '$e',
      );
      notifyListeners();
      return NativeInstallStatus.error;
    }
  }

  Future<bool> openInstallPermissionSettings() async {
    return nativeBridge.openInstallPermissionSettings();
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
    _callTimeoutTimer?.cancel();
    lanSync.stopServer();
    nativeBridge.dispose();
    db.close();
    super.dispose();
  }

  void _reloadFromDb() {
    _messages = db.getMessages(limit: 250);
    _tasks = db.getTasks(limit: 300);
    _emailAccounts = _loadEmailAccounts();
  }

  // -------------------- Secrets (passwords & API key) --------------------

  /// Settings fields that hold secrets, with the secure-storage key for each.
  static final Map<String, (String Function(AppSettings), AppSettings Function(AppSettings, String))>
      _settingsSecrets = {
    SecretStore.aiApiKey: (
      (st) => st.aiApiKey,
      (st, v) => st.copyWith(aiApiKey: v),
    ),
    SecretStore.ttsApiKey: (
      (st) => st.ttsApiKey,
      (st, v) => st.copyWith(ttsApiKey: v),
    ),
  };

  /// Reads the API keys and email passwords from secure storage, and moves any
  /// still sitting in the SQLite database (v1.3.0 and earlier) into it.
  Future<void> _loadSecretsAndMigrate() async {
    var stored = db.loadSettings();
    var inMemory = stored;
    var dbCopy = stored;
    var dbChanged = false;
    for (final entry in _settingsSecrets.entries) {
      final (getValue, setValue) = entry.value;
      var value = getValue(stored);
      if (value.isNotEmpty) {
        if (await _tryWriteSecret(entry.key, value)) {
          dbCopy = setValue(dbCopy, '');
          dbChanged = true;
        }
      } else {
        value = await _tryReadSecret(entry.key) ?? '';
      }
      if (value.isNotEmpty) _secretCache[entry.key] = value;
      inMemory = setValue(inMemory, value);
    }

    // Replace the PIN that every install shipped with (it's public). A phone
    // that only sends to a PC keeps it until the PC shows its new PIN, so
    // syncing doesn't break silently; the phone gets a warning instead.
    final token = inMemory.lanSyncToken.trim();
    final phoneOnlyPairedWithLegacy =
        token == LanSyncService.legacyDefaultToken &&
            !inMemory.lanSyncServerEnabled &&
            inMemory.lanSyncTargetHost.trim().isNotEmpty;
    if (phoneOnlyPairedWithLegacy) {
      _statusBanner = inMemory.isZh
          ? '安全提醒：局域网同步仍在使用旧的公开 PIN。请在电脑上查看新的 PIN 并填到这里。'
          : 'Security: LAN Sync still uses the old public PIN. Enter the new PIN shown on your PC.';
    } else if (!LanSyncService.isUsableToken(token)) {
      final fresh = LanSyncService.generateToken();
      inMemory = inMemory.copyWith(lanSyncToken: fresh);
      dbCopy = dbCopy.copyWith(lanSyncToken: fresh);
      dbChanged = true;
      if (inMemory.lanSyncServerEnabled) {
        _statusBanner = inMemory.isZh
            ? '为了安全，局域网同步 PIN 已更换为 $fresh，请在手机上更新。'
            : 'For security, your LAN Sync PIN changed to $fresh. Enter it on your phone.';
      }
    }

    if (dbChanged) db.saveSettings(dbCopy);
    _settings = inMemory;

    for (final acc in db.getEmailAccounts()) {
      final key = SecretStore.emailPasswordKey(acc.id);
      if (acc.password.isNotEmpty) {
        _secretCache[key] = acc.password;
        if (await _tryWriteSecret(key, acc.password)) {
          db.upsertEmailAccount(acc.copyWith(password: ''));
        }
      } else {
        final pw = await _tryReadSecret(key);
        if (pw != null && pw.isNotEmpty) _secretCache[key] = pw;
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

  /// Writes a secret and reads it back. Returns false (and leaves the caller to
  /// keep its plain-text copy) if secure storage isn't working on this device,
  /// so a password is never lost.
  Future<bool> _tryWriteSecret(String key, String value) async {
    try {
      await secrets.write(key, value);
      return await secrets.read(key) == value;
    } catch (e) {
      debugPrint('Secure storage write failed for $key: $e');
      return false;
    }
  }

  List<EmailAccount> _loadEmailAccounts() {
    return db.getEmailAccounts().map((a) {
      final pw = _secretCache[SecretStore.emailPasswordKey(a.id)];
      return (pw != null && a.password.isEmpty) ? a.copyWith(password: pw) : a;
    }).toList();
  }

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
    for (final entry in _settingsSecrets.entries) {
      final (getValue, setValue) = entry.value;
      final value = getValue(next);
      if (value.isEmpty) {
        _secretCache.remove(entry.key);
        try {
          await secrets.delete(entry.key);
        } catch (_) {}
      } else {
        _secretCache[entry.key] = value;
        if (await _tryWriteSecret(entry.key, value)) {
          dbCopy = setValue(dbCopy, '');
        }
      }
    }
    db.saveSettings(dbCopy);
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
    } else if (type == 'alarm_fired') {
      // The Android system alarm rang this reminder; stop the in-app
      // scheduler from ringing it a second time.
      final taskId = event['taskId'] as String? ?? '';
      final task = db.getTaskById(taskId);
      if (task == null || task.alarmTriggered || task.triggerTime == null) {
        return;
      }
      final firedAt = DateTime.now().add(const Duration(minutes: 1));
      if (task.triggerTime!.isAfter(firedAt)) return; // already rescheduled
      db.upsertTask(task.copyWith(alarmTriggered: true, updatedAt: DateTime.now()));
      _reloadFromDb();
      notifyListeners();
    } else if (type == 'alarm_action') {
      final action = event['action'] as String? ?? '';
      final taskId = event['taskId'] as String? ?? '';
      if (_activeCallTask?.id == taskId || taskId.startsWith('demo-call-')) {
        _clearActiveCall();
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
        final untilMs = (event['snoozeUntilMs'] as num?)?.toInt();
        await snoozeTask(
          task.id,
          Duration(minutes: mins),
          until: untilMs != null
              ? DateTime.fromMillisecondsSinceEpoch(untilMs)
              : null,
          // The lock-screen call already re-armed the system alarm itself.
          rescheduleNative: untilMs == null,
        );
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

  static const String _toastWatermarkKey = 'windows_toast_last_record_id';
  int _savedToastWatermark = -1;

  void _saveToastWatermark() {
    final id = windowsToastReader.lastRecordId;
    if (id == _savedToastWatermark) return;
    _savedToastWatermark = id;
    db.setKv(_toastWatermarkKey, '$id');
  }

  Future<void> _tickWindowsWatchers() async {
    if (!Platform.isWindows) return;

    // 1. Windows 10/11 Action Center Notification DB (`wpndatabase.db`)
    if (_settings.watchWindowsNotifications) {
      final toasts = await windowsToastReader.pollNewNotifications(
        enabledSources: _settings.enabledSources,
        isOwnNotice: nativeBridge.isOwnNotice,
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
      _saveToastWatermark();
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
          // Re-read the account: it may have been edited while syncing.
          final current = _currentEmailAccount(acc.id);
          if (current == null) continue; // deleted during sync
          final updated = current.copyWith(
            lastSeenUid: current.imapHost == acc.imapHost &&
                    current.email == acc.email
                ? maxUid
                : current.lastSeenUid,
            lastCheckedAt: DateTime.now(),
            lastStatus: _settings.isZh
                ? '同步成功（新增 $imported 封）'
                : 'Synced OK ($imported new)',
          );
          await _persistEmailAccount(updated);
        } catch (e) {
          final current = _currentEmailAccount(acc.id);
          if (current == null) continue;
          final updated = current.copyWith(
            lastCheckedAt: DateTime.now(),
            lastStatus: _settings.isZh ? '同步出错：$e' : 'Error: $e',
          );
          await _persistEmailAccount(updated);
        }
      }
      _emailAccounts = _loadEmailAccounts();
    } finally {
      _isSyncingEmails = false;
      notifyListeners();
    }
  }

  EmailAccount? _currentEmailAccount(String id) {
    for (final a in _loadEmailAccounts()) {
      if (a.id == id) return a;
    }
    return null;
  }

  Future<void> saveEmailAccount(EmailAccount account) async {
    await _persistEmailAccount(account);
    _emailAccounts = _loadEmailAccounts();
    notifyListeners();
  }

  Future<void> deleteEmailAccount(String id) async {
    db.deleteEmailAccount(id);
    final key = SecretStore.emailPasswordKey(id);
    _secretCache.remove(key);
    try {
      await secrets.delete(key);
    } catch (_) {}
    _emailAccounts = _loadEmailAccounts();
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

    if (!skipDedupe &&
        db.hasRecentMessageHash(dedupeHash, ts, AnalyzerService.dedupeWindow)) {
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
      // A message about something that is already over (an old email, a
      // notification read late) is saved as a reminder but doesn't ring or
      // show up as "missed".
      final alreadyOver = analysis.triggerTime != null &&
          now.difference(analysis.triggerTime!) > missedAlarmGrace;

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
        alarmTriggered: alreadyOver,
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
    final updated = task.copyWith(updatedAt: DateTime.now());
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
      _clearActiveCall();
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
    if (_activeCallTask?.id == taskId) {
      _clearActiveCall();
      await nativeBridge.stopCallAlert();
    }
    final nextTrigger = until ?? DateTime.now().add(delay);
    final updated = existing.copyWith(
      status: TaskStatus.snoozed,
      triggerTime: nextTrigger,
      alarmTriggered: false,
      updatedAt: DateTime.now(),
    );
    db.upsertTask(updated);
    if (rescheduleNative) await _schedulePlatformAlarmIfNeeded(updated);
    _reloadFromDb();
    notifyListeners();
  }

  Future<void> dismissTask(String taskId) async {
    final existing = db.getTaskById(taskId);
    if (existing == null) return;
    await nativeBridge.cancelNativeAlarm(taskId);
    if (_activeCallTask?.id == taskId) {
      _clearActiveCall();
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
      _clearActiveCall();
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

  Future<void> _schedulePlatformAlarmIfNeeded(ReminderTask task) async {
    if (!task.isActive || task.triggerTime == null) return;
    if (task.alertMode == AlertMode.silent) return;
    if (!task.triggerTime!.isAfter(DateTime.now())) return;

    if (Platform.isAndroid) {
      final script = SpeechScriptBuilder.buildCallScript(
        task,
        uiZh: _settings.isZh,
      );
      await nativeBridge.scheduleNativeAlarm(
        taskId: task.id,
        title: task.title,
        remark: task.remark,
        originalMessage: task.originalMessage,
        eventTimeText: _formatEventTimeForCall(task),
        spokenText: script.text,
        spokenLang: script.languageCode,
        sourceLabel: task.source.label(zh: _settings.isZh),
        sender: task.sender,
        triggerAtMs: task.triggerTime!.millisecondsSinceEpoch,
        isCallStyle: task.alertMode == AlertMode.call,
        playRingtone: _settings.effectivePlayRingtone,
        speakAloud: _settings.effectiveAutoSpeak,
        vibrate: _settings.effectiveVibrate,
        languageCode: _settings.languageCode,
      );
    }
  }

  /// Deletes captured messages older than the retention setting (messages
  /// linked to a reminder are kept). Runs at startup and then once a day.
  int pruneOldMessages({DateTime? now}) {
    final at = now ?? DateTime.now();
    _lastMessagePrune = at;
    final days = _settings.messageRetentionDays;
    if (days <= 0) return 0;
    final removed =
        db.deleteMessagesOlderThan(at.subtract(Duration(days: days)));
    if (removed > 0) {
      _reloadFromDb();
      notifyListeners();
    }
    return removed;
  }

  DateTime? _lastMessagePrune;

  Future<void> _tickReminderScheduler() async {
    final last = _lastMessagePrune;
    if (last == null ||
        DateTime.now().difference(last) > const Duration(days: 1)) {
      pruneOldMessages();
    }
    if (_activeCallTask != null) return;
    await runReminderSchedulerTick(DateTime.now());
  }

  /// One pass of the in-app reminder scheduler. Public for tests.
  ///
  /// * Reminders that are due ring (call) or show a notice, one call at a time.
  /// * Reminders more than [missedAlarmGrace] late are marked as missed and
  ///   summarised in a single notice instead of ringing back to back.
  /// * On Android the native alarm owns ringing; this only acts as a fallback
  ///   after [androidNativeFallbackDelay].
  @visibleForTesting
  Future<void> runReminderSchedulerTick(DateTime now) async {
    final missed = <ReminderTask>[];
    ReminderTask? toRing;
    final notices = <ReminderTask>[];

    for (final task in _tasks) {
      if (!task.isActive || task.alarmTriggered || task.triggerTime == null) {
        continue;
      }
      final trigger = task.triggerTime!;
      if (trigger.isAfter(now)) continue;
      if (task.alertMode == AlertMode.silent) continue;

      final lateBy = now.difference(trigger);
      if (lateBy > missedAlarmGrace) {
        missed.add(task);
        continue;
      }
      if (_isAndroid && lateBy < androidNativeFallbackDelay) {
        // Give the system alarm a chance to ring and report back first.
        continue;
      }
      if (task.alertMode == AlertMode.call) {
        toRing ??= task;
      } else if (task.alertMode == AlertMode.notice) {
        notices.add(task);
      }
    }

    if (missed.isEmpty && toRing == null && notices.isEmpty) return;

    for (final task in [...missed, ...notices, ?toRing]) {
      db.upsertTask(task.copyWith(alarmTriggered: true, updatedAt: now));
    }
    _reloadFromDb();

    if (missed.isNotEmpty) {
      await _showMissedRemindersNotice(missed);
    }

    for (final task in notices) {
      await nativeBridge.showStandardNotice(
        title: '${task.source.label(zh: _settings.isZh)} · ${task.title}',
        body: task.remark.isNotEmpty ? task.remark : task.originalMessage,
        taskId: task.id,
      );
      if (_settings.effectiveAutoSpeak && Platform.isWindows) {
        await speakTaskAloud(task);
      }
    }

    if (toRing != null) {
      await triggerCallAlarmForTask(
        toRing.copyWith(alarmTriggered: true, updatedAt: now),
      );
    }
    notifyListeners();
  }

  bool get _isAndroid => Platform.isAndroid;

  Future<void> _showMissedRemindersNotice(List<ReminderTask> missed) async {
    final zh = _settings.isZh;
    final titles = missed.take(5).map((t) => '• ${t.title}').join('\n');
    final more = missed.length > 5
        ? (zh ? '\n…还有 ${missed.length - 5} 条' : '\n…and ${missed.length - 5} more')
        : '';
    _statusBanner = zh
        ? '你错过了 ${missed.length} 条提醒'
        : 'You missed ${missed.length} reminder${missed.length == 1 ? '' : 's'}';
    await nativeBridge.showStandardNotice(
      title: zh
          ? '错过了 ${missed.length} 条提醒'
          : 'You missed ${missed.length} reminder${missed.length == 1 ? '' : 's'}',
      body: '$titles$more',
      taskId: 'missed-summary',
    );
  }

  void _clearActiveCall() {
    _activeCallTask = null;
    _callTimeoutTimer?.cancel();
    _callTimeoutTimer = null;
  }

  /// Called when an in-app (Windows) call alarm has rung for [callRingTimeout]
  /// with no answer: stop ringing and snooze, up to [maxAutoSnoozes] times.
  Future<void> _onCallRingTimeout(String taskId) async {
    if (_activeCallTask?.id != taskId) return;
    if (taskId.startsWith('demo-call-')) {
      await stopActiveCallOverlay();
      return;
    }
    final count = (_autoSnoozeCounts[taskId] ?? 0) + 1;
    if (count > maxAutoSnoozes) {
      _autoSnoozeCounts.remove(taskId);
      final task = _activeCallTask!;
      _clearActiveCall();
      await nativeBridge.stopCallAlert();
      await _showMissedRemindersNotice([task]);
      notifyListeners();
      return;
    }
    _autoSnoozeCounts[taskId] = count;
    await snoozeTask(taskId, autoSnoozeDelay, userInitiated: false);
  }

  /// Immediately rings the full-screen Call-Style Alarm for a task.
  /// On Android, launches the native full-screen opaque CallAlarmActivity directly
  /// without stacking a second Flutter overlay underneath.
  /// On Windows / desktop / tests, renders the 100% opaque Flutter CallAlarmOverlay.
  Future<void> triggerCallAlarmForTask(ReminderTask task) async {
    if (!Platform.isAndroid) {
      _activeCallTask = task;
      _callTimeoutTimer?.cancel();
      _callTimeoutTimer = Timer(
        callRingTimeout,
        () => _onCallRingTimeout(task.id),
      );
      notifyListeners();
    } else {
      // The native CallAlarmActivity handles its own ring timeout.
      _clearActiveCall();
      notifyListeners();
    }

    final script = SpeechScriptBuilder.buildCallScript(
      task,
      uiZh: _settings.isZh,
    );
    String? neuralWav;
    if (_settings.effectiveAutoSpeak && _settings.isNeuralTtsConfigured) {
      neuralWav = await speechService.synthesizeNeuralWav(
        text: script.text,
        settings: _settings,
      );
    }

    await nativeBridge.triggerImmediateCallAlarm(
      taskId: task.id,
      title: task.title,
      remark: task.remark,
      originalMessage: task.originalMessage,
      eventTimeText: _formatEventTimeForCall(task),
      spokenText: script.text,
      spokenLang: script.languageCode,
      neuralAudioPath: neuralWav,
      sourceLabel: task.source.label(zh: _settings.isZh),
      sender: task.sender,
      playRingtone: _settings.effectivePlayRingtone,
      speakAloud: _settings.effectiveAutoSpeak,
      vibrate: _settings.effectiveVibrate,
      languageCode: _settings.languageCode,
      windowsWavPath: _windowsWavPath,
    );
  }

  /// Launches a Call-Style Alarm using the user's real latest extracted reminder
  /// when available, or a realistic sample call if no reminders exist yet.
  /// Rings a sample call after [delay] (so the screen can be locked first).
  /// It always uses a made-up sample, so Dismiss, Done or ignoring it never
  /// changes a real reminder.
  Future<void> triggerTestCallAlarm({
    Duration delay = const Duration(seconds: 5),
  }) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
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
    _clearActiveCall();
    await nativeBridge.stopCallAlert();
    notifyListeners();
  }

  /// Speaks any task's full extracted title, time, remark, and original message aloud.
  Future<void> speakTaskAloud(ReminderTask task) async {
    final script = SpeechScriptBuilder.buildCallScript(
      task,
      uiZh: _settings.isZh,
    );
    String? neuralWav;
    if (_settings.isNeuralTtsConfigured) {
      neuralWav = await speechService.synthesizeNeuralWav(
        text: script.text,
        settings: _settings,
      );
    }
    await nativeBridge.speakText(
      script.text,
      languageCode: script.languageCode,
      audioFilePath: neuralWav,
    );
  }

  Future<void> speakActiveCallAgain() async {
    final task = _activeCallTask;
    if (task == null) return;
    await speakTaskAloud(task);
  }

  /// Speaks a live diagnostic test readout immediately from Settings.
  Future<void> testVoiceReadout() async {
    if (activeTasks.isNotEmpty) {
      await speakTaskAloud(activeTasks.first);
      return;
    }
    final sample = _settings.isZh
        ? '语音播报测试成功。重要日程提醒：明天下午三点半参加项目评审会议，备注：请提前准备好演示文稿。'
        : 'Voice readout test succeeded. Important reminder: Product review meeting tomorrow at 3:30 PM. Remark: Bring Q4 slides.';
    final lang = SpeechScriptBuilder.detectLanguage(
      sample,
      fallback: _settings.languageCode,
    );
    String? neuralWav;
    if (_settings.isNeuralTtsConfigured) {
      neuralWav = await speechService.synthesizeNeuralWav(
        text: sample,
        settings: _settings,
      );
    }
    await nativeBridge.speakText(
      sample,
      languageCode: lang,
      audioFilePath: neuralWav,
    );
  }

  // -------------------- Settings Management --------------------

  Future<void> updateSettings(AppSettings next) async {
    final lanServerChanged =
        next.lanSyncServerEnabled != _settings.lanSyncServerEnabled ||
        next.lanSyncPort != _settings.lanSyncPort ||
        next.lanSyncToken != _settings.lanSyncToken;
    final pollChanged =
        next.emailPollIntervalMinutes != _settings.emailPollIntervalMinutes;
    final updateChannelChanged =
        next.updateChannel != _settings.updateChannel;
    final retentionChanged =
        next.messageRetentionDays != _settings.messageRetentionDays;
    // Android alarms carry these settings with them, so re-arm the ones
    // already scheduled when they change.
    final alarmStyleChanged = next.alarmSoundMode != _settings.alarmSoundMode ||
        next.enableVoiceReadout != _settings.enableVoiceReadout ||
        next.languageCode != _settings.languageCode;

    _settings = next;
    if (updateChannelChanged) {
      _latestUpdate = null;
      if (!_updateProgress.isBusy) {
        _updateProgress = const InAppUpdateProgress();
      }
    }
    await _persistSettings(_settings);
    if (retentionChanged) pruneOldMessages();
    notifyListeners();

    await _applyPlatformConfigurations();

    if (alarmStyleChanged) {
      for (final task in activeTasks) {
        if (!task.alarmTriggered) await _schedulePlatformAlarmIfNeeded(task);
      }
    }

    if (lanServerChanged) {
      if (_settings.lanSyncServerEnabled) {
        await _startLanServer();
      } else {
        await lanSync.stopServer();
        _lanServerError = null;
      }
      notifyListeners();
    }

    if (pollChanged) {
      _restartEmailPollTimer();
    }

    if (updateChannelChanged && !_inMemoryMode) {
      unawaited(checkForUpdates());
    }
  }
}
