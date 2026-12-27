import 'package:flutter_test/flutter_test.dart';
import 'package:help_to_watch/models/message_source.dart';
import 'package:help_to_watch/models/reminder_task.dart';
import 'package:help_to_watch/services/app_controller.dart';

ReminderTask _task(String id, DateTime trigger, {AlertMode mode = AlertMode.call}) {
  final now = DateTime.now();
  return ReminderTask(
    id: id,
    title: 'Task $id',
    source: MessageSource.manual,
    triggerTime: trigger,
    alertMode: mode,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('Reminder scheduler', () {
    late AppController c;

    setUp(() async {
      c = AppController();
      await c.init(inMemory: true);
    });

    tearDown(() => c.dispose());

    test('long-overdue reminders become one missed summary instead of ringing', () async {
      final now = DateTime.now();
      for (final id in ['a', 'b', 'c']) {
        c.db.upsertTask(_task(id, now.subtract(const Duration(hours: 8))));
      }
      await c.saveTask(c.db.getTaskById('a')!); // reload tasks into the controller

      await c.runReminderSchedulerTick(now);

      expect(c.activeCallTask, isNull);
      expect(c.tasks.every((t) => t.alarmTriggered), isTrue);
      expect(c.statusBanner, contains('missed 3 reminders'));

      // A second pass must not ring them again.
      await c.runReminderSchedulerTick(now.add(const Duration(seconds: 2)));
      expect(c.activeCallTask, isNull);
    });

    test('a reminder that is just due still rings while stale ones are summarised', () async {
      final now = DateTime.now();
      c.db.upsertTask(_task('old', now.subtract(const Duration(hours: 3))));
      await c.saveTask(_task('fresh', now.subtract(const Duration(minutes: 1))));

      await c.runReminderSchedulerTick(now);

      expect(c.activeCallTask?.id, 'fresh');
      expect(c.db.getTaskById('old')!.alarmTriggered, isTrue);
      expect(c.statusBanner, contains('missed 1 reminder'));
    });

    test('future reminders are left alone', () async {
      final now = DateTime.now();
      await c.saveTask(_task('later', now.add(const Duration(hours: 1))));

      await c.runReminderSchedulerTick(now);

      expect(c.activeCallTask, isNull);
      expect(c.db.getTaskById('later')!.alarmTriggered, isFalse);
    });

    testWidgets('an unanswered call stops ringing and snoozes after the timeout', (tester) async {
      final now = DateTime.now();
      await c.saveTask(_task('ring', now.subtract(const Duration(seconds: 5))));

      await c.runReminderSchedulerTick(now);
      expect(c.activeCallTask?.id, 'ring');

      await tester.pump(AppController.callRingTimeout + const Duration(seconds: 1));

      expect(c.activeCallTask, isNull);
      final snoozed = c.db.getTaskById('ring')!;
      expect(snoozed.status, TaskStatus.snoozed);
      expect(snoozed.alarmTriggered, isFalse);
      expect(snoozed.triggerTime!.isAfter(now), isTrue);
    });
  });
}
