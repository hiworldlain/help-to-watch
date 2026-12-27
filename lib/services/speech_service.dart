import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/app_settings.dart';
import '../models/reminder_task.dart';

/// Diagnostics reported by the native OS TTS engine (Android TextToSpeech / Windows OneCore+SAPI).
class TtsDiagnostics {
  final bool available;
  final String engineName;
  final bool hasChineseVoice;
  final bool hasEnglishVoice;
  final int installedVoiceCount;
  final String details;

  const TtsDiagnostics({
    this.available = false,
    this.engineName = '',
    this.hasChineseVoice = false,
    this.hasEnglishVoice = false,
    this.installedVoiceCount = 0,
    this.details = '',
  });

  factory TtsDiagnostics.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return const TtsDiagnostics();
    return TtsDiagnostics(
      available: map['available'] == true,
      engineName: map['engineName'] as String? ?? '',
      hasChineseVoice: map['hasChineseVoice'] == true,
      hasEnglishVoice: map['hasEnglishVoice'] == true,
      installedVoiceCount: (map['installedVoiceCount'] as num?)?.toInt() ?? 0,
      details: map['details'] as String? ?? '',
    );
  }
}

/// Builds clean, complete spoken scripts from extracted reminder tasks and automatically
/// detects whether the content is Chinese or English so the right voice is always selected.
class SpeechScriptBuilder {
  static final RegExp _cjkRegex = RegExp(r'[\u4e00-\u9fff]');
  static final RegExp _latinRegex = RegExp(r'[A-Za-z]');

  /// Detects `'zh'` or `'en'` directly from the text being spoken so Chinese messages
  /// still speak with a Chinese voice even if the app UI is currently in English.
  static String detectLanguage(String text, {String fallback = 'en'}) {
    final cjkCount = _cjkRegex.allMatches(text).length;
    final latinCount = _latinRegex.allMatches(text).length;
    if (cjkCount >= 2) return 'zh';
    if (cjkCount == 1 && latinCount < 4) return 'zh';
    if (latinCount >= 3 && cjkCount == 0) return 'en';
    return fallback;
  }

  /// Builds a rich, natural spoken readout containing source, sender, task title,
  /// scheduled event time, remark, and original extracted message (without duplicate phrases).
  static ({String text, String languageCode}) buildCallScript(
    ReminderTask task, {
    required bool uiZh,
  }) {
    final rawPool = '${task.title} ${task.remark} ${task.originalMessage}'
        .trim();
    final lang = detectLanguage(rawPool, fallback: uiZh ? 'zh' : 'en');
    final zh = lang == 'zh';

    final parts = <String>[];

    final sourceLabel = task.source.label(zh: zh);
    final sender = task.sender.trim();
    final title = task.title.trim();
    final remark = task.remark.trim();
    final original = task.originalMessage.trim();

    if (zh) {
      if (sender.isNotEmpty) {
        parts.add('重要日程来电提醒，来自$sourceLabel的$sender');
      } else {
        parts.add('重要日程来电提醒，来自$sourceLabel');
      }
      if (title.isNotEmpty) {
        parts.add('事项：$title');
      }
      if (task.eventTime != null) {
        final tStr = DateFormat('M月d日 H点m分').format(task.eventTime!);
        parts.add('时间：$tStr');
      }
      if (remark.isNotEmpty && !_isMostlyContained(remark, title)) {
        parts.add('备注：$remark');
      }
      if (original.isNotEmpty &&
          !_isMostlyContained(original, remark) &&
          !_isMostlyContained(original, title)) {
        parts.add('原消息内容：$original');
      }
    } else {
      if (sender.isNotEmpty) {
        parts.add('Important reminder call from $sender on $sourceLabel');
      } else {
        parts.add('Important reminder call from $sourceLabel');
      }
      if (title.isNotEmpty) {
        parts.add('Task: $title');
      }
      if (task.eventTime != null) {
        final tStr = DateFormat('MMMM d, h:mm a').format(task.eventTime!);
        parts.add('Scheduled for $tStr');
      }
      if (remark.isNotEmpty && !_isMostlyContained(remark, title)) {
        parts.add('Remark: $remark');
      }
      if (original.isNotEmpty &&
          !_isMostlyContained(original, remark) &&
          !_isMostlyContained(original, title)) {
        parts.add('Original message: $original');
      }
    }

    var combined = parts
        .join(zh ? '。' : '. ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (combined.length > 420) {
      combined = '${combined.substring(0, 417)}...';
    }
    return (text: combined, languageCode: lang);
  }

  static bool _isMostlyContained(String needle, String haystack) {
    final a = needle.trim().toLowerCase();
    final b = haystack.trim().toLowerCase();
    if (a.isEmpty) return true;
    if (b.isEmpty) return false;
    return b.contains(a);
  }
}

/// Optional Neural TTS synthesis service supporting OpenAI `/v1/audio/speech` and
/// any OpenAI-compatible Neural TTS endpoint (e.g. OpenAI `tts-1` / `gpt-4o-mini-tts`,
/// Kokoro-FastAPI, Edge-TTS OpenAI proxy, CosyVoice, ChatTTS) returning WAV audio
/// playable natively on both Windows (`PlaySoundW`) and Android (`MediaPlayer USAGE_ALARM`).
class SpeechService {
  final http.Client _client;

  SpeechService({http.Client? client}) : _client = client ?? http.Client();

  /// Synthesizes [text] into a temporary local WAV file when Neural TTS API is enabled.
  /// Returns `null` on failure or when system offline TTS is selected so caller falls back cleanly.
  Future<String?> synthesizeNeuralWav({
    required String text,
    required AppSettings settings,
    Directory? outputDirOverride,
  }) async {
    if (!settings.isNeuralTtsConfigured || text.trim().isEmpty) return null;

    final base = settings.effectiveTtsBaseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/audio/speech');
    final headers = <String, String>{'Content-Type': 'application/json'};
    final key = settings.effectiveTtsApiKey;
    if (key.isNotEmpty) {
      headers['Authorization'] = 'Bearer $key';
    }

    try {
      final resp = await _client
          .post(
            uri,
            headers: headers,
            body: jsonEncode({
              'model': settings.effectiveTtsModel,
              'voice': settings.effectiveTtsVoice,
              'input': text,
              'response_format': 'wav',
            }),
          )
          .timeout(const Duration(seconds: 12));

      if (resp.statusCode < 200 ||
          resp.statusCode >= 300 ||
          resp.bodyBytes.length < 100) {
        return null;
      }

      final dir = outputDirOverride ?? await getTemporaryDirectory();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final wavPath = p.join(
        dir.path,
        'htw_tts_${DateTime.now().millisecondsSinceEpoch}.wav',
      );
      await File(wavPath).writeAsBytes(resp.bodyBytes, flush: true);
      return wavPath;
    } catch (_) {
      return null;
    }
  }
}
