import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';

import 'speech_service.dart';

enum NativeInstallStatus {
  launched,
  permissionRequired,
  unsupported,
  error,
}

class NativeInstallResult {
  final NativeInstallStatus status;
  final String? message;

  const NativeInstallResult({
    required this.status,
    this.message,
  });
}

/// Platform permission & capability status returned by Android or Windows native bridges.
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
    return PlatformPermissionStatus(
      notificationListenerEnabled: map['notificationListenerEnabled'] == true,
      postNotificationsGranted: map['postNotificationsGranted'] != false,
      exactAlarmGranted: map['exactAlarmGranted'] != false,
      fullScreenIntentGranted: map['fullScreenIntentGranted'] != false,
      batteryOptimizationIgnored: map['batteryOptimizationIgnored'] == true,
      canInstallPackages: map['canInstallPackages'] != false,
      windowsBridgeReady: map['windowsBridgeReady'] == true,
      hotkeyRegistered: map['hotkeyRegistered'] == true,
      startWithWindowsEnabled: map['startWithWindowsEnabled'] == true,
    );
  }
}

/// Unified MethodChannel & EventChannel bridge to our native Kotlin engine (Android)
/// and native Win32 C++ engine (Windows x64).
class NativePlatformBridge {
  static const MethodChannel _channel = MethodChannel('com.hiworldlain.help_to_watch/native');
  static const EventChannel _eventChannel = EventChannel('com.hiworldlain.help_to_watch/events');

  StreamSubscription<dynamic>? _eventSub;

  void Function(Map<String, dynamic> event)? onNativeEvent;

  bool get isAndroid => Platform.isAndroid;
  bool get isWindows => Platform.isWindows;

  /// Starts listening to real-time events from Android NotificationListenerService
  /// / CallAlarmActivity actions or Windows Global Hotkey / Tray commands.
  void startListening() {
    if (!isAndroid && !isWindows) return;
    _eventSub?.cancel();
    if (isAndroid) {
      _eventSub = _eventChannel.receiveBroadcastStream().listen(
        (event) {
          if (event is Map && onNativeEvent != null) {
            onNativeEvent!(Map<String, dynamic>.from(event));
          }
        },
        onError: (_) {},
      );
    }

    // Also listen for method callbacks invoked from native -> Dart (used by Windows C++ & Android)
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

  Future<PlatformPermissionStatus> getStatus() async {
    if (!isAndroid && !isWindows) return const PlatformPermissionStatus();
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getStatus');
      return PlatformPermissionStatus.fromMap(res);
    } catch (_) {
      return const PlatformPermissionStatus();
    }
  }

  Future<TtsDiagnostics> getTtsDiagnostics() async {
    if (!isAndroid && !isWindows) return const TtsDiagnostics();
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getTtsDiagnostics');
      return TtsDiagnostics.fromMap(res);
    } catch (_) {
      return const TtsDiagnostics();
    }
  }

  Future<void> openTtsSettings() async {
    if (!isAndroid && !isWindows) return;
    try {
      await _channel.invokeMethod('openTtsSettings');
    } catch (_) {}
  }

  /// Fetches any buffered Android notifications captured while the Flutter UI was closed,
  /// plus any pending shared text or alarm action.
  Future<List<Map<String, dynamic>>> drainPendingEvents() async {
    if (!isAndroid) return const [];
    try {
      final list = await _channel.invokeMethod<List<dynamic>>('drainPendingEvents');
      if (list == null) return const [];
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Syncs watched Android package names to native SharedPreferences so the background
  /// NotificationListenerService filters accurately even when Flutter UI is closed.
  Future<void> updateAndroidWatchedPackages(List<String> packages) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod('setWatchedPackages', {'packages': packages});
    } catch (_) {}
  }

  Future<void> openNotificationListenerSettings() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod('openNotificationListenerSettings');
    } catch (_) {}
  }

  Future<void> requestPostNotificationsPermission() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod('requestPostNotifications');
    } catch (_) {}
  }

  Future<void> openExactAlarmSettings() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod('openExactAlarmSettings');
    } catch (_) {}
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  /// Schedules a native exact alarm on Android (survives Doze mode and phone reboot).
  Future<void> scheduleNativeAlarm({
    required String taskId,
    required String title,
    required String remark,
    String originalMessage = '',
    String eventTimeText = '',
    String spokenText = '',
    String spokenLang = 'en',
    required String sourceLabel,
    required String sender,
    required int triggerAtMs,
    required bool isCallStyle,
    bool playRingtone = true,
    required bool speakAloud,
    required bool vibrate,
    required String languageCode,
  }) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod('scheduleAlarm', {
        'taskId': taskId,
        'title': title,
        'remark': remark,
        'originalMessage': originalMessage,
        'eventTimeText': eventTimeText,
        'spokenText': spokenText,
        'spokenLang': spokenLang,
        'sourceLabel': sourceLabel,
        'sender': sender,
        'triggerAtMs': triggerAtMs,
        'isCallStyle': isCallStyle,
        'playRingtone': playRingtone,
        'speakAloud': speakAloud,
        'vibrate': vibrate,
        'languageCode': languageCode,
      });
    } catch (_) {}
  }

  Future<void> cancelNativeAlarm(String taskId) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod('cancelAlarm', {'taskId': taskId});
    } catch (_) {}
  }

  /// Triggers an immediate native call-style alarm screen on Android or topmost ringing alert on Windows.
  Future<void> triggerImmediateCallAlarm({
    required String taskId,
    required String title,
    required String remark,
    String originalMessage = '',
    String eventTimeText = '',
    String spokenText = '',
    String spokenLang = 'en',
    String? neuralAudioPath,
    required String sourceLabel,
    required String sender,
    bool playRingtone = true,
    required bool speakAloud,
    required bool vibrate,
    required String languageCode,
    String? windowsWavPath,
  }) async {
    try {
      if (isAndroid) {
        await _channel.invokeMethod('triggerCallNow', {
          'taskId': taskId,
          'title': title,
          'remark': remark,
          'originalMessage': originalMessage,
          'eventTimeText': eventTimeText,
          'spokenText': spokenText,
          'spokenLang': spokenLang,
          'neuralAudioPath': neuralAudioPath ?? '',
          'sourceLabel': sourceLabel,
          'sender': sender,
          'playRingtone': playRingtone,
          'speakAloud': speakAloud,
          'vibrate': vibrate,
          'languageCode': languageCode,
        });
      } else if (isWindows) {
        await _channel.invokeMethod('startCallAlert', {
          'title': title,
          'body': remark.isNotEmpty
              ? remark
              : (originalMessage.isNotEmpty ? originalMessage : title),
          'wavPath': windowsWavPath ?? '',
          'playRingtone': playRingtone,
          'speakText': speakAloud ? spokenText : '',
          'speakLang': spokenLang,
          'neuralAudioPath': speakAloud ? (neuralAudioPath ?? '') : '',
          'languageCode': languageCode,
        });
      }
    } catch (_) {}
  }

  /// Stops active ringtone / always-on-top call alert on Windows or Android.
  Future<void> stopCallAlert() async {
    try {
      if (isWindows || isAndroid) {
        await _channel.invokeMethod('stopCallAlert');
      }
    } catch (_) {}
  }

  /// Fires a standard system notification (tray balloon on Windows / notification on Android).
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

  Future<void> showStandardNotice({
    required String title,
    required String body,
    String? taskId,
  }) async {
    _recentOwnNoticeTitles[_noticeKey(title)] = DateTime.now();
    try {
      if (isAndroid || isWindows) {
        await _channel.invokeMethod('showNotice', {
          'title': title,
          'body': body,
          'taskId': taskId ?? '',
        });
      }
    } catch (_) {}
  }

  /// Speaks text aloud using optional pre-synthesized Neural TTS WAV file or native OS TTS.
  Future<void> speakText(
    String text, {
    String languageCode = 'en',
    String? audioFilePath,
  }) async {
    if (text.trim().isEmpty && (audioFilePath == null || audioFilePath.isEmpty)) {
      return;
    }
    try {
      if (isWindows || isAndroid) {
        await _channel.invokeMethod('speakText', {
          'text': text,
          'languageCode': languageCode,
          'audioFilePath': audioFilePath ?? '',
        });
      }
    } catch (_) {}
  }

  // -------------------- Windows-Specific Native Controls --------------------

  Future<void> configureWindowsTray({
    required bool minimizeToTrayOnClose,
    required bool startWithWindows,
  }) async {
    if (!isWindows) return;
    try {
      await _channel.invokeMethod('configureWindows', {
        'minimizeToTrayOnClose': minimizeToTrayOnClose,
        'startWithWindows': startWithWindows,
      });
    } catch (_) {}
  }

  /// Scans top-level desktop windows (read-only Win32 EnumWindows) for WeChat / QQ unread status.
  Future<List<Map<String, String>>> getDesktopChatWindows() async {
    if (!isWindows) return const [];
    try {
      final list = await _channel.invokeMethod<List<dynamic>>('getDesktopChatWindows');
      if (list == null) return const [];
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => m.map((k, v) => MapEntry('$k', '$v')))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Opens an HTTP/HTTPS URL in the platform's default browser (direct APK/installer download or GitHub Release page).
  Future<bool> openUrl(String url) async {
    final trimmed = url.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return false;
    }
    try {
      if (isAndroid || isWindows) {
        final ok = await _channel.invokeMethod<bool>('openUrl', {'url': trimmed});
        return ok == true;
      }
    } catch (_) {}
    return false;
  }

  /// Launches the native OS installer for an already-downloaded update package:
  /// - Android: opens system PackageInstaller via UpdateFileProvider (`content://`)
  ///   or redirects to "Allow Unknown Apps" settings (`permissionRequired`).
  /// - Windows x64: starts Inno Setup `.exe` (`/SILENT /CLOSEAPPLICATIONS`) and exits app.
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
        {
          'filePath': filePath,
          'exitApp': exitAppOnWindows,
        },
      );
      final statusStr = (res?['status'] as String? ?? '').trim();
      final msg = res?['message'] as String?;
      if (statusStr == 'launched') {
        return NativeInstallResult(
          status: NativeInstallStatus.launched,
          message: msg,
        );
      }
      if (statusStr == 'permission_required') {
        return NativeInstallResult(
          status: NativeInstallStatus.permissionRequired,
          message: msg,
        );
      }
      return NativeInstallResult(
        status: NativeInstallStatus.error,
        message: msg ?? 'Installer returned status: $statusStr',
      );
    } catch (e) {
      return NativeInstallResult(
        status: NativeInstallStatus.error,
        message: '$e',
      );
    }
  }

  /// Opens Android "Install Unknown Apps" settings for Help to Watch.
  Future<bool> openInstallPermissionSettings() async {
    if (!isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'openInstallPermissionSettings',
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// Clears native notification dedupe cache on Android so re-tested messages are captured cleanly.
  Future<void> clearNotificationDedupe() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod('clearNotificationDedupe');
    } catch (_) {}
  }

  /// Requests Android to immediately rebind NotificationListenerService after permission grant.
  Future<void> requestRebindNotificationListener() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod('requestRebindNotificationListener');
    } catch (_) {}
  }
}
