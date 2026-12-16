import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:help_to_watch/models/app_settings.dart';
import 'package:help_to_watch/services/app_controller.dart';
import 'package:help_to_watch/services/app_updater_service.dart';
import 'package:help_to_watch/services/native_platform_bridge.dart';
import 'package:help_to_watch/services/update_service.dart';

class _FakeInstallBridge extends NativePlatformBridge {
  NativeInstallResult nextResult = const NativeInstallResult(
    status: NativeInstallStatus.launched,
  );
  int installCalls = 0;
  int permissionSettingsCalls = 0;
  String? lastInstalledPath;

  @override
  Future<NativeInstallResult> installUpdatePackage(
    String filePath, {
    bool exitAppOnWindows = true,
  }) async {
    installCalls++;
    lastInstalledPath = filePath;
    return nextResult;
  }

  @override
  Future<bool> openInstallPermissionSettings() async {
    permissionSettingsCalls++;
    return true;
  }
}

Uint8List _buildFakeApkBytes() {
  // Valid ZIP/APK 'PK\x03\x04' header + payload (> 64 bytes)
  final body = List<int>.generate(256, (i) => i & 0xFF);
  return Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, ...body]);
}

Uint8List _buildFakeExeBytes() {
  // Valid Win32 PE 'MZ' header + payload (> 64 bytes)
  final body = List<int>.generate(256, (i) => (i * 7) & 0xFF);
  return Uint8List.fromList([0x4D, 0x5A, 0x90, 0x00, ...body]);
}

void main() {
  group('AppUpdaterService - Download, Integrity & In-App Install Flow', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('htw_updater_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('streams APK & EXE packages, reports progress, verifies SHA256SUMS.txt, and reuses cache', () async {
      final apkBytes = _buildFakeApkBytes();
      final apkSha = sha256.convert(apkBytes).toString();
      final exeBytes = _buildFakeExeBytes();
      final exeSha = sha256.convert(exeBytes).toString();

      int apkDownloadHits = 0;
      final client = MockClient.streaming((req, bodyStream) async {
        final path = req.url.path;
        if (path.endsWith('/SHA256SUMS.txt')) {
          final sums =
              '$apkSha  HelpToWatch-v1.3.0-beta.15-android.apk\n'
              '$exeSha  HelpToWatch-v1.3.0-beta.15-windows-x64-setup.exe\n';
          return http.StreamedResponse(
            Stream.value(utf8.encode(sums)),
            200,
          );
        }
        if (path.endsWith('HelpToWatch-v1.3.0-beta.15-android.apk')) {
          apkDownloadHits++;
          return http.StreamedResponse(
            Stream.fromIterable([
              apkBytes.sublist(0, 128),
              apkBytes.sublist(128),
            ]),
            200,
            contentLength: apkBytes.length,
          );
        }
        if (path.endsWith('HelpToWatch-v1.3.0-beta.15-windows-x64-setup.exe')) {
          return http.StreamedResponse(
            Stream.value(exeBytes),
            200,
            contentLength: exeBytes.length,
          );
        }
        return http.StreamedResponse(Stream.value(utf8.encode('404')), 404);
      });

      final updater = AppUpdaterService(
        client: client,
        tempDirProvider: () async => tempDir,
      );

      final stages = <InAppUpdateStage>[];
      final file1 = await updater.downloadAndVerifyPackage(
        downloadUrl:
            'https://github.com/hiworldlain/help-to-watch/releases/download/v1.3.0-beta.15/HelpToWatch-v1.3.0-beta.15-android.apk',
        fileName: 'HelpToWatch-v1.3.0-beta.15-android.apk',
        targetTag: 'v1.3.0-beta.15',
        onProgress: (p) => stages.add(p.stage),
      );

      expect(await file1.exists(), isTrue);
      expect(await file1.length(), apkBytes.length);
      expect(stages, contains(InAppUpdateStage.downloading));
      expect(stages, contains(InAppUpdateStage.verifying));
      expect(apkDownloadHits, 1);

      // Second call reuses the verified cached file without re-downloading!
      final file2 = await updater.downloadAndVerifyPackage(
        downloadUrl:
            'https://github.com/hiworldlain/help-to-watch/releases/download/v1.3.0-beta.15/HelpToWatch-v1.3.0-beta.15-android.apk',
        fileName: 'HelpToWatch-v1.3.0-beta.15-android.apk',
      );
      expect(file2.path, file1.path);
      expect(apkDownloadHits, 1);

      // Windows EXE download & MZ header + SHA-256 verification
      final exeFile = await updater.downloadAndVerifyPackage(
        downloadUrl:
            'https://github.com/hiworldlain/help-to-watch/releases/download/v1.3.0-beta.15/HelpToWatch-v1.3.0-beta.15-windows-x64-setup.exe',
        fileName: 'HelpToWatch-v1.3.0-beta.15-windows-x64-setup.exe',
      );
      expect(await exeFile.exists(), isTrue);
      expect(await exeFile.length(), exeBytes.length);
    });

    test('rejects corrupted SHA-256 mismatch and HTML error pages disguised as binaries', () async {
      final apkBytes = _buildFakeApkBytes();
      final wrongSha = '0' * 64;

      final badShaClient = MockClient((req) async {
        if (req.url.path.endsWith('/SHA256SUMS.txt')) {
          return http.Response('$wrongSha  bad.apk\n', 200);
        }
        return http.Response.bytes(apkBytes, 200);
      });

      final updater1 = AppUpdaterService(
        client: badShaClient,
        tempDirProvider: () async => tempDir,
      );

      await expectLater(
        updater1.downloadAndVerifyPackage(
          downloadUrl:
              'https://github.com/hiworldlain/help-to-watch/releases/download/v1.3.0/bad.apk',
          fileName: 'bad.apk',
        ),
        throwsA(isA<UpdateDownloadException>()),
      );

      final htmlClient = MockClient((req) async {
        if (req.url.path.endsWith('/SHA256SUMS.txt')) {
          return http.Response('', 404);
        }
        return http.Response(
          '<!DOCTYPE html><html><body>Captive portal</body></html>' * 3,
          200,
        );
      });

      final updater2 = AppUpdaterService(
        client: htmlClient,
        tempDirProvider: () async => tempDir,
      );

      await expectLater(
        updater2.downloadAndVerifyPackage(
          downloadUrl:
              'https://github.com/hiworldlain/help-to-watch/releases/download/v1.3.0/portal.exe',
          fileName: 'portal.exe',
        ),
        throwsA(isA<UpdateDownloadException>()),
      );
    });

    test('AppController.startInAppUpdate handles permissionRequired and launches installer cleanly', () async {
      final apkBytes = _buildFakeApkBytes();
      final apkSha = sha256.convert(apkBytes).toString();
      int networkDownloads = 0;

      final mockHttp = MockClient((req) async {
        final path = req.url.path;
        if (req.url.host == 'api.github.com' && path.endsWith('/releases')) {
          const tag = 'v1.3.0-beta.20';
          const base = 'https://github.com/hiworldlain/help-to-watch/releases/download/$tag';
          return http.Response(
            jsonEncode([
              {
                'tag_name': tag,
                'prerelease': true,
                'html_url': 'https://github.com/hiworldlain/help-to-watch/releases/tag/$tag',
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
            '$apkSha  HelpToWatch-v1.3.0-beta.20-android.apk\n',
            200,
          );
        }
        if (path.endsWith('HelpToWatch-v1.3.0-beta.20-android.apk')) {
          networkDownloads++;
          return http.Response.bytes(apkBytes, 200);
        }
        return http.Response('Not found', 404);
      });

      final fakeBridge = _FakeInstallBridge()
        ..nextResult = const NativeInstallResult(
          status: NativeInstallStatus.permissionRequired,
        );

      final updateSvc = _PlatformOverrideUpdateService(
        client: mockHttp,
        currentVersion: '1.3.0-beta.19',
        platform: 'android',
      );
      final appUpdater = AppUpdaterService(
        client: mockHttp,
        tempDirProvider: () async => tempDir,
      );

      final controller = AppController(
        nativeBridge: fakeBridge,
        updateService: updateSvc,
        appUpdater: appUpdater,
      );
      await controller.init(inMemory: true);
      addTearDown(controller.dispose);

      await controller.updateSettings(
        controller.settings.copyWith(updateChannel: UpdateChannel.beta),
      );
      final checkRes = await controller.checkForUpdates();
      expect(checkRes.canInstallInApp, isTrue);

      // 1st tap: needs Android "Install Unknown Apps" permission -> caches APK & transitions to permissionRequired
      final status1 = await controller.startInAppUpdate();
      expect(status1, NativeInstallStatus.permissionRequired);
      expect(
        controller.updateProgress.stage,
        InAppUpdateStage.permissionRequired,
      );
      expect(networkDownloads, 1);
      expect(fakeBridge.installCalls, 1);

      // 2nd tap after granting permission -> reuses cached APK (0 extra downloads!) and launches installer
      fakeBridge.nextResult = const NativeInstallResult(
        status: NativeInstallStatus.launched,
      );
      final status2 = await controller.startInAppUpdate();
      expect(status2, NativeInstallStatus.launched);
      expect(controller.updateProgress.stage, InAppUpdateStage.completed);
      expect(networkDownloads, 1);
      expect(fakeBridge.installCalls, 2);
      expect(fakeBridge.lastInstalledPath, endsWith('.apk'));
    });
  });
}

class _PlatformOverrideUpdateService extends UpdateService {
  final String currentVersion;
  final String platform;

  _PlatformOverrideUpdateService({
    required super.client,
    required this.currentVersion,
    required this.platform,
  });

  @override
  Future<UpdateCheckResult> checkGitHub({
    UpdateChannel channel = UpdateChannel.stable,
    String? currentVersionOverride,
    String? platformOverride,
  }) {
    return super.checkGitHub(
      channel: channel,
      currentVersionOverride: currentVersionOverride ?? currentVersion,
      platformOverride: platformOverride ?? platform,
    );
  }
}
