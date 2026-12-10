import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:help_to_watch/models/app_settings.dart';
import 'package:help_to_watch/services/update_service.dart';

void main() {
  group('UpdateService - Version Comparison & Asset Picking', () {
    test('compares semantic versions accurately with or without v prefix', () {
      expect(UpdateService.compareVersions('v1.2.0', '1.1.0'), greaterThan(0));
      expect(UpdateService.compareVersions('v1.1.0', '1.1.0'), 0);
      expect(UpdateService.compareVersions('1.0.9', '1.1.0'), lessThan(0));
      expect(UpdateService.compareVersions('2.0.0', 'v1.9.9'), greaterThan(0));
    });

    test('picks .apk for android and -setup.exe for windows', () {
      final assets = [
        {
          'name': 'HelpToWatch-v1.2.0-android.apk',
          'browser_download_url': 'https://example.com/android.apk',
        },
        {
          'name': 'HelpToWatch-v1.2.0-windows-x64-portable.zip',
          'browser_download_url': 'https://example.com/portable.zip',
        },
        {
          'name': 'HelpToWatch-v1.2.0-windows-x64-setup.exe',
          'browser_download_url': 'https://example.com/setup.exe',
        },
      ];

      expect(
        UpdateService.pickAssetForPlatform(assets, 'android')?['name'],
        'HelpToWatch-v1.2.0-android.apk',
      );
      expect(
        UpdateService.pickAssetForPlatform(assets, 'windows')?['name'],
        'HelpToWatch-v1.2.0-windows-x64-setup.exe',
      );
    });

    test('detects newer GitHub Release and main branch commits via API', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/releases/latest')) {
          return http.Response(
            jsonEncode({
              'tag_name': 'v1.2.0',
              'name': 'Help to Watch v1.2.0',
              'html_url': 'https://github.com/hiworldlain/help-to-watch/releases/tag/v1.2.0',
              'body': 'New features',
              'assets': [
                {
                  'name': 'HelpToWatch-v1.2.0-android.apk',
                  'browser_download_url':
                      'https://github.com/hiworldlain/help-to-watch/releases/download/v1.2.0/HelpToWatch-v1.2.0-android.apk',
                },
                {
                  'name': 'HelpToWatch-v1.2.0-windows-x64-setup.exe',
                  'browser_download_url':
                      'https://github.com/hiworldlain/help-to-watch/releases/download/v1.2.0/HelpToWatch-v1.2.0-windows-x64-setup.exe',
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/commits/main')) {
          return http.Response(
            jsonEncode({
              'sha': 'abcdef1234567890',
              'commit': {
                'message': 'feat: add auto update button\n\nmore details',
                'committer': {'date': '2026-12-10T10:00:00Z'},
              },
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final service = UpdateService(client: mockClient);
      final res = await service.checkGitHub(
        currentVersionOverride: '1.1.0',
        currentShaOverride: '1111111',
        platformOverride: 'android',
      );

      expect(res.error, isNull);
      expect(res.channel, UpdateChannel.stable);
      expect(res.trackedRef, 'main');
      expect(res.hasReleaseUpdate, isTrue);
      expect(res.hasMainCommitUpdate, isTrue);
      expect(res.latestReleaseTag, 'v1.2.0');
      expect(res.shortMainSha, 'abcdef1');
      expect(res.latestMainMessage, 'feat: add auto update button');
      expect(res.bestUpdateUrl, endsWith('HelpToWatch-v1.2.0-android.apk'));
    });

    test('Beta channel tracks latest release/v* branch and resolves CI artifact download URL', () async {
      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/releases')) {
          return http.Response(
            jsonEncode([
              {
                'tag_name': 'v1.0.0',
                'name': 'Help to Watch v1.0.0',
                'prerelease': false,
                'draft': false,
                'html_url': 'https://github.com/hiworldlain/help-to-watch/releases/tag/v1.0.0',
                'assets': [],
              },
            ]),
            200,
          );
        }
        if (path.endsWith('/branches')) {
          return http.Response(
            jsonEncode([
              {
                'name': 'main',
                'commit': {'sha': '20eb9ee0000000'},
              },
              {
                'name': 'release/v1.1.0',
                'commit': {'sha': 'ab3ed750000000'},
              },
              {
                'name': 'release/v1.2.0',
                'commit': {'sha': '0a0e2ae9999999'},
              },
            ]),
            200,
          );
        }
        if (path.contains('/commits/release%2Fv1.2.0') ||
            path.endsWith('/commits/release/v1.2.0')) {
          return http.Response(
            jsonEncode({
              'sha': '0a0e2ae9999999',
              'commit': {
                'message': 'feat(v1.2.0): voice readout & ring modes',
                'committer': {'date': '2026-12-10T12:00:00Z'},
              },
            }),
            200,
          );
        }
        if (path.endsWith('/actions/runs')) {
          return http.Response(
            jsonEncode({
              'workflow_runs': [
                {
                  'id': 987654,
                  'html_url': 'https://github.com/hiworldlain/help-to-watch/actions/runs/987654',
                },
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/actions/runs/987654/artifacts')) {
          return http.Response(
            jsonEncode({
              'artifacts': [
                {'id': 111, 'name': 'help-to-watch-v1.2.0-android-apk', 'expired': false},
                {'id': 222, 'name': 'help-to-watch-v1.2.0-windows-x64', 'expired': false},
              ],
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final service = UpdateService(client: mockClient);
      final androidRes = await service.checkGitHub(
        channel: UpdateChannel.beta,
        currentVersionOverride: '1.1.0',
        currentShaOverride: 'ab3ed75',
        platformOverride: 'android',
      );

      expect(androidRes.error, isNull);
      expect(androidRes.channel, UpdateChannel.beta);
      expect(androidRes.isBetaBuild, isTrue);
      expect(androidRes.trackedRef, 'release/v1.2.0');
      expect(androidRes.latestReleaseTag, 'v1.2.0');
      expect(androidRes.hasReleaseUpdate, isTrue);
      expect(
        androidRes.bestUpdateUrl,
        'https://github.com/hiworldlain/help-to-watch/actions/runs/987654/artifacts/111',
      );

      final winRes = await service.checkGitHub(
        channel: UpdateChannel.beta,
        currentVersionOverride: '1.1.0',
        currentShaOverride: 'ab3ed75',
        platformOverride: 'windows',
      );
      expect(
        winRes.bestUpdateUrl,
        'https://github.com/hiworldlain/help-to-watch/actions/runs/987654/artifacts/222',
      );
    });

    test('extracts semantic versions cleanly from release/beta branch names', () {
      expect(UpdateService.extractBranchVersion('release/v1.2.0'), '1.2.0');
      expect(UpdateService.extractBranchVersion('beta/1.3.0-rc.1'), '1.3.0-rc.1');
      expect(UpdateService.extractBranchVersion('main'), isNull);
      expect(UpdateService.extractBranchVersion('feature/foo'), isNull);
    });
  });
}
