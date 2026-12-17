import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/app_info.dart';

enum InAppUpdateStage {
  idle,
  downloading,
  verifying,
  installing,
  permissionRequired,
  completed,
  failed,
}

class InAppUpdateProgress {
  final InAppUpdateStage stage;
  final int receivedBytes;
  final int totalBytes;
  final String? targetTag;
  final String? filePath;
  final String? errorMessage;

  const InAppUpdateProgress({
    this.stage = InAppUpdateStage.idle,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.targetTag,
    this.filePath,
    this.errorMessage,
  });

  bool get isBusy =>
      stage == InAppUpdateStage.downloading ||
      stage == InAppUpdateStage.verifying ||
      stage == InAppUpdateStage.installing;

  double? get fraction =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null;

  int get percent => fraction != null ? (fraction! * 100).round() : 0;

  String get formattedBytes {
    String fmtMb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);
    if (totalBytes > 0) {
      return '${fmtMb(receivedBytes)} / ${fmtMb(totalBytes)} MB';
    }
    if (receivedBytes > 0) {
      return '${fmtMb(receivedBytes)} MB';
    }
    return '';
  }

  InAppUpdateProgress copyWith({
    InAppUpdateStage? stage,
    int? receivedBytes,
    int? totalBytes,
    String? targetTag,
    String? filePath,
    String? errorMessage,
    bool clearError = false,
  }) {
    return InAppUpdateProgress(
      stage: stage ?? this.stage,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      targetTag: targetTag ?? this.targetTag,
      filePath: filePath ?? this.filePath,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class UpdateDownloadException implements Exception {
  final String message;
  const UpdateDownloadException(this.message);

  @override
  String toString() => message;
}

/// Streams, verifies (binary header + SHA-256), and caches GitHub Release / Pre-release
/// installer packages (`.apk` on Android, `-setup.exe` on Windows x64) for in-app updates.
class AppUpdaterService {
  final http.Client _client;
  final Future<Directory> Function() _tempDirProvider;

  AppUpdaterService({
    http.Client? client,
    Future<Directory> Function()? tempDirProvider,
  }) : _client = client ?? http.Client(),
       _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  /// Downloads and verifies an update package, emitting progress updates along the way.
  Future<File> downloadAndVerifyPackage({
    required String downloadUrl,
    required String fileName,
    String? targetTag,
    String? expectedSha256,
    String? sha256SumsUrl,
    bool checkRemoteSha256 = true,
    bool requireSha256 = true,
    void Function(InAppUpdateProgress progress)? onProgress,
  }) async {
    final safeName = sanitizeFileName(fileName);
    final baseTemp = await _tempDirProvider();
    final updatesDir = Directory(p.join(baseTemp.path, 'helptowatch_updates'));
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }

    final finalFile = File(p.join(updatesDir.path, safeName));
    final partFile = File(p.join(updatesDir.path, '$safeName.part'));

    // Resolve optional remote SHA-256 checksum from sibling SHA256SUMS.txt
    String? resolvedSha256 = expectedSha256?.trim().toLowerCase();
    if ((resolvedSha256 == null || resolvedSha256.isEmpty) &&
        checkRemoteSha256) {
      final sumsUrl = sha256SumsUrl ?? deriveSha256SumsUrl(downloadUrl);
      if (sumsUrl != null) {
        resolvedSha256 = await _tryFetchRemoteSha256(sumsUrl, safeName);
      }
    }
    // Never install a file that can't be checked.
    if ((resolvedSha256 == null || resolvedSha256.isEmpty) && requireSha256) {
      throw const UpdateDownloadException(
        'No SHA-256 checksum could be found for this update, so it was not installed. Download it from the release page instead.',
      );
    }

    // Reuse already-downloaded verified package if present (e.g. after Android permission grant)
    if (await finalFile.exists()) {
      final existingLen = await finalFile.length();
      if (existingLen > 64 &&
          await _hasValidBinaryHeader(finalFile, safeName)) {
        if (resolvedSha256 == null ||
            (await computeFileSha256(finalFile)) == resolvedSha256) {
          onProgress?.call(
            InAppUpdateProgress(
              stage: InAppUpdateStage.verifying,
              receivedBytes: existingLen,
              totalBytes: existingLen,
              targetTag: targetTag,
              filePath: finalFile.path,
            ),
          );
          return finalFile;
        }
      }
      try {
        await finalFile.delete();
      } catch (_) {}
    }

    if (await partFile.exists()) {
      try {
        await partFile.delete();
      } catch (_) {}
    }

    onProgress?.call(
      InAppUpdateProgress(
        stage: InAppUpdateStage.downloading,
        receivedBytes: 0,
        totalBytes: 0,
        targetTag: targetTag,
      ),
    );

    final req = http.Request('GET', Uri.parse(downloadUrl));
    req.headers['User-Agent'] = 'HelpToWatch/${AppInfo.version}';
    req.headers['Accept'] = 'application/octet-stream, */*';

    final streamed = await _client
        .send(req)
        .timeout(const Duration(seconds: 30));

    if (streamed.statusCode != 200) {
      throw UpdateDownloadException(
        'Download failed (HTTP ${streamed.statusCode})',
      );
    }

    final totalBytes = streamed.contentLength ?? 0;
    int receivedBytes = 0;
    int lastReportedBytes = 0;

    final sink = partFile.openWrite();
    try {
      await for (final chunk in streamed.stream.timeout(
        const Duration(seconds: 45),
      )) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (receivedBytes - lastReportedBytes >= 32768 ||
            (totalBytes > 0 && receivedBytes >= totalBytes)) {
          lastReportedBytes = receivedBytes;
          onProgress?.call(
            InAppUpdateProgress(
              stage: InAppUpdateStage.downloading,
              receivedBytes: receivedBytes,
              totalBytes: totalBytes,
              targetTag: targetTag,
            ),
          );
        }
      }
      await sink.flush();
    } catch (e) {
      await sink.close();
      try {
        if (await partFile.exists()) await partFile.delete();
      } catch (_) {}
      if (e is UpdateDownloadException) rethrow;
      throw UpdateDownloadException('Network error during download: $e');
    }
    await sink.close();

    if (receivedBytes <= 0 || (totalBytes > 0 && receivedBytes != totalBytes)) {
      try {
        if (await partFile.exists()) await partFile.delete();
      } catch (_) {}
      throw UpdateDownloadException(
        'Incomplete download ($receivedBytes / $totalBytes bytes)',
      );
    }

    onProgress?.call(
      InAppUpdateProgress(
        stage: InAppUpdateStage.verifying,
        receivedBytes: receivedBytes,
        totalBytes: totalBytes > 0 ? totalBytes : receivedBytes,
        targetTag: targetTag,
      ),
    );

    if (!await _hasValidBinaryHeader(partFile, safeName)) {
      try {
        await partFile.delete();
      } catch (_) {}
      throw const UpdateDownloadException(
        'Invalid package header (corrupted file or HTML error page)',
      );
    }

    if (resolvedSha256 != null && resolvedSha256.isNotEmpty) {
      final actualSha = await computeFileSha256(partFile);
      if (actualSha != resolvedSha256) {
        try {
          await partFile.delete();
        } catch (_) {}
        throw const UpdateDownloadException(
          'SHA-256 checksum verification failed',
        );
      }
    }

    if (await finalFile.exists()) {
      await finalFile.delete();
    }
    return partFile.rename(finalFile.path);
  }

  Future<String?> _tryFetchRemoteSha256(String sumsUrl, String fileName) async {
    try {
      final resp = await _client
          .get(
            Uri.parse(sumsUrl),
            headers: {'User-Agent': 'HelpToWatch/${AppInfo.version}'},
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
        return parseSha256ForFile(text, fileName);
      }
    } catch (_) {}
    return null;
  }

  static String sanitizeFileName(String raw) {
    final base = p.basename(raw.trim());
    if (base.isEmpty) return 'HelpToWatch-update.bin';
    return base.replaceAll(RegExp(r'[^a-zA-Z0-9._+-]'), '_');
  }

  /// Derives sibling `SHA256SUMS.txt` URL from a GitHub Release asset download URL.
  static String? deriveSha256SumsUrl(String downloadUrl) {
    final uri = Uri.tryParse(downloadUrl.trim());
    if (uri == null || uri.pathSegments.length < 2) return null;
    if (!uri.path.contains('/releases/download/')) return null;
    final parentSegments = uri.pathSegments.sublist(
      0,
      uri.pathSegments.length - 1,
    );
    return uri
        .replace(
          pathSegments: [...parentSegments, 'SHA256SUMS.txt'],
          query: null,
        )
        .toString();
  }

  /// Parses standard `sha256sum` output (`<64-hex>  <filename>`) for [fileName].
  static String? parseSha256ForFile(String sumsContent, String fileName) {
    final target = fileName.trim();
    if (target.isEmpty) return null;
    for (final rawLine in sumsContent.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final match = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$').firstMatch(line);
      if (match == null) continue;
      final hash = match.group(1)!.toLowerCase();
      final entryFile = p.basename(match.group(2)!.trim());
      if (entryFile == target) {
        return hash;
      }
    }
    return null;
  }

  static Future<String> computeFileSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }

  static Future<bool> _hasValidBinaryHeader(File file, String fileName) async {
    final lower = fileName.toLowerCase();
    final raf = await file.open(mode: FileMode.read);
    try {
      final header = await raf.read(4);
      if (header.length < 2) return false;
      if (lower.endsWith('.apk') || lower.endsWith('.zip')) {
        // ZIP / APK magic header: 'PK' (0x50, 0x4B)
        return header[0] == 0x50 && header[1] == 0x4B;
      }
      if (lower.endsWith('.exe')) {
        // Win32 PE executable magic header: 'MZ' (0x4D, 0x5A)
        return header[0] == 0x4D && header[1] == 0x5A;
      }
      return true;
    } finally {
      await raf.close();
    }
  }
}
