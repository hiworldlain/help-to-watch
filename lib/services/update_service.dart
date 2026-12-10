import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

import '../core/app_info.dart';

/// Result of checking GitHub Releases and the `main` branch for newer versions.
class UpdateCheckResult {
  final String currentVersion;
  final String currentSha;
  final String? latestReleaseTag;
  final String? latestReleaseName;
  final String? releaseNotes;
  final String? releasePageUrl;
  final String? directDownloadUrl;
  final String? directDownloadFileName;
  final String? latestMainSha;
  final String? latestMainMessage;
  final String? latestMainDate;
  final bool hasReleaseUpdate;
  final bool hasMainCommitUpdate;
  final String? error;
  final DateTime checkedAt;

  const UpdateCheckResult({
    required this.currentVersion,
    required this.currentSha,
    this.latestReleaseTag,
    this.latestReleaseName,
    this.releaseNotes,
    this.releasePageUrl,
    this.directDownloadUrl,
    this.directDownloadFileName,
    this.latestMainSha,
    this.latestMainMessage,
    this.latestMainDate,
    this.hasReleaseUpdate = false,
    this.hasMainCommitUpdate = false,
    this.error,
    required this.checkedAt,
  });

  bool get hasAnyUpdate => hasReleaseUpdate || hasMainCommitUpdate;

  String get bestUpdateUrl =>
      directDownloadUrl ?? releasePageUrl ?? AppInfo.releasesUrl;

  String get shortMainSha =>
      (latestMainSha != null && latestMainSha!.length >= 7)
          ? latestMainSha!.substring(0, 7)
          : (latestMainSha ?? '');
}

/// Checks GitHub Releases and the `main` branch of `hiworldlain/help-to-watch`
/// for new versions and picks the right installer/APK download URL per platform.
class UpdateService {
  final http.Client _client;

  UpdateService({http.Client? client}) : _client = client ?? http.Client();

  Future<UpdateCheckResult> checkGitHub({
    String? currentVersionOverride,
    String? currentShaOverride,
    String? platformOverride,
  }) async {
    final currentVersion = currentVersionOverride ?? AppInfo.version;
    final currentSha = currentShaOverride ?? AppInfo.gitSha;
    final platform = platformOverride ?? Platform.operatingSystem;
    final headers = <String, String>{
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'HelpToWatch/$currentVersion',
    };

    String? latestTag;
    String? releaseName;
    String? releaseNotes;
    String? releasePageUrl;
    String? directUrl;
    String? directFile;
    String? mainSha;
    String? mainMessage;
    String? mainDate;
    String? errorMsg;

    // 1. Check latest GitHub Release
    try {
      final relUri = Uri.parse(
        'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/releases/latest',
      );
      final relResp = await _client
          .get(relUri, headers: headers)
          .timeout(const Duration(seconds: 10));
      if (relResp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(relResp.bodyBytes)) as Map<String, dynamic>;
        latestTag = data['tag_name'] as String?;
        releaseName = data['name'] as String?;
        releaseNotes = data['body'] as String?;
        releasePageUrl = data['html_url'] as String?;

        final assets = (data['assets'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
        final picked = pickAssetForPlatform(assets, platform);
        if (picked != null) {
          directUrl = picked['browser_download_url'] as String?;
          directFile = picked['name'] as String?;
        }
      } else if (relResp.statusCode != 404) {
        errorMsg = 'GitHub Releases HTTP ${relResp.statusCode}';
      }
    } catch (e) {
      errorMsg = '$e';
    }

    // 2. Check latest commit on `main` branch
    try {
      final mainUri = Uri.parse(
        'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/commits/${AppInfo.defaultBranch}',
      );
      final mainResp = await _client
          .get(mainUri, headers: headers)
          .timeout(const Duration(seconds: 10));
      if (mainResp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(mainResp.bodyBytes)) as Map<String, dynamic>;
        mainSha = data['sha'] as String?;
        final commit = data['commit'] as Map<String, dynamic>?;
        final rawMsg = (commit?['message'] as String? ?? '').trim();
        mainMessage = rawMsg.split('\n').first.trim();
        final committer = commit?['committer'] as Map<String, dynamic>?;
        mainDate = committer?['date'] as String?;
        // Clear earlier non-fatal error if main check succeeded
        if (latestTag != null) errorMsg = null;
      } else {
        errorMsg ??= 'GitHub main HTTP ${mainResp.statusCode}';
      }
    } catch (e) {
      errorMsg ??= '$e';
    }

    final hasReleaseUpdate = latestTag != null &&
        compareVersions(latestTag, currentVersion) > 0;

    final hasMainCommitUpdate = currentSha.isNotEmpty &&
        mainSha != null &&
        mainSha.isNotEmpty &&
        !mainSha.startsWith(currentSha) &&
        !currentSha.startsWith(mainSha);

    return UpdateCheckResult(
      currentVersion: currentVersion,
      currentSha: currentSha,
      latestReleaseTag: latestTag,
      latestReleaseName: releaseName,
      releaseNotes: releaseNotes,
      releasePageUrl: releasePageUrl ?? AppInfo.releasesUrl,
      directDownloadUrl: directUrl,
      directDownloadFileName: directFile,
      latestMainSha: mainSha,
      latestMainMessage: mainMessage,
      latestMainDate: mainDate,
      hasReleaseUpdate: hasReleaseUpdate,
      hasMainCommitUpdate: hasMainCommitUpdate,
      error: (latestTag == null && mainSha == null) ? errorMsg : null,
      checkedAt: DateTime.now(),
    );
  }

  /// Picks the best downloadable release asset for the current OS (`android` -> `.apk`,
  /// `windows` -> `-setup.exe` fallback to `.zip`).
  static Map<String, dynamic>? pickAssetForPlatform(
    List<Map<String, dynamic>> assets,
    String platform,
  ) {
    if (assets.isEmpty) return null;
    if (platform == 'android') {
      for (final a in assets) {
        final name = (a['name'] as String? ?? '').toLowerCase();
        if (name.endsWith('.apk')) return a;
      }
    } else if (platform == 'windows') {
      for (final a in assets) {
        final name = (a['name'] as String? ?? '').toLowerCase();
        if (name.endsWith('-setup.exe') || name.endsWith('.exe')) return a;
      }
      for (final a in assets) {
        final name = (a['name'] as String? ?? '').toLowerCase();
        if (name.contains('windows') && name.endsWith('.zip')) return a;
      }
    }
    return null;
  }

  /// Compares two semantic version strings (e.g. `v1.2.0` vs `1.1.0`).
  /// Returns > 0 if [a] is newer than [b], < 0 if older, 0 if equal.
  static int compareVersions(String a, String b) {
    List<int> parse(String v) {
      final clean = v.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('-').first;
      return clean
          .split('.')
          .map((part) => int.tryParse(part) ?? 0)
          .toList();
    }

    final pa = parse(a);
    final pb = parse(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (int i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }
}
