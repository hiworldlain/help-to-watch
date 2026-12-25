import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';

/// Platform permission & capability status returned by Android or Windows native bridges.
class PlatformPermissionStatus {
  final bool notificationListenerEnabled;
  final bool postNotificationsGranted;
  final bool exactAlarmGranted;
  final bool batteryOptimizationIgnored;
  final bool windowsBridgeReady;
  final bool hotkeyRegistered;
  final bool startWithWindowsEnabled;

  const PlatformPermissionStatus({
    this.notificationListenerEnabled = false,
    this.postNotificationsGranted = true,
    this.exactAlarmGranted = true,
    this.batteryOptimizationIgnored = false,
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
      batteryOptimizationIgnored: map['batteryOptimizationIgnored'] == true,
      windowsBridgeReady: map['windowsBridgeReady'] == true,
      hotkeyRegistered: map['hotkeyRegistered'] == true,
      startWithWindowsEnabled: map['startWithWindowsEnabled'] == true,
    );
  }
}

/// What the native Android alarm store knows about one task's alarm.
enum NativeAlarmStatus {
  /// An alarm is set and has not fired yet.
  pending,

  /// The alarm fired (or was reported as missed after a reboot).
  fired,

  /// Native has no record of this task.
  none,

  /// The query failed; treat like [pending] and ask again next tick.
  unknown,
}

class NativeAlarmState {
  final NativeAlarmStatus status;

  /// The trigger time the native record was set for, in epoch milliseconds.
  final int? triggerAtMs;

  /// False when Android refused exact alarms, so the alarm may fire late.
  final bool exactAllowed;

  const NativeAlarmState(
    this.status, {
    this.triggerAtMs,
    this.exactAllowed = true,
  });

  factory NativeAlarmState.fromMap(Map<dynamic, dynamic>? map) {
    final status = switch (map?['state']) {
      'pending' => NativeAlarmStatus.pending,
      'fired' => NativeAlarmStatus.fired,
      'none' => NativeAlarmStatus.none,
      _ => NativeAlarmStatus.unknown,
    };
    return NativeAlarmState(
      status,
      triggerAtMs: (map?['triggerAtMs'] as num?)?.toInt(),
      exactAllowed: map?['exactAllowed'] as bool? ?? true,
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
    required String sourceLabel,
    required String sender,
    required int triggerAtMs,
    required bool isCallStyle,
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
        'sourceLabel': sourceLabel,
        'sender': sender,
        'triggerAtMs': triggerAtMs,
        'isCallStyle': isCallStyle,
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

  /// Asks the native Android alarm store what happened to a task's alarm.
  /// Off Android there is no native alarm, so the answer is [NativeAlarmStatus.none].
  /// If the query itself fails, the answer is [NativeAlarmStatus.unknown].
  Future<NativeAlarmState> getNativeAlarmState(String taskId) async {
    if (!isAndroid) return const NativeAlarmState(NativeAlarmStatus.none);
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getAlarmState',
        {'taskId': taskId},
      );
      return NativeAlarmState.fromMap(raw);
    } catch (_) {
      return const NativeAlarmState(NativeAlarmStatus.unknown);
    }
  }

  /// Triggers an immediate native call-style alarm screen on Android or topmost ringing alert on Windows.
  Future<void> triggerImmediateCallAlarm({
    required String taskId,
    required String title,
    required String remark,
    String originalMessage = '',
    String eventTimeText = '',
    required String sourceLabel,
    required String sender,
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
          'sourceLabel': sourceLabel,
          'sender': sender,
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
          'speakText': speakAloud ? _buildSpokenText(title, remark, sender, languageCode) : '',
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
  Future<void> showStandardNotice({
    required String title,
    required String body,
    String? taskId,
  }) async {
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

  /// Speaks text aloud using native Windows SAPI TTS or Android TextToSpeech.
  Future<void> speakText(String text, {String languageCode = 'en'}) async {
    if (text.trim().isEmpty) return;
    try {
      if (isWindows || isAndroid) {
        await _channel.invokeMethod('speakText', {
          'text': text,
          'languageCode': languageCode,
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

  static String _buildSpokenText(
    String title,
    String remark,
    String sender,
    String languageCode,
  ) {
    if (languageCode == 'zh') {
      final who = sender.isNotEmpty ? '来自 $sender，' : '';
      final note = remark.isNotEmpty ? '备注：$remark' : '';
      return '重要日程提醒，$who$title。$note';
    }
    final who = sender.isNotEmpty ? 'from $sender, ' : '';
    final note = remark.isNotEmpty ? 'Remark: $remark' : '';
    return 'Important reminder $who$title. $note';
  }
}
