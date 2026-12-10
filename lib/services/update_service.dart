import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

import '../core/app_info.dart';
import '../models/app_settings.dart';

/// Result of checking GitHub for updates on either the Stable (`main`) or Beta (latest) channel.
class UpdateCheckResult {
  final UpdateChannel channel;
  final String trackedRef; // e.g. 'main' or 'release/v1.2.0'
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
  final bool isBetaBuild;
  final String? error;
  final DateTime checkedAt;

  const UpdateCheckResult({
    this.channel = UpdateChannel.stable,
    this.trackedRef = AppInfo.defaultBranch,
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
    this.isBetaBuild = false,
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

/// Checks GitHub Releases, `main` branch (Stable channel), or newest pre-releases &
/// `release/v*` test builds (Beta channel) for `hiworldlain/help-to-watch`.
class UpdateService {
  final http.Client _client;

  UpdateService({http.Client? client}) : _client = client ?? http.Client();

  Future<UpdateCheckResult> checkGitHub({
    UpdateChannel channel = UpdateChannel.stable,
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

    if (channel == UpdateChannel.beta) {
      return _checkBetaChannel(
        headers: headers,
        currentVersion: currentVersion,
        currentSha: currentSha,
        platform: platform,
      );
    }
    return _checkStableChannel(
      headers: headers,
      currentVersion: currentVersion,
      currentSha: currentSha,
      platform: platform,
    );
  }

  /// Stable Channel: tracks official non-prerelease GitHub Releases & `main` branch.
  Future<UpdateCheckResult> _checkStableChannel({
    required Map<String, String> headers,
    required String currentVersion,
    required String currentSha,
    required String platform,
  }) async {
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

    // 1. Check latest official stable GitHub Release
    try {
      final relUri = Uri.parse(
        'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/releases/latest',
      );
      final relResp = await _client
          .get(relUri, headers: headers)
          .timeout(const Duration(seconds: 10));
      if (relResp.statusCode == 200) {
        final data =
            jsonDecode(utf8.decode(relResp.bodyBytes)) as Map<String, dynamic>;
        latestTag = data['tag_name'] as String?;
        releaseName = data['name'] as String?;
        releaseNotes = data['body'] as String?;
        releasePageUrl = data['html_url'] as String?;

        final assets =
            (data['assets'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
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
        final data =
            jsonDecode(utf8.decode(mainResp.bodyBytes)) as Map<String, dynamic>;
        mainSha = data['sha'] as String?;
        final commit = data['commit'] as Map<String, dynamic>?;
        final rawMsg = (commit?['message'] as String? ?? '').trim();
        mainMessage = rawMsg.split('\n').first.trim();
        final committer = commit?['committer'] as Map<String, dynamic>?;
        mainDate = committer?['date'] as String?;
        if (latestTag != null) errorMsg = null;
      } else {
        errorMsg ??= 'GitHub main HTTP ${mainResp.statusCode}';
      }
    } catch (e) {
      errorMsg ??= '$e';
    }

    final cmpRelease =
        latestTag != null ? compareVersions(latestTag, currentVersion) : 0;
    final hasReleaseUpdate = latestTag != null && cmpRelease > 0;

    // Only flag a main-commit update if the installed version isn't strictly newer than main's release
    final hasMainCommitUpdate = currentSha.isNotEmpty &&
        mainSha != null &&
        mainSha.isNotEmpty &&
        !mainSha.startsWith(currentSha) &&
        !currentSha.startsWith(mainSha) &&
        (latestTag == null || cmpRelease >= 0);

    return UpdateCheckResult(
      channel: UpdateChannel.stable,
      trackedRef: AppInfo.defaultBranch,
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
      isBetaBuild: false,
      error: (latestTag == null && mainSha == null) ? errorMsg : null,
      checkedAt: DateTime.now(),
    );
  }

  /// Beta Channel: tracks the newest version across ALL Releases (including pre-releases)
  /// AND `release/v*` test branches with their latest successful CI build artifacts.
  Future<UpdateCheckResult> _checkBetaChannel({
    required Map<String, String> headers,
    required String currentVersion,
    required String currentSha,
    required String platform,
  }) async {
    String? bestReleaseTag;
    String? bestReleaseName;
    String? bestReleaseNotes;
    String? bestReleasePageUrl;
    String? bestReleaseDirectUrl;
    String? bestReleaseFileName;
    bool bestReleaseIsPre = false;

    String? bestBranchName;
    String? bestBranchVersion;
    String? bestBranchSha;
    String? bestBranchMessage;
    String? bestBranchDate;
    String? errorMsg;

    // 1. Scan all non-draft GitHub Releases (including prereleases)
    try {
      final relsUri = Uri.parse(
        'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/releases?per_page=10',
      );
      final resp = await _client
          .get(relsUri, headers: headers)
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final list =
            (jsonDecode(utf8.decode(resp.bodyBytes)) as List?)
                ?.cast<Map<String, dynamic>>() ??
            const [];
        for (final item in list) {
          if (item['draft'] == true) continue;
          final tag = (item['tag_name'] as String? ?? '').trim();
          if (tag.isEmpty) continue;
          if (bestReleaseTag == null ||
              compareVersions(tag, bestReleaseTag) > 0) {
            bestReleaseTag = tag;
            bestReleaseName = item['name'] as String?;
            bestReleaseNotes = item['body'] as String?;
            bestReleasePageUrl = item['html_url'] as String?;
            bestReleaseIsPre = item['prerelease'] == true;
            final assets =
                (item['assets'] as List?)?.cast<Map<String, dynamic>>() ??
                const [];
            final picked = pickAssetForPlatform(assets, platform);
            bestReleaseDirectUrl = picked?['browser_download_url'] as String?;
            bestReleaseFileName = picked?['name'] as String?;
          }
        }
      } else {
        errorMsg = 'GitHub Releases HTTP ${resp.statusCode}';
      }
    } catch (e) {
      errorMsg = '$e';
    }

    // 2. Scan all branches for newest `release/vX.Y.Z` test branch
    try {
      final brUri = Uri.parse(
        'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/branches?per_page=30',
      );
      final resp = await _client
          .get(brUri, headers: headers)
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final list =
            (jsonDecode(utf8.decode(resp.bodyBytes)) as List?)
                ?.cast<Map<String, dynamic>>() ??
            const [];
        for (final br in list) {
          final name = (br['name'] as String? ?? '').trim();
          final version = extractBranchVersion(name);
          if (version == null) continue;
          if (bestBranchVersion == null ||
              compareVersions(version, bestBranchVersion) > 0) {
            bestBranchVersion = version;
            bestBranchName = name;
            final commit = br['commit'] as Map<String, dynamic>?;
            bestBranchSha = commit?['sha'] as String?;
          }
        }
      }
    } catch (e) {
      errorMsg ??= '$e';
    }

    // 3. Determine whether the newest `release/v*` branch is ahead of the newest Release
    final branchBeatsRelease = bestBranchVersion != null &&
        (bestReleaseTag == null ||
            compareVersions(bestBranchVersion, bestReleaseTag) > 0);

    String trackedRef = AppInfo.defaultBranch;
    String? latestTag = bestReleaseTag;
    String? releaseName = bestReleaseName;
    String? releasePageUrl = bestReleasePageUrl ?? AppInfo.releasesUrl;
    String? directUrl = bestReleaseDirectUrl;
    String? directFile = bestReleaseFileName;
    bool isBetaBuild = bestReleaseIsPre;

    if (branchBeatsRelease && bestBranchName != null) {
      trackedRef = bestBranchName;
      latestTag = 'v$bestBranchVersion';
      releaseName = 'Beta Test Build ($bestBranchName)';
      releasePageUrl =
          '${AppInfo.repoUrl}/actions?query=branch%3A${Uri.encodeComponent(bestBranchName)}';
      directUrl = null;
      directFile = null;
      isBetaBuild = true;

      // Fetch commit info for the beta branch
      try {
        final commitUri = Uri.parse(
          'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/commits/${Uri.encodeComponent(bestBranchName)}',
        );
        final cResp = await _client
            .get(commitUri, headers: headers)
            .timeout(const Duration(seconds: 10));
        if (cResp.statusCode == 200) {
          final data =
              jsonDecode(utf8.decode(cResp.bodyBytes)) as Map<String, dynamic>;
          bestBranchSha = data['sha'] as String? ?? bestBranchSha;
          final commit = data['commit'] as Map<String, dynamic>?;
          final rawMsg = (commit?['message'] as String? ?? '').trim();
          bestBranchMessage = rawMsg.split('\n').first.trim();
          final committer = commit?['committer'] as Map<String, dynamic>?;
          bestBranchDate = committer?['date'] as String?;
        }
      } catch (_) {}

      // Fetch latest successful GitHub Actions run + matching platform artifact link
      try {
        final runsUri = Uri.parse(
          'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/actions/runs?branch=${Uri.encodeComponent(bestBranchName)}&status=success&per_page=1',
        );
        final rResp = await _client
            .get(runsUri, headers: headers)
            .timeout(const Duration(seconds: 10));
        if (rResp.statusCode == 200) {
          final data =
              jsonDecode(utf8.decode(rResp.bodyBytes)) as Map<String, dynamic>;
          final runs =
              (data['workflow_runs'] as List?)?.cast<Map<String, dynamic>>() ??
              const [];
          if (runs.isNotEmpty) {
            final run = runs.first;
            final runId = run['id'];
            final runHtmlUrl = run['html_url'] as String?;
            if (runHtmlUrl != null && runHtmlUrl.isNotEmpty) {
              releasePageUrl = runHtmlUrl;
            }
            if (runId != null) {
              final artUri = Uri.parse(
                'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/actions/runs/$runId/artifacts',
              );
              final aResp = await _client
                  .get(artUri, headers: headers)
                  .timeout(const Duration(seconds: 10));
              if (aResp.statusCode == 200) {
                final aData =
                    jsonDecode(utf8.decode(aResp.bodyBytes))
                        as Map<String, dynamic>;
                final arts =
                    (aData['artifacts'] as List?)
                        ?.cast<Map<String, dynamic>>() ??
                    const [];
                final pickedArt = pickArtifactForPlatform(arts, platform);
                if (pickedArt != null && pickedArt['id'] != null) {
                  directUrl =
                      '${AppInfo.repoUrl}/actions/runs/$runId/artifacts/${pickedArt['id']}';
                  directFile = pickedArt['name'] as String?;
                }
              }
            }
          }
        }
      } catch (_) {}
    } else if (bestBranchName != null &&
        bestReleaseTag != null &&
        compareVersions(bestBranchVersion ?? '0', bestReleaseTag) == 0) {
      trackedRef = bestBranchName;
    }

    final hasReleaseUpdate =
        latestTag != null && compareVersions(latestTag, currentVersion) > 0;
    final hasCommitUpdate = currentSha.isNotEmpty &&
        bestBranchSha != null &&
        bestBranchSha.isNotEmpty &&
        !bestBranchSha.startsWith(currentSha) &&
        !currentSha.startsWith(bestBranchSha) &&
        (latestTag == null || compareVersions(latestTag, currentVersion) >= 0);

    return UpdateCheckResult(
      channel: UpdateChannel.beta,
      trackedRef: trackedRef,
      currentVersion: currentVersion,
      currentSha: currentSha,
      latestReleaseTag: latestTag,
      latestReleaseName: releaseName,
      releaseNotes: bestReleaseNotes,
      releasePageUrl: releasePageUrl,
      directDownloadUrl: directUrl,
      directDownloadFileName: directFile,
      latestMainSha: bestBranchSha,
      latestMainMessage: bestBranchMessage,
      latestMainDate: bestBranchDate,
      hasReleaseUpdate: hasReleaseUpdate,
      hasMainCommitUpdate: hasCommitUpdate,
      isBetaBuild: isBetaBuild,
      error: (latestTag == null && bestBranchSha == null) ? errorMsg : null,
      checkedAt: DateTime.now(),
    );
  }

  /// Extracts semantic version from a release branch name like `release/v1.2.0` -> `1.2.0`.
  static String? extractBranchVersion(String branchName) {
    final m = RegExp(
      r'^(?:release|beta|test)/[vV]?(\d+\.\d+\.\d+(?:[-+][\w.]+)?)$',
    ).firstMatch(branchName.trim());
    return m?.group(1);
  }

  /// Picks the matching GitHub Actions build artifact for the current OS.
  static Map<String, dynamic>? pickArtifactForPlatform(
    List<Map<String, dynamic>> artifacts,
    String platform,
  ) {
    for (final a in artifacts) {
      if (a['expired'] == true) continue;
      final name = (a['name'] as String? ?? '').toLowerCase();
      if (platform == 'android' && name.contains('android')) return a;
      if (platform == 'windows' && name.contains('windows')) return a;
    }
    return null;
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
      final clean = v
          .trim()
          .replaceFirst(RegExp(r'^[vV]'), '')
          .split('+')
          .first
          .split('-')
          .first;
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
