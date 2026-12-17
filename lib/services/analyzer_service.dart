import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/app_settings.dart';
import '../models/message_source.dart';
import '../models/reminder_task.dart';
import 'ai_analyzer_service.dart';
import 'local_nlp_parser.dart';

/// Hybrid analyzer that always runs the fast offline EN/中文 engine first
/// and optionally upgrades analysis with the configured AI LLM API.
class AnalyzerService {
  final LocalNlpParser localParser;
  final AiAnalyzerService aiService;

  AnalyzerService({LocalNlpParser? localParser, AiAnalyzerService? aiService})
    : localParser = localParser ?? LocalNlpParser(),
      aiService = aiService ?? AiAnalyzerService();

  /// How close two identical messages must be to count as the same one.
  static const Duration dedupeWindow = Duration(minutes: 5);

  /// A hash of a message's content. Two messages with the same hash received
  /// within [dedupeWindow] of each other are treated as one (see
  /// `DatabaseService.hasRecentMessageHash`). [receivedAt] is not part of the
  /// hash, so a re-post just across a 5-minute boundary is still caught.
  static String buildDedupeHash({
    required MessageSource source,
    required String sender,
    required String subject,
    required String body,
    DateTime? receivedAt,
  }) {
    final raw =
        '${source.id}|${sender.trim().toLowerCase()}|${subject.trim()}|${body.trim()}';
    return sha256.convert(utf8.encode(raw)).toString().substring(0, 24);
  }

  Future<MessageAnalysisResult> analyzeMessage({
    required MessageSource source,
    required String sender,
    required String subject,
    required String body,
    required AppSettings settings,
    DateTime? referenceTime,
    bool forceAi = false,
  }) async {
    final local = localParser.analyze(
      source: source,
      sender: sender,
      subject: subject,
      body: body,
      settings: settings,
      referenceTime: referenceTime,
    );

    // Skip AI call for obvious OTP/spam noise unless user explicitly forced AI re-analysis
    final shouldCallAi =
        settings.isAiConfigured && (forceAi || local.importanceScore >= 15);

    if (!shouldCallAi) {
      return local;
    }

    final ai = await aiService.analyzeWithAi(
      source: source,
      sender: sender,
      subject: subject,
      body: body,
      settings: settings,
      referenceTime: referenceTime,
    );

    if (ai == null) {
      return local;
    }

    // Merge best time & VIP guarantees: VIP contacts never drop below Call threshold
    final isVip = settings.vipContacts.any(
      (vip) =>
          vip.trim().isNotEmpty &&
          sender.toLowerCase().contains(vip.trim().toLowerCase()),
    );
    final mergedScore = isVip
        ? (ai.importanceScore < settings.callThresholdScore
              ? settings.callThresholdScore
              : ai.importanceScore)
        : ai.importanceScore;
    final mergedEventTime = ai.eventTime ?? local.eventTime;
    final mergedTriggerTime = ai.triggerTime ?? local.triggerTime;
    final mergedAlertMode = isVip
        ? AlertMode.call
        : (mergedScore >= settings.callThresholdScore
              ? AlertMode.call
              : (mergedScore >= settings.noticeThresholdScore
                    ? AlertMode.notice
                    : ai.alertMode));

    return MessageAnalysisResult(
      isUseful:
          ai.isUseful || isVip || mergedScore >= settings.noticeThresholdScore,
      importanceScore: mergedScore,
      alertMode: mergedAlertMode,
      category: ai.category,
      suggestedTitle: ai.suggestedTitle.isNotEmpty
          ? ai.suggestedTitle
          : local.suggestedTitle,
      suggestedRemark: ai.suggestedRemark.isNotEmpty
          ? ai.suggestedRemark
          : local.suggestedRemark,
      eventTime: mergedEventTime,
      triggerTime: mergedTriggerTime,
      reason: ai.reason,
      engine: 'hybrid',
    );
  }
}
