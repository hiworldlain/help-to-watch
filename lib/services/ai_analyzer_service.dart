import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/app_settings.dart';
import '../models/message_source.dart';
import '../models/reminder_task.dart';
import 'local_nlp_parser.dart';

/// Optional LLM analyzer supporting OpenAI, Gemini, DeepSeek, Ollama, and any OpenAI-compatible API.
class AiAnalyzerService {
  final http.Client _client;

  AiAnalyzerService({http.Client? client}) : _client = client ?? http.Client();

  /// Refines message analysis with the user's configured LLM. Returns null on error so caller falls back cleanly.
  Future<MessageAnalysisResult?> analyzeWithAi({
    required MessageSource source,
    required String sender,
    required String subject,
    required String body,
    required AppSettings settings,
    DateTime? referenceTime,
  }) async {
    if (!settings.isAiConfigured) return null;

    final now = referenceTime ?? DateTime.now();
    final systemPrompt =
        '''
You are an executive assistant inside "Help to Watch".
Analyze the incoming message from ${source.label()} and return ONLY valid JSON (no markdown fences) with this schema:
{
  "is_useful": boolean,
  "importance_score": integer 0-100,
  "alert_mode": "call" | "notice" | "silent",
  "category": "meeting" | "deadline" | "finance" | "travel" | "work" | "personal" | "general",
  "task_title": "concise actionable title in ${settings.isZh ? 'Simplified Chinese' : 'English'}",
  "event_time_iso": "YYYY-MM-DDTHH:MM:SS" or null,
  "suggested_remark": "short actionable remark/memo in ${settings.isZh ? 'Simplified Chinese' : 'English'}",
  "reason": "brief reason"
}
Rules:
- Current local timestamp: ${now.toIso8601String()}.
- Ignore OTP codes, ads, and casual chatter (set is_useful=false, score<30, alert_mode="silent").
- Use "call" for urgent meetings, flights, deadlines, bills, or VIP messages (score >= ${settings.callThresholdScore}).
- Use "notice" for normal useful reminders (score >= ${settings.noticeThresholdScore}).
''';

    final userPrompt =
        '''
Platform: ${source.label()}
Sender: $sender
Subject: $subject
Message:
$body
''';

    try {
      final rawText = settings.aiProvider == AiProvider.gemini
          ? await _callGemini(settings, systemPrompt, userPrompt)
          : await _callOpenAiCompatible(settings, systemPrompt, userPrompt);

      if (rawText == null || rawText.trim().isEmpty) return null;
      return _parseAiJson(rawText, now, settings);
    } catch (_) {
      return null;
    }
  }

  /// Tests the configured AI endpoint and returns a human-readable status message.
  Future<(bool ok, String message)> testConnection(AppSettings settings) async {
    if (!settings.isAiConfigured) {
      return (
        false,
        settings.isZh
            ? '请先选择 AI 服务商并填写 API Key'
            : 'Please select an AI provider and enter an API Key first.',
      );
    }
    try {
      final res = await analyzeWithAi(
        source: MessageSource.wechat,
        sender: 'Test',
        subject: '',
        body: 'Team meeting tomorrow at 3:00 PM to review the launch plan.',
        settings: settings,
      );
      if (res != null) {
        return (
          true,
          settings.isZh
              ? 'AI 连接成功！（模型：${settings.effectiveModel}，测试评分：${res.importanceScore}）'
              : 'AI connected! (Model: ${settings.effectiveModel}, sample score: ${res.importanceScore})',
        );
      }
      return (
        false,
        settings.isZh ? 'AI 返回了无法解析的响应，请检查模型名称与 API Key。' : 'AI returned an unparseable response. Please verify model name & API key.',
      );
    } catch (e) {
      return (false, 'Error: $e');
    }
  }

  Future<String?> _callOpenAiCompatible(
    AppSettings settings,
    String systemPrompt,
    String userPrompt,
  ) async {
    final base = settings.effectiveBaseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/chat/completions');
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (settings.aiApiKey.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${settings.aiApiKey.trim()}';
    }

    final response = await _client
        .post(
          uri,
          headers: headers,
          body: jsonEncode({
            'model': settings.effectiveModel,
            'temperature': 0.1,
            'messages': [
              {'role': 'system', 'content': systemPrompt},
              {'role': 'user', 'content': userPrompt},
            ],
          }),
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode < 200 || response.statusCode >= 300) return null;
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final choices = data['choices'] as List?;
    if (choices == null || choices.isEmpty) return null;
    final msg =
        (choices.first as Map<String, dynamic>)['message']
            as Map<String, dynamic>?;
    return msg?['content'] as String?;
  }

  Future<String?> _callGemini(
    AppSettings settings,
    String systemPrompt,
    String userPrompt,
  ) async {
    final base = settings.effectiveBaseUrl.replaceAll(RegExp(r'/+$'), '');
    final model = settings.effectiveModel;
    final uri = Uri.parse(
      '$base/models/$model:generateContent?key=${Uri.encodeQueryComponent(settings.aiApiKey.trim())}',
    );
    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {'text': '$systemPrompt\n\n$userPrompt'},
                ],
              },
            ],
            'generationConfig': {
              'temperature': 0.1,
              'responseMimeType': 'application/json',
            },
          }),
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode < 200 || response.statusCode >= 300) return null;
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final candidates = data['candidates'] as List?;
    if (candidates == null || candidates.isEmpty) return null;
    final content =
        (candidates.first as Map<String, dynamic>)['content']
            as Map<String, dynamic>?;
    final parts = content?['parts'] as List?;
    if (parts == null || parts.isEmpty) return null;
    return (parts.first as Map<String, dynamic>)['text'] as String?;
  }

  MessageAnalysisResult? _parseAiJson(
    String rawText,
    DateTime now,
    AppSettings settings,
  ) {
    // Strip markdown code fences if present
    var cleaned = rawText.trim();
    final fenceMatch = RegExp(r'```(?:json)?\s*([\s\S]*?)```')
        .firstMatch(cleaned);
    if (fenceMatch != null) {
      cleaned = fenceMatch.group(1)!.trim();
    } else {
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start >= 0 && end > start) {
        cleaned = cleaned.substring(start, end + 1);
      }
    }

    final map = jsonDecode(cleaned) as Map<String, dynamic>;
    final isUseful = map['is_useful'] as bool? ?? false;
    final score = ((map['importance_score'] as num?)?.toInt() ?? 0).clamp(
      0,
      100,
    );
    final alertMode = AlertMode.fromId(map['alert_mode'] as String?);
    final category = TaskCategory.fromId(map['category'] as String?);
    final title = (map['task_title'] as String? ?? '').trim();
    final remark = (map['suggested_remark'] as String? ?? '').trim();
    final reason = (map['reason'] as String? ?? 'AI analyzed').trim();

    DateTime? eventTime;
    final iso = map['event_time_iso'] as String?;
    if (iso != null && iso.trim().isNotEmpty && iso.toLowerCase() != 'null') {
      eventTime = DateTime.tryParse(iso.trim());
    }

    DateTime? triggerTime;
    if (eventTime != null) {
      final candidate = eventTime.subtract(
        Duration(minutes: settings.defaultLeadMinutes),
      );
      triggerTime = (candidate.isBefore(now) && eventTime.isAfter(now))
          ? now.add(const Duration(seconds: 30))
          : candidate;
    } else if (isUseful && alertMode == AlertMode.call) {
      triggerTime = now.add(const Duration(seconds: 15));
    }

    return MessageAnalysisResult(
      isUseful: isUseful,
      importanceScore: score,
      alertMode: alertMode,
      category: category,
      suggestedTitle: title.isEmpty ? 'Important Task' : title,
      suggestedRemark: remark,
      eventTime: eventTime,
      triggerTime: triggerTime,
      reason: reason,
      engine: 'ai',
    );
  }
}
