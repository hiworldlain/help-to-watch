import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:help_to_watch/main.dart';
import 'package:help_to_watch/models/app_settings.dart';
import 'package:help_to_watch/models/message_source.dart';
import 'package:help_to_watch/services/app_controller.dart';
import 'package:help_to_watch/services/app_updater_service.dart';
import 'package:help_to_watch/services/native_platform_bridge.dart';
import 'package:help_to_watch/services/update_service.dart';
import 'package:help_to_watch/ui/widgets/call_alarm_overlay.dart';

void main() {
  testWidgets(
      'HelpToWatchApp renders desktop dashboard, toggles EN/中文, and rings Call-Style Alarm',
      (WidgetTester tester) async {
    final controller = AppController();
    await controller.init(inMemory: true);
    addTearDown(controller.dispose);

    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpWidget(HelpToWatchApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Help to Watch'), findsWidgets);
    // The test button lives in Settings only now, not on the Reminders screen.
    expect(find.text('Test reminder'), findsNothing);

    await controller.triggerTestCallAlarm(delay: Duration.zero);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('HELP TO WATCH · IMPORTANT REMINDER CALL'), findsOneWidget);
    expect(find.text('Accept & Mark Done'), findsOneWidget);

    await tester.tap(find.text('Accept & Mark Done'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('HELP TO WATCH · IMPORTANT REMINDER CALL'), findsNothing);

    await tester.tap(find.text('中文'));
    await tester.pumpAndSettle();
    expect(find.text('帮我看 Help to Watch'), findsWidgets);
    expect(find.text('新建提醒与备注'), findsOneWidget);
  });

  testWidgets(
      'Call-Style Alarm is 100% opaque full-screen and displays real extracted message content',
      (WidgetTester tester) async {
    final controller = AppController();
    await controller.init(inMemory: true);
    addTearDown(controller.dispose);

    // Ingest a real extracted message first
    await controller.ingestRawMessage(
      source: MessageSource.wechat,
      sender: 'Director Wang',
      body: 'Urgent: Bring Q4 audit files tomorrow at 3:30pm for the board meeting!',
      skipDedupe: true,
    );

    await tester.binding.setSurfaceSize(const Size(360, 780));
    await tester.pumpWidget(HelpToWatchApp(controller: controller));
    await tester.pumpAndSettle();

    // Ring the real extracted task (the reminder card's "ring now")
    await controller.triggerCallAlarmForTask(controller.activeTasks.first);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(CallAlarmOverlay), findsOneWidget);
    expect(find.text('Director Wang'), findsOneWidget);
    expect(
      find.textContaining('Bring Q4 audit files tomorrow at 3:30pm'),
      findsWidgets,
    );

    // Verify backdrop Material & gradient stops are 100% opaque (alpha == 1.0, no translucent green film!)
    final material = tester.widget<Material>(
      find.descendant(
        of: find.byType(CallAlarmOverlay),
        matching: find.byType(Material),
      ).first,
    );
    expect(material.color?.a, 1.0);

    final backdrop = tester.widget<Container>(
      find.byKey(const Key('call_alarm_opaque_backdrop')),
    );
    final grad = (backdrop.decoration as BoxDecoration).gradient as LinearGradient;
    for (final col in grad.colors) {
      expect(col.a, 1.0);
    }

    // Accepting the call clears the overlay completely AND marks the extracted task done
    await tester.tap(find.text('Accept & Mark Done'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CallAlarmOverlay), findsNothing);
    expect(controller.activeTasks, isEmpty);
    expect(controller.completedTasks.length, 1);
  });

  testWidgets(
      'Mobile 360px English & Chinese screens render with zero overflow and Clear Low-Priority keeps displaying new messages',
      (WidgetTester tester) async {
    final controller = AppController();
    await controller.init(inMemory: true);
    addTearDown(controller.dispose);

    // Narrow Android phone viewport (360 x 780)
    await tester.binding.setSurfaceSize(const Size(360, 780));
    await tester.pumpWidget(HelpToWatchApp(controller: controller));
    await tester.pumpAndSettle();

    // Navigate to Radar screen in English -> verify "Cross-Platform Message Radar" fits cleanly with no overflow
    await tester.tap(find.text('Radar'));
    await tester.pumpAndSettle();
    expect(find.text('Cross-Platform Message Radar'), findsOneWidget);

    // Ingest a low-priority message, tap Clear Low-Priority, then ingest a new message and verify it shows!
    await controller.ingestRawMessage(
      source: MessageSource.qq,
      sender: 'QQ OTP',
      body: 'Your verification code is 112233',
      skipDedupe: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('QQ OTP'), findsOneWidget);

    await tester.tap(find.text('Clear Low-Priority'));
    await tester.pumpAndSettle();
    expect(find.text('QQ OTP'), findsNothing);

    await controller.ingestRawMessage(
      source: MessageSource.wechat,
      sender: 'Alex',
      body: 'Urgent meeting tomorrow at 3:30pm!',
      skipDedupe: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('Alex'), findsOneWidget);

    // Check Remarks, Sources, and Settings (including GitHub Update section) at 360px in English
    await tester.tap(find.text('Remarks'));
    await tester.pumpAndSettle();
    expect(find.text('My Remarks & Follow-up Notes'), findsOneWidget);

    await tester.tap(find.text('Sources'));
    await tester.pumpAndSettle();
    expect(find.text('Message Sources & Device Sync'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Updates (Stable / Beta Channel)'), findsOneWidget);
    expect(find.text('Stable (main)'), findsOneWidget);
    expect(find.text('Beta (Latest)'), findsOneWidget);
    expect(find.text('Check for Updates'), findsOneWidget);

    // Switch to Simplified Chinese on mobile and verify Radar & Settings render cleanly
    await tester.tap(find.text('中文'));
    await tester.pumpAndSettle();
    expect(find.text('版本更新（标准版 / 测试版）'), findsOneWidget);
    expect(find.text('标准版 (main)'), findsOneWidget);
    expect(find.text('测试版 (最新)'), findsOneWidget);

    await tester.tap(find.text('消息雷达'));
    await tester.pumpAndSettle();
    expect(find.text('跨平台消息雷达'), findsOneWidget);
    expect(find.text('Alex'), findsOneWidget);
  });

  testWidgets(
      'v1.2.0 Settings Update Channel, Alarm Ring/Vibrate/Off Modes & Voice Diagnostics render cleanly at 360px in EN & 中文',
      (WidgetTester tester) async {
    final controller = AppController();
    await controller.init(inMemory: true);
    addTearDown(controller.dispose);

    await tester.binding.setSurfaceSize(const Size(360, 780));
    await tester.pumpWidget(HelpToWatchApp(controller: controller));
    await tester.pumpAndSettle();

    // Open Settings tab and toggle Update Channel to Beta (Latest)
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beta (Latest)'));
    await tester.pumpAndSettle();
    expect(controller.settings.updateChannel, UpdateChannel.beta);

    // Scroll down to Section 5 (Call-Style Alarm & Voice Readout)
    final listFinder = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Advanced voice settings'),
      250,
      scrollable: listFinder,
    );
    await tester.pumpAndSettle();

    expect(find.text('Ringtone & Vibration Mode'), findsOneWidget);
    expect(find.text('Test reminder'), findsOneWidget);
    expect(find.text('Test Voice Readout'), findsNothing);
    // Engine details are folded under "Advanced voice settings".
    expect(find.text('System Voice Pack Settings'), findsNothing);
    await tester.tap(find.text('Advanced voice settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('System Voice Pack Settings'),
      250,
      scrollable: listFinder,
    );
    expect(find.textContaining('Device Speech Engine'), findsOneWidget);
    expect(find.text('System Voice Pack Settings'), findsOneWidget);

    // Switch Alarm Mode to Off / Silent and verify hint renders cleanly
    await controller.updateSettings(
      controller.settings.copyWith(alarmSoundMode: AlarmSoundMode.off),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Off mode suppresses ringtone'),
      findsOneWidget,
    );

    // Switch Speech Mode to Neural TTS API and verify responsive narrow-mobile fields render with zero overflow
    await controller.updateSettings(
      controller.settings.copyWith(
        alarmSoundMode: AlarmSoundMode.vibrateOnly,
        speechMode: SpeechMode.neural,
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('System Voice Pack Settings'),
      250,
      scrollable: listFinder,
    );
    await tester.pumpAndSettle();
    expect(find.text('TTS API Base URL (OpenAI-compatible)'), findsOneWidget);
    expect(find.text('TTS Model (e.g. tts-1)'), findsOneWidget);
    expect(find.text('Voice (nova / alloy / shimmer)'), findsOneWidget);

    // Switch to Simplified Chinese and verify labels render with zero overflow
    await tester.tap(find.text('中文'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('安装/配置系统语音包'),
      250,
      scrollable: listFinder,
    );
    await tester.pumpAndSettle();
    expect(find.text('提醒响铃与震动模式'), findsOneWidget);
    expect(find.text('测试提醒'), findsOneWidget);
    expect(find.text('安装/配置系统语音包'), findsOneWidget);
  });

  testWidgets(
      'v1.3.0 In-App Update button, top Update Banner & permission/launched feedback render cleanly at 360px in EN & 中文',
      (WidgetTester tester) async {
    final tempDir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('htw_widget_upd_'),
    ))!;
    addTearDown(() async {
      await tester.runAsync(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
    });

    final apkBytes = Uint8List.fromList([
      0x50,
      0x4B,
      0x03,
      0x04,
      ...List<int>.filled(128, 0x42),
    ]);
    final mockHttp = MockClient((req) async {
      final path = req.url.path;
      if (req.url.host == 'api.github.com' && path.endsWith('/releases')) {
        const tag = 'v1.3.0-beta.25';
        const base =
            'https://github.com/hiworldlain/help-to-watch/releases/download/$tag';
        return http.Response(
          jsonEncode([
            {
              'tag_name': tag,
              'prerelease': true,
              'html_url':
                  'https://github.com/hiworldlain/help-to-watch/releases/tag/$tag',
              'assets': [
                {
                  'name': 'HelpToWatch-$tag-android.apk',
                  'browser_download_url': '$base/HelpToWatch-$tag-android.apk',
                },
                {
                  'name': 'SHA256SUMS.txt',
                  'browser_download_url': '$base/SHA256SUMS.txt',
                },
              ],
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/SHA256SUMS.txt')) {
        return http.Response(
          '${sha256.convert(apkBytes)}  HelpToWatch-v1.3.0-beta.25-android.apk\n',
          200,
        );
      }
      if (path.endsWith('.apk')) {
        return http.Response.bytes(apkBytes, 200);
      }
      return http.Response('', 404);
    });

    final bridge = _WidgetTestInstallBridge();
    final controller = AppController(
      nativeBridge: bridge,
      updateService: _WidgetTestUpdateService(client: mockHttp),
      appUpdater: AppUpdaterService(
        client: mockHttp,
        tempDirProvider: () async => tempDir,
      ),
    );
    await controller.init(inMemory: true);
    addTearDown(controller.dispose);

    await controller.updateSettings(
      controller.settings.copyWith(updateChannel: UpdateChannel.beta),
    );
    await controller.checkForUpdates();

    await tester.binding.setSurfaceSize(const Size(360, 780));
    await tester.pumpWidget(HelpToWatchApp(controller: controller));
    await tester.pumpAndSettle();

    // Top Update Banner shows pre-release tag & 1-click "Update In-App" button
    expect(find.textContaining('v1.3.0-beta.25'), findsOneWidget);
    expect(find.text('Update In-App'), findsOneWidget);

    // Open Settings tab -> one Update In-App button plus a link to the release page
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Update In-App'), findsNWidgets(2)); // Banner + Settings card
    expect(find.text('Browser Download'), findsNothing);

    // Trigger 1-click In-App Update (run real dart:io file stream inside tester.runAsync)
    bridge.nextStatus = NativeInstallStatus.permissionRequired;
    await tester.runAsync(() => controller.startInAppUpdate());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('in_app_update_progress_box')), findsOneWidget);
    expect(find.text('Allow App Installs'), findsOneWidget);

    // Switch to Simplified Chinese at 360px -> verify zero overflow & localized installer completion
    await tester.tap(find.text('中文'));
    await tester.pumpAndSettle();
    expect(find.text('应用内立即更新'), findsNWidgets(2));
    expect(find.text('开启安装权限'), findsOneWidget);

    bridge.nextStatus = NativeInstallStatus.launched;
    await tester.runAsync(() => controller.startInAppUpdate());
    await tester.pumpAndSettle();
    expect(find.textContaining('已启动系统安装程序'), findsOneWidget);
  });
}

class _WidgetTestInstallBridge extends NativePlatformBridge {
  NativeInstallStatus nextStatus = NativeInstallStatus.launched;

  @override
  Future<NativeInstallResult> installUpdatePackage(
    String filePath, {
    bool exitAppOnWindows = true,
  }) async {
    return NativeInstallResult(status: nextStatus);
  }

  @override
  Future<bool> openInstallPermissionSettings() async => true;
}

class _WidgetTestUpdateService extends UpdateService {
  _WidgetTestUpdateService({required super.client});

  @override
  Future<UpdateCheckResult> checkGitHub({
    UpdateChannel channel = UpdateChannel.stable,
    String? currentVersionOverride,
    String? platformOverride,
  }) {
    return super.checkGitHub(
      channel: channel,
      currentVersionOverride: currentVersionOverride ?? '1.3.0-beta.24',
      platformOverride: platformOverride ?? 'android',
    );
  }
}
