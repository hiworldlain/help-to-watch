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
      // A newer commit on main alone is not an installable update.
      expect(res.hasMainCommitUpdate, isFalse);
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

    test('succeeds with ZERO error on both Stable and Beta channels even when api.github.com returns HTTP 403 rate limit', () async {
      final mockClient = MockClient((request) async {
        // Simulate shared mobile 4G/VPN IP blocked by GitHub REST API rate limit!
        if (request.url.host == 'api.github.com') {
          return http.Response('{"message":"API rate limit exceeded"}', 403);
        }
        if (request.url.path.endsWith('.git/info/refs')) {
          return http.Response(
            '001e# service=git-upload-pack\n'
            '00000159717e673d2630598e09fa7b0224d19b2e04d45112 HEAD\x00multi_ack\n'
            '003d717e673d2630598e09fa7b0224d19b2e04d45112 refs/heads/main\n'
            '0047ab3ed750218c4de2b3def5926d7c8a2e1c0521e3 refs/heads/release/v1.1.0\n'
            '00471b904a7838f4ee8aaf5314d922f7430da7a2a736 refs/heads/release/v1.2.0\n'
            '003ed928ae9ccc18bdaeb92ddf9727f9262c5640a7e0 refs/tags/v1.0.0\n'
            '004120eb9eeb0ae49f5b6eaeac12b079b9342f5a2713 refs/tags/v1.0.0^{}\n',
            200,
          );
        }
        if (request.url.path.endsWith('/releases.atom')) {
          return http.Response(
            '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <link rel="alternate" href="https://github.com/hiworldlain/help-to-watch/releases/tag/v1.0.0"/>
    <title>Help to Watch v1.0.0</title>
  </entry>
</feed>''',
            200,
          );
        }
        if (request.url.path.endsWith('/commits/main.atom')) {
          return http.Response(
            '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <id>tag:github.com,2008:Grit::Commit/717e673d2630598e09fa7b0224d19b2e04d45112</id>
    <link href="https://github.com/hiworldlain/help-to-watch/commit/717e673d2630598e09fa7b0224d19b2e04d45112"/>
    <title>Merge pull request #1 from hiworldlain/release/v1.1.0</title>
    <updated>2026-12-10T11:52:58Z</updated>
  </entry>
</feed>''',
            200,
          );
        }
        if (request.url.path.endsWith('/commits/release/v1.2.0.atom')) {
          return http.Response(
            '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <id>tag:github.com,2008:Grit::Commit/1b904a7838f4ee8aaf5314d922f7430da7a2a736</id>
    <link href="https://github.com/hiworldlain/help-to-watch/commit/1b904a7838f4ee8aaf5314d922f7430da7a2a736"/>
    <title>feat(v1.2.0): voice readout &amp; update channels</title>
    <updated>2026-12-10T12:21:00Z</updated>
  </entry>
</feed>''',
            200,
          );
        }
        if (request.url.host == 'raw.githubusercontent.com' &&
            request.url.path.endsWith('/main/pubspec.yaml')) {
          return http.Response('name: help_to_watch\nversion: 1.1.0+2\n', 200);
        }
        return http.Response('Not found', 404);
      });

      final service = UpdateService(client: mockClient);

      // 1) Beta channel check when already on v1.2.0 (1b904a7) -> ZERO error, up-to-date!
      final betaUpToDate = await service.checkGitHub(
        channel: UpdateChannel.beta,
        currentVersionOverride: '1.2.0',
        currentShaOverride: '1b904a7',
        platformOverride: 'android',
      );
      expect(betaUpToDate.error, isNull);
      expect(betaUpToDate.trackedRef, 'release/v1.2.0');
      expect(betaUpToDate.latestReleaseTag, 'v1.2.0');
      expect(betaUpToDate.shortMainSha, '1b904a7');
      expect(betaUpToDate.latestMainMessage, 'feat(v1.2.0): voice readout & update channels');
      expect(betaUpToDate.hasAnyUpdate, isFalse);

      // 2) Beta channel check from older v1.1.0 -> detects v1.2.0 update cleanly despite 403!
      final betaHasUpdate = await service.checkGitHub(
        channel: UpdateChannel.beta,
        currentVersionOverride: '1.1.0',
        currentShaOverride: 'ab3ed75',
        platformOverride: 'android',
      );
      expect(betaHasUpdate.error, isNull);
      expect(betaHasUpdate.hasReleaseUpdate, isTrue);
      expect(betaHasUpdate.bestUpdateUrl, contains('release%2Fv1.2.0'));

      // 3) Stable channel check -> only published releases count, despite 403!
      //    main's pubspec says 1.1.0 but only v1.0.0 is released, so a v1.0.0
      //    user is up to date (it must not offer the v1.0.0 APK as "v1.1.0").
      final stableRes = await service.checkGitHub(
        channel: UpdateChannel.stable,
        currentVersionOverride: '1.0.0',
        currentShaOverride: '20eb9ee',
        platformOverride: 'android',
      );
      expect(stableRes.error, isNull);
      expect(stableRes.trackedRef, 'main');
      expect(stableRes.latestReleaseTag, 'v1.0.0');
      expect(stableRes.shortMainSha, '717e673');
      expect(stableRes.hasAnyUpdate, isFalse);
    });

    test('Beta channel resolves auto-published GitHub Pre-release direct .apk & .exe assets with canInstallInApp=true even under API 403', () async {
      final mockClient = MockClient((request) async {
        if (request.url.host == 'api.github.com') {
          return http.Response('{"message":"API rate limit exceeded"}', 403);
        }
        if (request.url.path.endsWith('.git/info/refs')) {
          return http.Response(
            '001e# service=git-upload-pack\n'
            '003d717e673d2630598e09fa7b0224d19b2e04d45112 refs/heads/main\n'
            '0047ccc333332630598e09fa7b0224d19b2e04d45112 refs/heads/release/v1.3.0\n'
            '003ed928ae9ccc18bdaeb92ddf9727f9262c5640a7e0 refs/tags/v1.0.0\n'
            '0046ccc333332630598e09fa7b0224d19b2e04d45112 refs/tags/v1.3.0-beta.15\n',
            200,
          );
        }
        if (request.url.path.endsWith('/releases.atom')) {
          return http.Response(
            '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <link rel="alternate" href="https://github.com/hiworldlain/help-to-watch/releases/tag/v1.3.0-beta.15"/>
    <title>Help to Watch v1.3.0-beta.15 — Beta Pre-release</title>
  </entry>
  <entry>
    <link rel="alternate" href="https://github.com/hiworldlain/help-to-watch/releases/tag/v1.0.0"/>
    <title>Help to Watch v1.0.0</title>
  </entry>
</feed>''',
            200,
          );
        }
        if (request.url.path.endsWith('/commits/release/v1.3.0.atom')) {
          return http.Response(
            '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <link href="https://github.com/hiworldlain/help-to-watch/commit/ccc333332630598e09fa7b0224d19b2e04d45112"/>
    <title>feat(v1.3.0): auto pre-release &amp; in-app update</title>
    <updated>2026-12-10T13:00:00Z</updated>
  </entry>
</feed>''',
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final service = UpdateService(client: mockClient);

      // Upgrading from v1.3.0-beta.14 -> v1.3.0-beta.15 on Android
      final androidBeta = await service.checkGitHub(
        channel: UpdateChannel.beta,
        currentVersionOverride: '1.3.0-beta.14',
        currentShaOverride: 'aaa1111',
        platformOverride: 'android',
      );
      expect(androidBeta.error, isNull);
      expect(androidBeta.isBetaBuild, isTrue);
      expect(androidBeta.trackedRef, 'release/v1.3.0');
      expect(androidBeta.latestReleaseTag, 'v1.3.0-beta.15');
      expect(androidBeta.hasReleaseUpdate, isTrue);
      expect(androidBeta.canInstallInApp, isTrue);
      expect(
        androidBeta.directDownloadUrl,
        'https://github.com/hiworldlain/help-to-watch/releases/download/v1.3.0-beta.15/HelpToWatch-v1.3.0-beta.15-android.apk',
      );

      // Upgrading from v1.2.0 -> v1.3.0-beta.15 on Windows x64
      final winBeta = await service.checkGitHub(
        channel: UpdateChannel.beta,
        currentVersionOverride: '1.2.0',
        currentShaOverride: '5dbd9e6',
        platformOverride: 'windows',
      );
      expect(winBeta.canInstallInApp, isTrue);
      expect(
        winBeta.directDownloadUrl,
        'https://github.com/hiworldlain/help-to-watch/releases/download/v1.3.0-beta.15/HelpToWatch-v1.3.0-beta.15-windows-x64-setup.exe',
      );

      // Already running v1.3.0-beta.15 (ccc3333) -> Up to date!
      final alreadyLatest = await service.checkGitHub(
        channel: UpdateChannel.beta,
        currentVersionOverride: '1.3.0-beta.15',
        currentShaOverride: 'ccc3333',
        platformOverride: 'android',
      );
      expect(alreadyLatest.hasAnyUpdate, isFalse);
      expect(alreadyLatest.canInstallInApp, isFalse);
    });
  });
}
