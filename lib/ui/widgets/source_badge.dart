import 'package:material_ui/material_ui.dart';

import '../../models/message_source.dart';
import '../../models/reminder_task.dart';

/// Branded platform pill badge (WeChat, QQ, WhatsApp, Instagram, Facebook, Email, etc.).
class SourceBadge extends StatelessWidget {
  final MessageSource source;
  final bool zh;
  final bool compact;

  const SourceBadge({
    super.key,
    required this.source,
    this.zh = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = source.brandColor;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(source.icon, size: compact ? 13 : 15, color: color),
          const SizedBox(width: 5),
          Text(
            source.label(zh: zh),
            style: TextStyle(
              color: color,
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Visual pill showing AlertMode (Call-Style Alarm / Notice / Remark Only).
class AlertModePill extends StatelessWidget {
  final AlertMode mode;
  final bool zh;

  const AlertModePill({
    super.key,
    required this.mode,
    this.zh = false,
  });

  @override
  Widget build(BuildContext context) {
    final (Color color, IconData icon, String text) = switch (mode) {
      AlertMode.call => (
          const Color(0xFFF43F5E),
          Icons.ring_volume_rounded,
          zh ? '来电提醒' : 'Call Alarm',
        ),
      AlertMode.notice => (
          const Color(0xFFF59E0B),
          Icons.notifications_active_rounded,
          zh ? '通知提醒' : 'Notice',
        ),
      AlertMode.silent => (
          const Color(0xFF64748B),
          Icons.sticky_note_2_rounded,
          zh ? '仅备注' : 'Remark',
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Color-coded importance score indicator badge.
class ScoreBadge extends StatelessWidget {
  final int score;

  const ScoreBadge({super.key, required this.score});

  @override
  Widget build(BuildContext context) {
    final color = score >= 70
        ? const Color(0xFFF43F5E)
        : (score >= 40 ? const Color(0xFFF59E0B) : const Color(0xFF64748B));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$score%',
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
