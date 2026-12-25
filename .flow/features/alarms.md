# Area: Reminder alarms (ringing and missed reminders)

Last updated: 2026-12-20 (branch `claude/android-alarm-ring-once`)

## What it does
When a reminder's time arrives, the user gets a call-style ringing screen (call mode) or a
notification (notice mode). Silent reminders are only marked. On Android a reminder rings
exactly once; reminders that were missed (phone off, or far too late) show a "Missed reminder"
notification instead of ringing.

## Who rings
| Platform | Owner | Where |
|---|---|---|
| Android | The native AlarmManager alarm. Dart rings only if native never had the task or lost it. | `NativeEventStore.kt`, `CallAlarmReceiver.kt`, `app_controller.dart` `tickReminderScheduler` |
| Windows | The Dart 2-second scheduler (app must be running, usually in the tray) | `app_controller.dart` `tickReminderScheduler`, `call_alarm_overlay.dart` |

## Android: native alarm state per task
Stored in SharedPreferences `help_to_watch_native_store`: `scheduled_alarms` (pending) and
`fired_alarms` (taskId -> triggerAtMs, firedAtMs; pruned after 7 days). Dart reads it with the
`getAlarmState` channel method (`NativePlatformBridge.getNativeAlarmState`).

| Native answer | Dart action on a past-due task |
|---|---|
| `fired` for this exact trigger time | mark triggered, no ring |
| `pending`, late by less than 2 min (15 min if exact alarms are not allowed) | wait, native will ring |
| `pending` past that grace | native alarm was lost: cancel it, then ring (or "missed" if over 10 min late) |
| `none`, or `fired` for a different trigger time | ring, or "missed" notice if over 10 min late |
| query failed (`unknown`) | wait for the next tick |

Rules that keep it consistent:
- `CallAlarmReceiver` moves pending -> fired in one synchronized write (`markAlarmFired`).
- Setting an alarm (`saveAlarmRecord`) clears the fired record; cancelling keeps it.
- Dart re-reads the task after the native query and skips it if `updatedAt` changed (a snooze
  landed in between).
- `saveTask` keeps `alarmTriggered` when the reminder already rang and its time is unchanged
  (the editor always saves `false`).
- `_schedulePlatformAlarmIfNeeded` cancels the native alarm when the task is inactive, silent,
  has no time, or its time has passed.
- On app start (Android), native alarms for upcoming reminders are set again.
- After `BOOT_COMPLETED`, past-due records post "Missed reminder" and are marked fired. After
  `MY_PACKAGE_REPLACED`, past-due records are left for Dart's grace takeover.

Constants: `AppController.missedAfter` (10 min), `nativeGraceExact` (2 min),
`nativeGraceInexact` (15 min).

## How to reach it
- Create a reminder: Reminders tab > add, or let a captured message create one.
- Test call screen: Settings > test call alarm (`triggerTestCallAlarm`; does not go through
  the scheduler).
- Call screen actions (done, dismiss, snooze, open remark) come back as `alarm_action` events
  (`app_controller.dart` `_handleNativeEvent`).

## How to verify
- Unit tests: `flutter test test/alarm_delivery_test.dart` (11 tests, fake Android bridge).
- Full suite and analyzer: `flutter test`, `flutter analyze` (CI job "Analyze & Test").
- Kotlin: `flutter build apk --release` (CI job "Build Android APK").
- Phone checklist (release APK on a real Android phone):
  - A. App open, reminder 1 min ahead -> rings once. Tap Done.
  - B. Reminder 1 min ahead, swipe the app away, let it ring, wait 2 min, open the app -> no
    second ring; task shows as triggered.
  - C. Reminder 3 min ahead, power off, wait 5 min, power on -> "Missed reminder"
    notification; open the app -> no ring.
  - D. App open, snooze from the call screen for 5 min -> rings once more after 5 min.
  - E. Reminder 1 min ahead, then Settings > Apps > Force stop; wait 3 min; open the app ->
    rings once (Dart takeover).
  - F. Exact-alarm permission off, reminder 2 min ahead, app closed -> rings once (maybe
    late), no second ring on reopen.
  - G. Notice-mode reminder -> exactly one notification.
  - H. From the call screen tap "Open & Remark", save the edit -> no extra ring.

## Gotchas
- Snoozing from the call screen while the app is killed does nothing until the app is opened;
  the snooze then counts from that moment (`CallAlarmActivity.kt` only sends an event).
- Reminders that rang natively before this change have no fired record; on first open after
  updating, those under 10 min late may ring once more (older ones become a "missed" notice).
- Tests run with `init(inMemory: true)`, which starts no timers and skips the startup re-arm;
  call `tickReminderScheduler()` directly.
- Use `nativeBridge.isAndroid`, not `Platform.isAndroid`, in alarm code, or the fake bridge in
  tests takes the wrong path.
