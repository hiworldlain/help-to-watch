import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
      expect(res.hasReleaseUpdate, isTrue);
      expect(res.hasMainCommitUpdate, isTrue);
      expect(res.latestReleaseTag, 'v1.2.0');
      expect(res.shortMainSha, 'abcdef1');
      expect(res.latestMainMessage, 'feat: add auto update button');
      expect(res.bestUpdateUrl, endsWith('HelpToWatch-v1.2.0-android.apk'));
    });
  });
}
