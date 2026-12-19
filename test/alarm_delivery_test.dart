import 'package:flutter_test/flutter_test.dart';
import 'package:help_to_watch/models/message_source.dart';
import 'package:help_to_watch/models/reminder_task.dart';
import 'package:help_to_watch/services/app_controller.dart';
import 'package:help_to_watch/services/native_platform_bridge.dart';

/// A native bridge that pretends to be Android (or not), answers alarm-state
/// queries from a map, and records every ring, notice, schedule and cancel.
class FakeAlarmBridge extends NativePlatformBridge {
  final bool android;
  FakeAlarmBridge({this.android = true});

  final Map<String, NativeAlarmState> alarmStates = {};
  Future<void> Function()? onStateQuery;

  final List<String> rings = [];
  final List<String> notices = [];
  final List<String> schedules = [];
  final List<String> cancels = [];
  int stateQueries = 0;

  @override
  bool get isAndroid => android;

  @override
  bool get isWindows => false;

  @override
  Future<NativeAlarmState> getNativeAlarmState(String taskId) async {
    stateQueries++;
    final hook = onStateQuery;
    if (hook != null) await hook();
    if (!android) return const NativeAlarmState(NativeAlarmStatus.none);
    return alarmStates[taskId] ?? const NativeAlarmState(NativeAlarmStatus.none);
  }

  @override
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
    if (android) schedules.add(taskId);
  }

  @override
  Future<void> cancelNativeAlarm(String taskId) async {
    if (android) cancels.add(taskId);
  }

  @override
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
    rings.add(taskId);
  }

  @override
  Future<void> showStandardNotice({
    required String title,
    required String body,
    String? taskId,
  }) async {
    notices.add(taskId ?? '');
  }

  @override
  Future<void> speakText(String text, {String languageCode = 'en'}) async {}

  @override
  Future<void> stopCallAlert() async {}
}

ReminderTask makeTask(
  String id, {
  required DateTime trigger,
  AlertMode mode = AlertMode.call,
}) {
  final now = DateTime.now();
  return ReminderTask(
    id: id,
    title: 'Standup $id',
    source: MessageSource.wechat,
    triggerTime: trigger,
    alertMode: mode,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  late FakeAlarmBridge bridge;
  late AppController controller;

  Future<void> start({bool android = true}) async {
    bridge = FakeAlarmBridge(android: android);
    controller = AppController(nativeBridge: bridge);
    await controller.init(inMemory: true);
  }

  ReminderTask stored(String id) => controller.db.getTaskById(id)!;

  tearDown(() => controller.dispose());

  group('Android: native alarm owns ringing', () {
    test('native-fired task is not rung again', () async {
      await start();
      final trigger = DateTime.now().subtract(const Duration(minutes: 1));
      await controller.saveTask(makeTask('t1', trigger: trigger));
      bridge.alarmStates['t1'] = NativeAlarmState(
        NativeAlarmStatus.fired,
        triggerAtMs: trigger.millisecondsSinceEpoch,
      );

      await controller.tickReminderScheduler();

      expect(bridge.rings, isEmpty, reason: 'native already rang it');
      expect(bridge.notices, isEmpty);
      expect(stored('t1').alarmTriggered, isTrue);
    });

    test('pending native alarm within grace is left to native', () async {
      await start();
      final trigger = DateTime.now().subtract(const Duration(seconds: 30));
      await controller.saveTask(makeTask('t2', trigger: trigger));
      bridge.alarmStates['t2'] = NativeAlarmState(
        NativeAlarmStatus.pending,
        triggerAtMs: trigger.millisecondsSinceEpoch,
      );

      await controller.tickReminderScheduler();

      expect(bridge.rings, isEmpty, reason: 'native will ring it');
      expect(stored('t2').alarmTriggered, isFalse);
    });

    test('pending without exact alarms waits up to 15 minutes', () async {
      await start();
      final trigger = DateTime.now().subtract(const Duration(minutes: 5));
      await controller.saveTask(makeTask('t2b', trigger: trigger));
      bridge.alarmStates['t2b'] = NativeAlarmState(
        NativeAlarmStatus.pending,
        triggerAtMs: trigger.millisecondsSinceEpoch,
        exactAllowed: false,
      );

      await controller.tickReminderScheduler();

      expect(bridge.rings, isEmpty, reason: 'inexact alarm may still be on its way');
      expect(stored('t2b').alarmTriggered, isFalse);
    });

    test('stuck pending alarm is rung by Dart after grace', () async {
      await start();
      final trigger = DateTime.now().subtract(const Duration(minutes: 5));
      await controller.saveTask(makeTask('t3', trigger: trigger));
      bridge.alarmStates['t3'] = NativeAlarmState(
        NativeAlarmStatus.pending,
        triggerAtMs: trigger.millisecondsSinceEpoch,
      );

      await controller.tickReminderScheduler();

      expect(bridge.rings, ['t3'], reason: 'native alarm was lost');
      expect(stored('t3').alarmTriggered, isTrue);
    });

    test('fired record for old trigger time does not suppress', () async {
      await start();
      final trigger = DateTime.now().subtract(const Duration(minutes: 1));
      await controller.saveTask(makeTask('t4', trigger: trigger));
      bridge.alarmStates['t4'] = NativeAlarmState(
        NativeAlarmStatus.fired,
        triggerAtMs: trigger
            .subtract(const Duration(minutes: 30))
            .millisecondsSinceEpoch,
      );

      await controller.tickReminderScheduler();

      expect(bridge.rings, ['t4'], reason: 'the fired alarm was for an earlier time');
    });

    test('stale task shows missed notice, not a call', () async {
      await start();
      final trigger = DateTime.now().subtract(const Duration(minutes: 30));
      await controller.saveTask(makeTask('t5', trigger: trigger));

      await controller.tickReminderScheduler();

      expect(bridge.rings, isEmpty, reason: '30 min late is too late to ring');
      expect(bridge.notices, ['t5']);
      expect(stored('t5').alarmTriggered, isTrue);
    });

    test('snooze during state query is kept', () async {
      await start();
      final trigger = DateTime.now().subtract(const Duration(minutes: 1));
      await controller.saveTask(makeTask('t6', trigger: trigger));
      bridge.alarmStates['t6'] = NativeAlarmState(
        NativeAlarmStatus.fired,
        triggerAtMs: trigger.millisecondsSinceEpoch,
      );
      bridge.onStateQuery = () async {
        bridge.onStateQuery = null;
        await controller.snoozeTask('t6', const Duration(minutes: 5));
      };

      await controller.tickReminderScheduler();

      expect(bridge.stateQueries, greaterThan(0));
      final after = stored('t6');
      expect(after.alarmTriggered, isFalse, reason: 'the snooze must survive');
      expect(after.triggerTime!.isAfter(DateTime.now()), isTrue);
      expect(bridge.rings, isEmpty);
    });

    test('editing a rung task without changing its time does not ring again', () async {
      await start();
      final trigger = DateTime.now().subtract(const Duration(minutes: 1));
      await controller.saveTask(makeTask('t9', trigger: trigger));
      bridge.alarmStates['t9'] = NativeAlarmState(
        NativeAlarmStatus.fired,
        triggerAtMs: trigger.millisecondsSinceEpoch,
      );
      await controller.tickReminderScheduler();
      expect(stored('t9').alarmTriggered, isTrue);

      // The task editor always saves alarmTriggered = false.
      await controller.saveTask(
        stored('t9').copyWith(remark: 'bring slides', alarmTriggered: false),
      );
      await controller.tickReminderScheduler();

      expect(stored('t9').alarmTriggered, isTrue);
      expect(stored('t9').remark, 'bring slides');
      expect(bridge.rings, isEmpty);
    });

    test('failed native query waits instead of ringing', () async {
      await start();
      final trigger = DateTime.now().subtract(const Duration(minutes: 1));
      await controller.saveTask(makeTask('t10', trigger: trigger));
      bridge.alarmStates['t10'] = const NativeAlarmState(NativeAlarmStatus.unknown);

      await controller.tickReminderScheduler();

      expect(bridge.rings, isEmpty);
      expect(stored('t10').alarmTriggered, isFalse);
    });

    test('saveTask to silent cancels native alarm', () async {
      await start();
      final trigger = DateTime.now().add(const Duration(hours: 1));
      await controller.saveTask(makeTask('t8', trigger: trigger));
      expect(bridge.schedules, ['t8']);

      await controller.saveTask(stored('t8').copyWith(alertMode: AlertMode.silent));

      expect(bridge.cancels, contains('t8'));
    });
  });

  group('Windows and other platforms: unchanged', () {
    test('non-Android scheduler still rings due task, even when stale', () async {
      await start(android: false);
      final trigger = DateTime.now().subtract(const Duration(minutes: 30));
      await controller.saveTask(makeTask('t7', trigger: trigger));

      await controller.tickReminderScheduler();

      expect(bridge.rings, ['t7']);
      expect(bridge.stateQueries, 0);
    });
  });
}
