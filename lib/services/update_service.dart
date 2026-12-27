import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/app_info.dart';
import '../models/app_settings.dart';

/// Result of checking GitHub Releases for a newer version.
class UpdateCheckResult {
  final UpdateChannel channel;
  final String currentVersion;
  final String? latestReleaseTag;
  final String? latestReleaseName;
  final String? releaseNotes;
  final String? releasePageUrl;

  /// The installer for this platform (`.apk` / `.exe`), only set when the
  /// release also has a `SHA256SUMS.txt` to check it against.
  final String? directDownloadUrl;
  final String? directDownloadFileName;
  final String? sha256SumsUrl;
  final bool hasReleaseUpdate;

  /// The newest release is a pre-release (Beta channel).
  final bool isBetaBuild;
  final String? error;
  final DateTime checkedAt;

  const UpdateCheckResult({
    this.channel = UpdateChannel.stable,
    required this.currentVersion,
    this.latestReleaseTag,
    this.latestReleaseName,
    this.releaseNotes,
    this.releasePageUrl,
    this.directDownloadUrl,
    this.directDownloadFileName,
    this.sha256SumsUrl,
    this.hasReleaseUpdate = false,
    this.isBetaBuild = false,
    this.error,
    required this.checkedAt,
  });

  bool get hasAnyUpdate => hasReleaseUpdate;

  /// A checked installer for a newer release is ready to download and install.
  bool get canInstallInApp {
    if (!hasReleaseUpdate ||
        directDownloadUrl == null ||
        sha256SumsUrl == null) {
      return false;
    }
    final lower = directDownloadUrl!.toLowerCase();
    return lower.endsWith('.apk') || lower.endsWith('.exe');
  }

  String get bestUpdateUrl => releasePageUrl ?? AppInfo.releasesUrl;
}

/// Checks GitHub Releases for a newer version.
///
/// This is the only source: one call to the Releases API. Stable looks at
/// normal releases, Beta also at pre-releases. Each release is expected to
/// carry the installers and a `SHA256SUMS.txt` (see `.github/workflows`).
class UpdateService {
  final http.Client _client;

  UpdateService({http.Client? client}) : _client = client ?? http.Client();

  static Uri get releasesApiUri => Uri.parse(
    'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/releases?per_page=20',
  );

  Future<UpdateCheckResult> checkGitHub({
    UpdateChannel channel = UpdateChannel.stable,
    String? currentVersionOverride,
    String? platformOverride,
  }) async {
    final currentVersion = currentVersionOverride ?? AppInfo.version;
    final platform = platformOverride ?? Platform.operatingSystem;
    UpdateCheckResult failed(String error) => UpdateCheckResult(
      channel: channel,
      currentVersion: currentVersion,
      error: error,
      checkedAt: DateTime.now(),
    );

    final http.Response resp;
    try {
      resp = await _client
          .get(
            releasesApiUri,
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'HelpToWatch/$currentVersion',
            },
          )
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      return failed('Could not reach GitHub: $e');
    }
    if (resp.statusCode == 403 || resp.statusCode == 429) {
      return failed(
        'GitHub is limiting requests from this network (HTTP ${resp.statusCode}). Try again later.',
      );
    }
    if (resp.statusCode != 200) {
      return failed('GitHub HTTP ${resp.statusCode}');
    }

    final List<Map<String, dynamic>> releases;
    try {
      releases =
          ((jsonDecode(utf8.decode(resp.bodyBytes)) as List?) ?? const [])
              .cast<Map<String, dynamic>>();
    } catch (e) {
      return failed('Unexpected reply from GitHub');
    }

    final best = pickRelease(releases, channel);
    if (best == null) {
      return UpdateCheckResult(
        channel: channel,
        currentVersion: currentVersion,
        checkedAt: DateTime.now(),
      );
    }

    final tag = (best['tag_name'] as String).trim();
    final assets =
        (best['assets'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final installer = pickAssetForPlatform(assets, platform);
    final sums = assets.where(
      (a) => (a['name'] as String? ?? '').toUpperCase() == 'SHA256SUMS.TXT',
    );
    final sumsUrl = sums.isEmpty
        ? null
        : sums.first['browser_download_url'] as String?;

    return UpdateCheckResult(
      channel: channel,
      currentVersion: currentVersion,
      latestReleaseTag: tag,
      latestReleaseName: best['name'] as String?,
      releaseNotes: best['body'] as String?,
      releasePageUrl: best['html_url'] as String?,
      directDownloadUrl: sumsUrl == null
          ? null
          : installer?['browser_download_url'] as String?,
      directDownloadFileName: sumsUrl == null
          ? null
          : installer?['name'] as String?,
      sha256SumsUrl: sumsUrl,
      hasReleaseUpdate: compareVersions(tag, currentVersion) > 0,
      isBetaBuild: best['prerelease'] == true,
      checkedAt: DateTime.now(),
    );
  }

  /// The newest published release for [channel]: Stable skips pre-releases,
  /// Beta takes whichever version is highest.
  static Map<String, dynamic>? pickRelease(
    List<Map<String, dynamic>> releases,
    UpdateChannel channel,
  ) {
    Map<String, dynamic>? best;
    for (final r in releases) {
      if (r['draft'] == true) continue;
      final tag = (r['tag_name'] as String? ?? '').trim();
      if (tag.isEmpty) continue;
      final isPre = r['prerelease'] == true || tag.contains('-');
      if (channel == UpdateChannel.stable && isPre) continue;
      if (best == null ||
          compareVersions(tag, best['tag_name'] as String) > 0) {
        best = r;
      }
    }
    return best;
  }

  /// The installer for this OS: `.apk` on Android, `.exe` on Windows.
  static Map<String, dynamic>? pickAssetForPlatform(
    List<Map<String, dynamic>> assets,
    String platform,
  ) {
    final ext = switch (platform) {
      'android' => '.apk',
      'windows' => '.exe',
      _ => null,
    };
    if (ext == null) return null;
    for (final a in assets) {
      final name = (a['name'] as String? ?? '').toLowerCase();
      if (name.endsWith(ext)) return a;
    }
    return null;
  }

  static List<int> _parseCoreParts(String v) {
    final clean = v
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first
        .split('-')
        .first;
    return clean.split('.').map((part) => int.tryParse(part) ?? 0).toList();
  }

  static String? _extractPrerelease(String v) {
    final noBuild = v
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first;
    final dashIdx = noBuild.indexOf('-');
    if (dashIdx < 0 || dashIdx >= noBuild.length - 1) return null;
    return noBuild.substring(dashIdx + 1).toLowerCase();
  }

  /// Compares ONLY the `major.minor.patch` core numbers (ignoring `-beta.N` / `+build`).
  static int compareCoreVersions(String a, String b) {
    final pa = _parseCoreParts(a);
    final pb = _parseCoreParts(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (int i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  /// Compares two semantic version strings following SemVer 2.0.0 rules, including
  /// pre-release ordering (`1.2.0 < 1.3.0-beta.4 < 1.3.0-beta.12 < 1.3.0-rc.1 < 1.3.0`).
  /// Returns > 0 if [a] is newer than [b], < 0 if older, 0 if equal.
  static int compareVersions(String a, String b) {
    final coreCmp = compareCoreVersions(a, b);
    if (coreCmp != 0) return coreCmp;

    final preA = _extractPrerelease(a);
    final preB = _extractPrerelease(b);
    if (preA == null && preB == null) return 0;
    // Official stable release (no pre-release suffix) is newer than a pre-release of same X.Y.Z
    if (preA == null) return 1;
    if (preB == null) return -1;

    final segsA = preA.split('.');
    final segsB = preB.split('.');
    final minLen = segsA.length < segsB.length ? segsA.length : segsB.length;
    for (int i = 0; i < minLen; i++) {
      final sa = segsA[i];
      final sb = segsB[i];
      if (sa == sb) continue;
      final na = int.tryParse(sa);
      final nb = int.tryParse(sb);
      if (na != null && nb != null) {
        return na.compareTo(nb);
      }
      if (na != null) return -1;
      if (nb != null) return 1;
      return sa.compareTo(sb);
    }
    return segsA.length.compareTo(segsB.length);
  }
}
