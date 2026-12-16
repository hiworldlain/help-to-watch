import 'package:material_ui/material_ui.dart';

import '../../models/message_source.dart';
import '../../models/reminder_task.dart';
import '../theme.dart';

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
            style: (compact
                    ? Theme.of(context).textTheme.labelSmall
                    : Theme.of(context).textTheme.labelMedium)
                ?.copyWith(color: color),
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
    final colors = AppColors.of(context);
    final (Color color, IconData icon, String text) = switch (mode) {
      AlertMode.call => (
          colors.danger,
          Icons.ring_volume_rounded,
          zh ? '来电提醒' : 'Call Alarm',
        ),
      AlertMode.notice => (
          colors.warning,
          Icons.notifications_active_rounded,
          zh ? '通知提醒' : 'Notice',
        ),
      AlertMode.silent => (
          colors.muted,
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
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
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
    final colors = AppColors.of(context);
    final color = score >= 70
        ? colors.danger
        : (score >= 40 ? colors.warning : colors.muted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$score%',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
