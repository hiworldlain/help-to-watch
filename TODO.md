# Help to Watch (`帮我看`) — Goal, Done & To Do

## Goal

Build and ship a safe, zero-ban-risk cross-platform (**Windows x64** & **Android**) message radar, bilingual (EN / 简体中文) task & time analyzer, call-style ringing alarm, and remarks assistant with reliable single-ring Android alarms and GitHub Releases updates.

## Done

- [x] **Core cross-platform app (`v1.1.0` released; `v1.2.0`/`v1.3.0` release branches prepared)**: Android `NotificationListenerService`, Windows Notification Center watcher + `Ctrl+Alt+H` quick-capture + tray daemon, read-only TLS IMAP4rev1 email client, Android -> Windows LAN Sync, offline bilingual EN/中文 parser + optional LLM refinement, and call-style ringing alarm + TTS.
- [x] **Android single-ring & missed-alarm fix (`claude/android-alarm-ring-once`, PR #13)**:
  - [x] Routed Android alarm platform checks through `NativePlatformBridge` (`3e41328`) and added alarm delivery contract tests (`test/alarm_delivery_test.dart`, `98c7d58`).
  - [x] Updated native Kotlin (`NativeEventStore`, `CallAlarmReceiver`, `MainActivity`, `BootCompletedReceiver`) to track fired alarms and show "Missed reminder" notifications after `BOOT_COMPLETED` (`adcb7cc`, `b62d131`).
  - [x] Made the native alarm the single ringing owner on Android with grace-period Dart takeover and silent-edit cancellation (`90019d8`); CI passed `flutter analyze`, 41 tests, Android APK, and Windows builds.
  - [x] Documented alarm delivery rules and verification checklist (`631290b`).

## To Do

- [ ] **Real Android phone verification (PR #13 checklist A–H)**: Install the release APK from `claude/android-alarm-ring-once` and test scenarios A–H (app open, app swiped away, power-off/reboot missed notice, snooze, force-stop takeover, exact-alarm disabled, notice-mode, and edit-from-call-screen).
- [ ] **Review and triage open GitHub PRs**: Merge or close pending PRs — prioritizing **PR #13** (Android single-ring & missed alarms) and **PR #14** (LAN sync hardening, per-install pairing PINs, permanent Android release key), then clean up older PRs (#2–#12).
- [ ] **Fix killed-app snooze timing (Android)**: Snoozing from `CallAlarmActivity` while the app is killed currently waits until the app reopens before starting the snooze timer (`CallAlarmActivity.kt`).
- [ ] **Publish next stable GitHub Release**: Build and publish signed Android APK and Windows x64 installer/portable packages after PR #13 and PR #14 land on `main`.
