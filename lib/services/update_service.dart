import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

import '../core/app_info.dart';
import '../models/app_settings.dart';

/// Parsed Git ref set from `https://github.com/<owner>/<repo>.git/info/refs?service=git-upload-pack`.
class GitRefsSnapshot {
  final Map<String, String> branches; // e.g. 'main' -> sha, 'release/v1.2.0' -> sha
  final Map<String, String> tags;     // e.g. 'v1.0.0' -> sha

  const GitRefsSnapshot({
    this.branches = const {},
    this.tags = const {},
  });

  bool get isEmpty => branches.isEmpty && tags.isEmpty;
}

/// Parsed release entry from GitHub's rate-limit-free `releases.atom` feed.
class AtomReleaseEntry {
  final String tag;
  final String title;
  final String url;
  final bool isPrerelease;

  const AtomReleaseEntry({
    required this.tag,
    required this.title,
    required this.url,
    required this.isPrerelease,
  });
}

/// Parsed commit entry from GitHub's rate-limit-free `commits/<ref>.atom` feed.
class AtomCommitEntry {
  final String sha;
  final String message;
  final String date;

  const AtomCommitEntry({
    required this.sha,
    required this.message,
    required this.date,
  });
}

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

  /// True when a direct platform installer package (.apk on Android, .exe on Windows)
  /// for a newer Release or Pre-release is ready for 1-click in-app installation.
  bool get canInstallInApp {
    if (!hasReleaseUpdate || directDownloadUrl == null) return false;
    final lower = directDownloadUrl!.toLowerCase();
    return lower.endsWith('.apk') || lower.endsWith('.exe');
  }

  String get bestUpdateUrl =>
      directDownloadUrl ?? releasePageUrl ?? AppInfo.releasesUrl;

  String get shortMainSha =>
      (latestMainSha != null && latestMainSha!.length >= 7)
          ? latestMainSha!.substring(0, 7)
          : (latestMainSha ?? '');
}

/// Checks GitHub for updates on Stable (`main`) or Beta (latest test branch / prerelease).
///
/// Uses GitHub's rate-limit-free public endpoints (`git/info/refs`, `releases.atom`,
/// `commits/<ref>.atom`, `raw.githubusercontent.com`) as the primary transport so users
/// on shared 4G/carrier NAT or VPN IPs NEVER hit `api.github.com` HTTP 403 rate limits.
/// Falls back to or enriches with `api.github.com` silently on a best-effort basis.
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
    final webHeaders = <String, String>{
      'User-Agent': 'HelpToWatch/$currentVersion',
      'Accept': '*/*',
    };
    final apiHeaders = <String, String>{
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'HelpToWatch/$currentVersion',
    };

    if (channel == UpdateChannel.beta) {
      return _checkBetaChannel(
        webHeaders: webHeaders,
        apiHeaders: apiHeaders,
        currentVersion: currentVersion,
        currentSha: currentSha,
        platform: platform,
      );
    }
    return _checkStableChannel(
      webHeaders: webHeaders,
      apiHeaders: apiHeaders,
      currentVersion: currentVersion,
      currentSha: currentSha,
      platform: platform,
    );
  }

  /// Stable Channel: tracks official non-prerelease Releases & `main` branch.
  Future<UpdateCheckResult> _checkStableChannel({
    required Map<String, String> webHeaders,
    required Map<String, String> apiHeaders,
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
    String? mainPubspecVersion;
    String? errorMsg;

    // 1. Primary rate-limit-free sources: git info/refs, releases.atom, commits/main.atom, raw pubspec
    final refs = await _fetchGitInfoRefs(webHeaders);
    if (refs.branches.containsKey(AppInfo.defaultBranch)) {
      mainSha = refs.branches[AppInfo.defaultBranch];
    }

    final atomReleases = await _fetchReleasesAtom(webHeaders);
    for (final entry in atomReleases) {
      if (entry.isPrerelease) continue;
      if (latestTag == null || compareVersions(entry.tag, latestTag) > 0) {
        latestTag = entry.tag;
        releaseName = entry.title;
        releasePageUrl = entry.url;
        final built = buildDirectReleaseAsset(entry.tag, platform);
        directUrl = built.$1;
        directFile = built.$2;
      }
    }

    // Also inspect git tags if releases.atom was unavailable
    if (latestTag == null && refs.tags.isNotEmpty) {
      for (final tag in refs.tags.keys) {
        if (tag.contains('-')) continue;
        if (RegExp(r'^[vV]?\d+\.\d+\.\d+$').hasMatch(tag)) {
          if (latestTag == null || compareVersions(tag, latestTag) > 0) {
            latestTag = tag;
            releasePageUrl = '${AppInfo.repoUrl}/releases/tag/$tag';
            final built = buildDirectReleaseAsset(tag, platform);
            directUrl = built.$1;
            directFile = built.$2;
          }
        }
      }
    }

    final mainCommit = await _fetchLatestCommitAtom(
      AppInfo.defaultBranch,
      webHeaders,
    );
    if (mainCommit != null) {
      mainSha ??= mainCommit.sha;
      mainMessage = mainCommit.message;
      mainDate = mainCommit.date;
    }

    mainPubspecVersion = await _fetchPubspecVersion(
      AppInfo.defaultBranch,
      webHeaders,
    );

    // 2. Best-effort REST API enrichment/fallback (403 rate limits are silently ignored when web data exists)
    try {
      final relUri = Uri.parse(
        'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/releases/latest',
      );
      final relResp = await _client
          .get(relUri, headers: apiHeaders)
          .timeout(const Duration(seconds: 8));
      if (relResp.statusCode == 200) {
        final data =
            jsonDecode(utf8.decode(relResp.bodyBytes)) as Map<String, dynamic>;
        final apiTag = data['tag_name'] as String?;
        if (apiTag != null && apiTag.isNotEmpty) {
          latestTag = apiTag;
          releaseName = data['name'] as String? ?? releaseName;
          releaseNotes = data['body'] as String? ?? releaseNotes;
          releasePageUrl = data['html_url'] as String? ?? releasePageUrl;
          final assets =
              (data['assets'] as List?)?.cast<Map<String, dynamic>>() ??
              const [];
          final picked = pickAssetForPlatform(assets, platform);
          if (picked != null) {
            directUrl = picked['browser_download_url'] as String?;
            directFile = picked['name'] as String?;
          }
        }
      } else if (latestTag == null && mainSha == null) {
        errorMsg = _friendlyHttpError(relResp.statusCode);
      }
    } catch (e) {
      if (latestTag == null && mainSha == null) errorMsg = '$e';
    }

    if (mainSha == null || mainMessage == null) {
      try {
        final mainUri = Uri.parse(
          'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/commits/${AppInfo.defaultBranch}',
        );
        final mainResp = await _client
            .get(mainUri, headers: apiHeaders)
            .timeout(const Duration(seconds: 8));
        if (mainResp.statusCode == 200) {
          final data =
              jsonDecode(utf8.decode(mainResp.bodyBytes))
                  as Map<String, dynamic>;
          mainSha = data['sha'] as String? ?? mainSha;
          final commit = data['commit'] as Map<String, dynamic>?;
          final rawMsg = (commit?['message'] as String? ?? '').trim();
          if (rawMsg.isNotEmpty) {
            mainMessage = rawMsg.split('\n').first.trim();
          }
          final committer = commit?['committer'] as Map<String, dynamic>?;
          mainDate ??= committer?['date'] as String?;
        } else if (latestTag == null && mainSha == null) {
          errorMsg ??= _friendlyHttpError(mainResp.statusCode);
        }
      } catch (e) {
        if (latestTag == null && mainSha == null) errorMsg ??= '$e';
      }
    }

    // If main branch pubspec is ahead of latest published Release tag, reflect it gracefully
    final effectiveStableVersion =
        (mainPubspecVersion != null &&
            (latestTag == null ||
                compareVersions(mainPubspecVersion, latestTag) > 0))
        ? 'v$mainPubspecVersion'
        : latestTag;

    final cmpVersion = effectiveStableVersion != null
        ? compareVersions(effectiveStableVersion, currentVersion)
        : 0;
    final hasReleaseUpdate =
        effectiveStableVersion != null && cmpVersion > 0;

    final hasMainCommitUpdate = currentSha.isNotEmpty &&
        mainSha != null &&
        mainSha.isNotEmpty &&
        !mainSha.startsWith(currentSha) &&
        !currentSha.startsWith(mainSha) &&
        (effectiveStableVersion == null || cmpVersion >= 0);

    return UpdateCheckResult(
      channel: UpdateChannel.stable,
      trackedRef: AppInfo.defaultBranch,
      currentVersion: currentVersion,
      currentSha: currentSha,
      latestReleaseTag: effectiveStableVersion,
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
      error: (effectiveStableVersion == null && mainSha == null)
          ? errorMsg
          : null,
      checkedAt: DateTime.now(),
    );
  }

  /// Beta Channel: tracks the newest version across ALL Releases (including pre-releases)
  /// AND newest `release/v*` test branches without depending on rate-limited `api.github.com`.
  Future<UpdateCheckResult> _checkBetaChannel({
    required Map<String, String> webHeaders,
    required Map<String, String> apiHeaders,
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

    // 1. Primary rate-limit-free discovery: git info/refs + releases.atom
    final refs = await _fetchGitInfoRefs(webHeaders);
    for (final entry in refs.branches.entries) {
      final version = extractBranchVersion(entry.key);
      if (version == null) continue;
      if (bestBranchVersion == null ||
          compareVersions(version, bestBranchVersion) > 0) {
        bestBranchVersion = version;
        bestBranchName = entry.key;
        bestBranchSha = entry.value;
      }
    }

    final atomReleases = await _fetchReleasesAtom(webHeaders);
    for (final entry in atomReleases) {
      if (bestReleaseTag == null ||
          compareVersions(entry.tag, bestReleaseTag) > 0) {
        bestReleaseTag = entry.tag;
        bestReleaseName = entry.title;
        bestReleasePageUrl = entry.url;
        bestReleaseIsPre = entry.isPrerelease;
        final built = buildDirectReleaseAsset(entry.tag, platform);
        bestReleaseDirectUrl = built.$1;
        bestReleaseFileName = built.$2;
      }
    }

    // Also inspect git tags from info/refs so newly published Pre-releases are discovered
    // instantaneously even before GitHub's Atom feed CDN refreshes!
    for (final tag in refs.tags.keys) {
      if (!RegExp(r'^[vV]?\d+\.\d+\.\d+(?:-[\w.]+)?$').hasMatch(tag)) continue;
      if (bestReleaseTag == null || compareVersions(tag, bestReleaseTag) > 0) {
        bestReleaseTag = tag;
        bestReleaseName = 'Help to Watch $tag';
        bestReleasePageUrl = '${AppInfo.repoUrl}/releases/tag/$tag';
        bestReleaseIsPre = tag.contains('-');
        final built = buildDirectReleaseAsset(tag, platform);
        bestReleaseDirectUrl = built.$1;
        bestReleaseFileName = built.$2;
      }
    }

    // 2. Best-effort REST API enrichment / fallback (403 rate limits are silently ignored when web data exists)
    try {
      final relsUri = Uri.parse(
        'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/releases?per_page=10',
      );
      final resp = await _client
          .get(relsUri, headers: apiHeaders)
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final list =
            (jsonDecode(utf8.decode(resp.bodyBytes)) as List?)
                ?.cast<Map<String, dynamic>>() ??
            const [];
        for (final item in list) {
          if (item['draft'] == true) continue;
          final tag = (item['tag_name'] as String? ?? '').trim();
          if (tag.isEmpty) continue;
          final cmp = bestReleaseTag == null
              ? 1
              : compareVersions(tag, bestReleaseTag);
          if (cmp >= 0) {
            bestReleaseTag = tag;
            bestReleaseName = item['name'] as String? ?? bestReleaseName;
            bestReleaseNotes = item['body'] as String? ?? bestReleaseNotes;
            bestReleasePageUrl =
                item['html_url'] as String? ?? bestReleasePageUrl;
            bestReleaseIsPre = item['prerelease'] == true || tag.contains('-');
            final assets =
                (item['assets'] as List?)?.cast<Map<String, dynamic>>() ??
                const [];
            final picked = pickAssetForPlatform(assets, platform);
            if (picked != null) {
              bestReleaseDirectUrl =
                  picked['browser_download_url'] as String? ??
                  bestReleaseDirectUrl;
              bestReleaseFileName =
                  picked['name'] as String? ?? bestReleaseFileName;
            } else if (cmp > 0) {
              final built = buildDirectReleaseAsset(tag, platform);
              bestReleaseDirectUrl = built.$1;
              bestReleaseFileName = built.$2;
            }
          }
        }
      } else if (refs.isEmpty && atomReleases.isEmpty) {
        errorMsg = _friendlyHttpError(resp.statusCode);
      }
    } catch (e) {
      if (refs.isEmpty && atomReleases.isEmpty) errorMsg = '$e';
    }

    if (refs.isEmpty) {
      try {
        final brUri = Uri.parse(
          'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/branches?per_page=30',
        );
        final resp = await _client
            .get(brUri, headers: apiHeaders)
            .timeout(const Duration(seconds: 8));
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
        if (atomReleases.isEmpty) errorMsg ??= '$e';
      }
    }

    // 3. Determine whether an unpublished `release/v*` branch has a strictly higher X.Y.Z core
    // version than the newest published Release/Pre-release (e.g., before its first pre-release builds).
    // When `v1.3.0-beta.N` is published for `release/v1.3.0`, compareCoreVersions == 0 so we
    // use the published Pre-release and its direct .apk / -setup.exe installer asset!
    final branchBeatsRelease = bestBranchVersion != null &&
        (bestReleaseTag == null ||
            compareCoreVersions(bestBranchVersion, bestReleaseTag) > 0);

    String trackedRef = AppInfo.defaultBranch;
    String? latestTag = bestReleaseTag;
    String? releaseName = bestReleaseName;
    String? releasePageUrl = bestReleasePageUrl ?? AppInfo.releasesUrl;
    String? directUrl = bestReleaseDirectUrl;
    String? directFile = bestReleaseFileName;
    bool isBetaBuild = bestReleaseIsPre;

    Future<void> populateBranchCommitDetails(String branch) async {
      final commitAtom = await _fetchLatestCommitAtom(branch, webHeaders);
      if (commitAtom != null) {
        bestBranchSha ??= commitAtom.sha;
        bestBranchMessage = commitAtom.message;
        bestBranchDate = commitAtom.date;
      } else {
        try {
          final commitUri = Uri.parse(
            'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/commits/${Uri.encodeComponent(branch)}',
          );
          final cResp = await _client
              .get(commitUri, headers: apiHeaders)
              .timeout(const Duration(seconds: 6));
          if (cResp.statusCode == 200) {
            final data =
                jsonDecode(utf8.decode(cResp.bodyBytes))
                    as Map<String, dynamic>;
            bestBranchSha = data['sha'] as String? ?? bestBranchSha;
            final commit = data['commit'] as Map<String, dynamic>?;
            final rawMsg = (commit?['message'] as String? ?? '').trim();
            bestBranchMessage = rawMsg.split('\n').first.trim();
            final committer = commit?['committer'] as Map<String, dynamic>?;
            bestBranchDate = committer?['date'] as String?;
          }
        } catch (_) {}
      }
    }

    if (branchBeatsRelease && bestBranchName != null) {
      trackedRef = bestBranchName;
      latestTag = 'v$bestBranchVersion';
      releaseName = 'Beta Test Build ($bestBranchName)';
      releasePageUrl =
          '${AppInfo.repoUrl}/actions?query=branch%3A${Uri.encodeComponent(bestBranchName)}';
      directUrl = null;
      directFile = null;
      isBetaBuild = true;

      await populateBranchCommitDetails(bestBranchName);

      // Best-effort CI artifact direct download link via REST API (silently skipped on HTTP 403!)
      try {
        final runsUri = Uri.parse(
          'https://api.github.com/repos/${AppInfo.repoOwner}/${AppInfo.repoName}/actions/runs?branch=${Uri.encodeComponent(bestBranchName)}&status=success&per_page=1',
        );
        final rResp = await _client
            .get(runsUri, headers: apiHeaders)
            .timeout(const Duration(seconds: 6));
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
                  .get(artUri, headers: apiHeaders)
                  .timeout(const Duration(seconds: 6));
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
        compareCoreVersions(bestBranchVersion ?? '0', bestReleaseTag) == 0) {
      trackedRef = bestBranchName;
      await populateBranchCommitDetails(bestBranchName);
    } else if (bestReleaseTag != null && bestReleaseIsPre) {
      trackedRef = bestReleaseTag;
      if (refs.branches.containsKey(AppInfo.defaultBranch)) {
        bestBranchSha ??= refs.branches[AppInfo.defaultBranch];
      }
    } else if (refs.branches.containsKey(AppInfo.defaultBranch)) {
      bestBranchSha ??= refs.branches[AppInfo.defaultBranch];
    }

    final hasReleaseUpdate =
        latestTag != null && compareVersions(latestTag, currentVersion) > 0;
    final branchSha = bestBranchSha;
    final hasCommitUpdate = currentSha.isNotEmpty &&
        branchSha != null &&
        branchSha.isNotEmpty &&
        !branchSha.startsWith(currentSha) &&
        !currentSha.startsWith(branchSha) &&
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

  // -------------------- Rate-Limit-Free GitHub Web Fetchers --------------------

  Future<GitRefsSnapshot> _fetchGitInfoRefs(Map<String, String> headers) async {
    try {
      final uri = Uri.parse(
        '${AppInfo.repoUrl}.git/info/refs?service=git-upload-pack',
      );
      final resp = await _client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        return parseGitInfoRefs(utf8.decode(resp.bodyBytes, allowMalformed: true));
      }
    } catch (_) {}
    return const GitRefsSnapshot();
  }

  Future<List<AtomReleaseEntry>> _fetchReleasesAtom(
    Map<String, String> headers,
  ) async {
    try {
      final uri = Uri.parse('${AppInfo.repoUrl}/releases.atom');
      final resp = await _client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        return parseReleasesAtom(utf8.decode(resp.bodyBytes, allowMalformed: true));
      }
    } catch (_) {}
    return const [];
  }

  Future<AtomCommitEntry?> _fetchLatestCommitAtom(
    String ref,
    Map<String, String> headers,
  ) async {
    try {
      final uri = Uri.parse('${AppInfo.repoUrl}/commits/$ref.atom');
      final resp = await _client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        return parseCommitsAtom(utf8.decode(resp.bodyBytes, allowMalformed: true));
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _fetchPubspecVersion(
    String ref,
    Map<String, String> headers,
  ) async {
    try {
      final uri = Uri.parse(
        'https://raw.githubusercontent.com/${AppInfo.repoOwner}/${AppInfo.repoName}/$ref/pubspec.yaml',
      );
      final resp = await _client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        return parsePubspecVersion(utf8.decode(resp.bodyBytes, allowMalformed: true));
      }
    } catch (_) {}
    return null;
  }

  // -------------------- Pure Static Parsers (Tested in test/) --------------------

  /// Parses Git smart-HTTP `info/refs?service=git-upload-pack` into branches & tags.
  static GitRefsSnapshot parseGitInfoRefs(String body) {
    final branches = <String, String>{};
    final tags = <String, String>{};
    final regex = RegExp(r'([0-9a-f]{40})\s+refs/(heads|tags)/([^\s\x00]+)');
    for (final m in regex.allMatches(body)) {
      final sha = m.group(1)!;
      final kind = m.group(2)!;
      final name = m.group(3)!;
      if (name.endsWith('^{}')) continue;
      if (kind == 'heads') {
        branches[name] = sha;
      } else {
        tags[name] = sha;
      }
    }
    return GitRefsSnapshot(branches: branches, tags: tags);
  }

  /// Parses GitHub `releases.atom` XML into structured release entries.
  static List<AtomReleaseEntry> parseReleasesAtom(String xml) {
    final results = <AtomReleaseEntry>[];
    final entryRe = RegExp(r'<entry>([\s\S]*?)</entry>');
    final hrefRe = RegExp(r'href="([^"]+/releases/tag/([^"]+))"');
    final titleRe = RegExp(r'<title[^>]*>([\s\S]*?)</title>');

    for (final m in entryRe.allMatches(xml)) {
      final block = m.group(1)!;
      final hrefMatch = hrefRe.firstMatch(block);
      if (hrefMatch == null) continue;
      final url = hrefMatch.group(1)!.trim();
      final tag = Uri.decodeComponent(hrefMatch.group(2)!.trim());
      final rawTitle = titleRe.firstMatch(block)?.group(1) ?? tag;
      final title = _unescapeXml(rawTitle).trim();
      final lower = '$tag $title'.toLowerCase();
      final isPre = tag.contains('-') ||
          lower.contains('beta') ||
          lower.contains('alpha') ||
          lower.contains('rc') ||
          lower.contains('pre-release');
      results.add(
        AtomReleaseEntry(
          tag: tag,
          title: title,
          url: url,
          isPrerelease: isPre,
        ),
      );
    }
    return results;
  }

  /// Parses the newest `<entry>` from GitHub `commits/<ref>.atom`.
  static AtomCommitEntry? parseCommitsAtom(String xml) {
    final entryMatch = RegExp(r'<entry>([\s\S]*?)</entry>').firstMatch(xml);
    if (entryMatch == null) return null;
    final block = entryMatch.group(1)!;
    final shaMatch =
        RegExp(r'/commit/([0-9a-f]{7,40})').firstMatch(block) ??
        RegExp(r'Grit::Commit/([0-9a-f]{7,40})').firstMatch(block);
    if (shaMatch == null) return null;
    final sha = shaMatch.group(1)!;
    final rawTitle =
        RegExp(r'<title[^>]*>([\s\S]*?)</title>').firstMatch(block)?.group(1) ??
        '';
    final date =
        RegExp(r'<updated>([\s\S]*?)</updated>').firstMatch(block)?.group(1)?.trim() ??
        '';
    return AtomCommitEntry(
      sha: sha,
      message: _unescapeXml(rawTitle).replaceAll(RegExp(r'\s+'), ' ').trim(),
      date: date,
    );
  }

  /// Parses `version: X.Y.Z+N` from `pubspec.yaml` -> `X.Y.Z`.
  static String? parsePubspecVersion(String yaml) {
    final m = RegExp(
      r'^\s*version:\s*([vV]?\d+\.\d+\.\d+)',
      multiLine: true,
    ).firstMatch(yaml);
    return m?.group(1)?.replaceFirst(RegExp(r'^[vV]'), '');
  }

  /// Builds deterministic direct download URL for our published Release asset convention.
  static (String?, String?) buildDirectReleaseAsset(
    String tag,
    String platform,
  ) {
    final normalizedTag = tag.startsWith('v') || tag.startsWith('V')
        ? tag
        : 'v$tag';
    if (platform == 'android') {
      final file = 'HelpToWatch-$normalizedTag-android.apk';
      return (
        '${AppInfo.repoUrl}/releases/download/$tag/$file',
        file,
      );
    }
    if (platform == 'windows') {
      final file = 'HelpToWatch-$normalizedTag-windows-x64-setup.exe';
      return (
        '${AppInfo.repoUrl}/releases/download/$tag/$file',
        file,
      );
    }
    return (null, null);
  }

  static String _unescapeXml(String s) {
    return s
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
  }

  static String _friendlyHttpError(int statusCode) {
    if (statusCode == 403 || statusCode == 429) {
      return 'GitHub API rate limit reached on current IP (HTTP $statusCode). Please retry in a moment or tap Open Releases.';
    }
    return 'GitHub HTTP $statusCode';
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

  static List<int> _parseCoreParts(String v) {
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
