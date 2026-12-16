import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:help_to_watch/models/app_settings.dart';
import 'package:help_to_watch/services/update_service.dart';

void main() {
  group('UpdateService - Version Comparison & Asset Picking', () {
    test('compares semantic versions & SemVer 2.0.0 pre-releases accurately', () {
      expect(UpdateService.compareVersions('v1.2.0', '1.1.0'), greaterThan(0));
      expect(UpdateService.compareVersions('v1.1.0', '1.1.0'), 0);
      expect(UpdateService.compareVersions('1.0.9', '1.1.0'), lessThan(0));
      expect(UpdateService.compareVersions('2.0.0', 'v1.9.9'), greaterThan(0));

      // v1.3.0 Pre-release ordering: 1.2.0 < 1.3.0-beta.4 < 1.3.0-beta.14 < 1.3.0-rc.1 < 1.3.0
      expect(
        UpdateService.compareVersions('v1.3.0-beta.4', '1.2.0'),
        greaterThan(0),
      );
      expect(
        UpdateService.compareVersions('v1.3.0-beta.14', 'v1.3.0-beta.4'),
        greaterThan(0),
      );
      expect(
        UpdateService.compareVersions('v1.3.0-rc.1', 'v1.3.0-beta.14'),
        greaterThan(0),
      );
      expect(
        UpdateService.compareVersions('v1.3.0', '1.3.0-beta.14'),
        greaterThan(0),
      );
      expect(
        UpdateService.compareVersions('1.3.0-beta.14', 'v1.3.0-beta.14'),
        0,
      );
      expect(
        UpdateService.compareCoreVersions('1.3.0', 'v1.3.0-beta.14'),
        0,
      );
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

    Map<String, dynamic> release(
      String tag, {
      bool pre = false,
      bool draft = false,
      bool sums = true,
    }) =>
        {
          'tag_name': tag,
          'name': 'Help to Watch $tag',
          'body': 'Notes for $tag',
          'html_url': 'https://github.com/hiworldlain/help-to-watch/releases/tag/$tag',
          'prerelease': pre,
          'draft': draft,
          'assets': [
            {
              'name': 'HelpToWatch-$tag-android.apk',
              'browser_download_url': 'https://github.com/hiworldlain/help-to-watch/releases/download/$tag/HelpToWatch-$tag-android.apk',
            },
            {
              'name': 'HelpToWatch-$tag-windows-x64-setup.exe',
              'browser_download_url': 'https://github.com/hiworldlain/help-to-watch/releases/download/$tag/HelpToWatch-$tag-windows-x64-setup.exe',
            },
            if (sums)
              {
                'name': 'SHA256SUMS.txt',
                'browser_download_url': 'https://github.com/hiworldlain/help-to-watch/releases/download/$tag/SHA256SUMS.txt',
              },
          ],
        };

    UpdateService serviceReturning(List<Map<String, dynamic>> releases,
        {int status = 200, List<Uri>? calls}) {
      return UpdateService(
        client: MockClient((req) async {
          calls?.add(req.url);
          return http.Response(jsonEncode(releases), status);
        }),
      );
    }

    test('Stable finds the newest normal release and skips pre-releases and drafts', () async {
      final calls = <Uri>[];
      final svc = serviceReturning([
        release('v1.4.0-beta.2', pre: true),
        release('v1.5.0', draft: true),
        release('v1.3.0'),
        release('v1.2.0'),
      ], calls: calls);
      final res = await svc.checkGitHub(
        currentVersionOverride: '1.2.0',
        platformOverride: 'android',
      );
      expect(calls.single.host, 'api.github.com');
      expect(res.error, isNull);
      expect(res.latestReleaseTag, 'v1.3.0');
      expect(res.hasAnyUpdate, isTrue);
      expect(res.isBetaBuild, isFalse);
      expect(res.directDownloadFileName, 'HelpToWatch-v1.3.0-android.apk');
      expect(res.sha256SumsUrl, endsWith('/v1.3.0/SHA256SUMS.txt'));
      expect(res.canInstallInApp, isTrue);
      expect(res.releasePageUrl, endsWith('/releases/tag/v1.3.0'));
    });

    test('Beta also takes pre-releases', () async {
      final svc = serviceReturning([
        release('v1.3.0'),
        release('v1.4.0-beta.2', pre: true),
      ]);
      final res = await svc.checkGitHub(
        channel: UpdateChannel.beta,
        currentVersionOverride: '1.3.0',
        platformOverride: 'windows',
      );
      expect(res.latestReleaseTag, 'v1.4.0-beta.2');
      expect(res.isBetaBuild, isTrue);
      expect(res.directDownloadFileName, endsWith('-setup.exe'));
      expect(res.canInstallInApp, isTrue);
    });

    test('no update when already on the newest version', () async {
      final res = await serviceReturning([release('v1.3.0')]).checkGitHub(
        currentVersionOverride: '1.3.0',
        platformOverride: 'android',
      );
      expect(res.hasAnyUpdate, isFalse);
      expect(res.canInstallInApp, isFalse);
    });

    test('a release without SHA256SUMS.txt is offered only as a page link', () async {
      final res = await serviceReturning([release('v1.3.0', sums: false)])
          .checkGitHub(
        currentVersionOverride: '1.2.0',
        platformOverride: 'android',
      );
      expect(res.hasAnyUpdate, isTrue);
      expect(res.canInstallInApp, isFalse);
      expect(res.directDownloadUrl, isNull);
      expect(res.bestUpdateUrl, endsWith('/releases/tag/v1.3.0'));
    });

    test('a GitHub rate limit gives a clear error, not a false update', () async {
      final res = await serviceReturning(const [], status: 403).checkGitHub(
        currentVersionOverride: '1.2.0',
        platformOverride: 'android',
      );
      expect(res.error, contains('403'));
      expect(res.hasAnyUpdate, isFalse);
    });
  });
}
