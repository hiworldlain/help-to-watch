import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'speech_service.dart';

enum NativeInstallStatus { launched, permissionRequired, unsupported, error }

class NativeInstallResult {
  final NativeInstallStatus status;
  final String? message;

  const NativeInstallResult({required this.status, this.message});
}

/// Permissions and capabilities reported by the Android or Windows host.
class PlatformPermissionStatus {
  final bool notificationListenerEnabled;
  final bool postNotificationsGranted;
  final bool exactAlarmGranted;

  /// Android 14+: whether the call-style alarm may take over the screen.
  /// When false it falls back to a heads-up notification.
  final bool fullScreenIntentGranted;
  final bool batteryOptimizationIgnored;
  final bool canInstallPackages;
  final bool windowsBridgeReady;
  final bool hotkeyRegistered;
  final bool startWithWindowsEnabled;

  const PlatformPermissionStatus({
    this.notificationListenerEnabled = false,
    this.postNotificationsGranted = true,
    this.exactAlarmGranted = true,
    this.fullScreenIntentGranted = true,
    this.batteryOptimizationIgnored = false,
    this.canInstallPackages = true,
    this.windowsBridgeReady = false,
    this.hotkeyRegistered = false,
    this.startWithWindowsEnabled = false,
  });

  factory PlatformPermissionStatus.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return const PlatformPermissionStatus();
    bool on(String k) => map[k] == true;
    bool notOff(String k) => map[k] != false;
    return PlatformPermissionStatus(
      notificationListenerEnabled: on('notificationListenerEnabled'),
      postNotificationsGranted: notOff('postNotificationsGranted'),
      exactAlarmGranted: notOff('exactAlarmGranted'),
      fullScreenIntentGranted: notOff('fullScreenIntentGranted'),
      batteryOptimizationIgnored: on('batteryOptimizationIgnored'),
      canInstallPackages: notOff('canInstallPackages'),
      windowsBridgeReady: on('windowsBridgeReady'),
      hotkeyRegistered: on('hotkeyRegistered'),
      startWithWindowsEnabled: on('startWithWindowsEnabled'),
    );
  }
}

/// Everything the native side needs to ring or schedule a call-style alarm.
class CallAlarmDetails {
  final String taskId;
  final String title;
  final String remark;
  final String originalMessage;
  final String eventTimeText;
  final String spokenText;
  final String spokenLang;
  final String sourceLabel;
  final String sender;
  final bool playRingtone;
  final bool speakAloud;
  final bool vibrate;
  final String languageCode;

  const CallAlarmDetails({
    required this.taskId,
    required this.title,
    required this.remark,
    this.originalMessage = '',
    this.eventTimeText = '',
    this.spokenText = '',
    this.spokenLang = 'en',
    required this.sourceLabel,
    required this.sender,
    this.playRingtone = true,
    required this.speakAloud,
    required this.vibrate,
    required this.languageCode,
  });

  Map<String, Object> toMap() => {
    'taskId': taskId,
    'title': title,
    'remark': remark,
    'originalMessage': originalMessage,
    'eventTimeText': eventTimeText,
    'spokenText': spokenText,
    'spokenLang': spokenLang,
    'sourceLabel': sourceLabel,
    'sender': sender,
    'playRingtone': playRingtone,
    'speakAloud': speakAloud,
    'vibrate': vibrate,
    'languageCode': languageCode,
  };
}

/// The method and event channels to the Kotlin (Android) and Win32 C++
/// (Windows x64) hosts. Every call is a silent no-op on other platforms.
class NativePlatformBridge {
  static const _channel = MethodChannel('com.hiworldlain.help_to_watch/native');
  static const _eventChannel = EventChannel(
    'com.hiworldlain.help_to_watch/events',
  );

  StreamSubscription<dynamic>? _eventSub;

  void Function(Map<String, dynamic> event)? onNativeEvent;

  bool get isAndroid => Platform.isAndroid;
  bool get isWindows => Platform.isWindows;

  /// Invokes [method] when running on a supported platform, swallowing
  /// errors (a missing or failing native handler must never crash the app).
  Future<T?> _invoke<T>(
    String method, [
    Object? args,
    bool supported = true,
  ]) async {
    if (!supported || !(isAndroid || isWindows)) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } catch (_) {
      return null;
    }
  }

  Future<T?> _android<T>(String method, [Object? args]) =>
      _invoke<T>(method, args, isAndroid);

  static List<Map<K, V>> _maps<K, V>(
    List<dynamic>? list,
    Map<K, V> Function(Map<dynamic, dynamic>) convert,
  ) => (list ?? const [])
      .whereType<Map<dynamic, dynamic>>()
      .map(convert)
      .toList();

  /// Listens for notifications, alarm actions, hotkeys and tray commands.
  void startListening() {
    if (!isAndroid && !isWindows) return;
    _eventSub?.cancel();
    if (isAndroid) {
      _eventSub = _eventChannel.receiveBroadcastStream().listen((event) {
        if (event is Map) onNativeEvent?.call(Map<String, dynamic>.from(event));
      }, onError: (_) {});
    }
    // Native → Dart callbacks (Windows C++ and Android).
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNativeEvent' && call.arguments is Map) {
        onNativeEvent?.call(Map<String, dynamic>.from(call.arguments as Map));
      }
      return null;
    });
  }

  Future<void> dispose() async {
    await _eventSub?.cancel();
    _eventSub = null;
  }

  Future<PlatformPermissionStatus> getStatus() async =>
      PlatformPermissionStatus.fromMap(
        await _invoke<Map<dynamic, dynamic>>('getStatus'),
      );

  Future<TtsDiagnostics> getTtsDiagnostics() async => TtsDiagnostics.fromMap(
    await _invoke<Map<dynamic, dynamic>>('getTtsDiagnostics'),
  );

  Future<void> openTtsSettings() => _invoke('openTtsSettings');

  /// Notifications, shared text and alarm actions Android buffered while the
  /// Flutter UI was closed.
  Future<List<Map<String, dynamic>>> drainPendingEvents() async => _maps(
    await _android<List<dynamic>>('drainPendingEvents'),
    Map<String, dynamic>.from,
  );

  /// Lets the background NotificationListenerService filter by package even
  /// when the Flutter UI is closed.
  Future<void> updateAndroidWatchedPackages(List<String> packages) =>
      _android('setWatchedPackages', {'packages': packages});

  Future<void> openNotificationListenerSettings() =>
      _android('openNotificationListenerSettings');

  Future<void> requestPostNotificationsPermission() =>
      _android('requestPostNotifications');

  Future<void> openExactAlarmSettings() => _android('openExactAlarmSettings');

  Future<void> requestIgnoreBatteryOptimizations() =>
      _android('requestIgnoreBatteryOptimizations');

  /// Schedules an exact Android alarm (survives Doze and reboots).
  Future<void> scheduleNativeAlarm(
    CallAlarmDetails alarm, {
    required int triggerAtMs,
    required bool isCallStyle,
  }) => _android('scheduleAlarm', {
    ...alarm.toMap(),
    'triggerAtMs': triggerAtMs,
    'isCallStyle': isCallStyle,
  });

  Future<void> cancelNativeAlarm(String taskId) =>
      _android('cancelAlarm', {'taskId': taskId});

  /// Rings now: the full-screen call on Android, the topmost alert on Windows.
  Future<void> triggerImmediateCallAlarm(
    CallAlarmDetails alarm, {
    String? neuralAudioPath,
    String? windowsWavPath,
  }) async {
    if (isAndroid) {
      await _invoke('triggerCallNow', {
        ...alarm.toMap(),
        'neuralAudioPath': neuralAudioPath ?? '',
      });
      return;
    }
    final a = alarm;
    await _invoke('startCallAlert', {
      'title': a.title,
      'body': [
        a.remark,
        a.originalMessage,
        a.title,
      ].firstWhere((s) => s.isNotEmpty, orElse: () => a.title),
      'wavPath': windowsWavPath ?? '',
      'playRingtone': a.playRingtone,
      'speakText': a.speakAloud ? a.spokenText : '',
      'speakLang': a.spokenLang,
      'neuralAudioPath': a.speakAloud ? (neuralAudioPath ?? '') : '',
      'languageCode': a.languageCode,
    });
  }

  Future<void> stopCallAlert() => _invoke('stopCallAlert');

  /// Titles of notices this app showed recently, so the Windows notification
  /// watcher doesn't read the app's own pop-ups back in as new messages.
  final Map<String, DateTime> _recentOwnNoticeTitles = {};

  /// Windows cuts tray pop-up titles to 63 characters.
  static String _noticeKey(String title) {
    final t = title.trim();
    return t.length > 63 ? t.substring(0, 63) : t;
  }

  /// Whether a notification titled [title] is one this app showed itself.
  bool isOwnNotice(String title) {
    final cutoff = DateTime.now().subtract(const Duration(hours: 1));
    _recentOwnNoticeTitles.removeWhere((_, at) => at.isBefore(cutoff));
    final key = _noticeKey(title);
    return key.isNotEmpty && _recentOwnNoticeTitles.containsKey(key);
  }

  /// Shows a system notification (tray balloon on Windows).
  Future<void> showStandardNotice({
    required String title,
    required String body,
    String? taskId,
  }) {
    _recentOwnNoticeTitles[_noticeKey(title)] = DateTime.now();
    return _invoke('showNotice', {
      'title': title,
      'body': body,
      'taskId': taskId ?? '',
    });
  }

  /// Plays a pre-synthesized neural TTS file, or speaks with the OS voice.
  Future<void> speakText(
    String text, {
    String languageCode = 'en',
    String? audioFilePath,
  }) async {
    if (text.trim().isEmpty && (audioFilePath ?? '').isEmpty) return;
    await _invoke('speakText', {
      'text': text,
      'languageCode': languageCode,
      'audioFilePath': audioFilePath ?? '',
    });
  }

  // ───────────────────────── Windows only ─────────────────────────

  Future<void> configureWindowsTray({
    required bool minimizeToTrayOnClose,
    required bool startWithWindows,
  }) => _invoke('configureWindows', {
    'minimizeToTrayOnClose': minimizeToTrayOnClose,
    'startWithWindows': startWithWindows,
  }, isWindows);

  /// Read-only scan of top-level WeChat / QQ windows for unread badges.
  Future<List<Map<String, String>>> getDesktopChatWindows() async => _maps(
    await _invoke<List<dynamic>>('getDesktopChatWindows', null, isWindows),
    (m) => m.map((k, v) => MapEntry('$k', '$v')),
  );

  /// Opens an http(s) URL in the default browser.
  Future<bool> openUrl(String url) async {
    final trimmed = url.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return false;
    }
    return await _invoke<bool>('openUrl', {'url': trimmed}) == true;
  }

  /// Starts the OS installer for a downloaded update: the Android package
  /// installer (or the "Install unknown apps" screen when permission is
  /// missing), or the Inno Setup `.exe` on Windows, which then exits the app.
  Future<NativeInstallResult> installUpdatePackage(
    String filePath, {
    bool exitAppOnWindows = true,
  }) async {
    if (!isAndroid && !isWindows) {
      return const NativeInstallResult(
        status: NativeInstallStatus.unsupported,
        message: 'In-app installer is supported on Android and Windows x64',
      );
    }
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'installUpdate',
        {'filePath': filePath, 'exitApp': exitAppOnWindows},
      );
      final status = (res?['status'] as String? ?? '').trim();
      final msg = res?['message'] as String?;
      return switch (status) {
        'launched' => NativeInstallResult(
          status: NativeInstallStatus.launched,
          message: msg,
        ),
        'permission_required' => NativeInstallResult(
          status: NativeInstallStatus.permissionRequired,
          message: msg,
        ),
        _ => NativeInstallResult(
          status: NativeInstallStatus.error,
          message: msg ?? 'Installer returned status: $status',
        ),
      };
    } catch (e) {
      return NativeInstallResult(
        status: NativeInstallStatus.error,
        message: '$e',
      );
    }
  }

  /// Opens Android's "Install unknown apps" setting for this app.
  Future<bool> openInstallPermissionSettings() async =>
      await _android<bool>('openInstallPermissionSettings') == true;

  /// Clears Android's notification dedupe cache so re-tested messages are
  /// captured again.
  Future<void> clearNotificationDedupe() => _android('clearNotificationDedupe');

  /// Asks Android to rebind the NotificationListenerService right away.
  Future<void> requestRebindNotificationListener() =>
      _android('requestRebindNotificationListener');
}
