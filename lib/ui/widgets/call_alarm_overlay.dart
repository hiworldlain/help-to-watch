import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_strings.dart';
import '../../models/reminder_task.dart';
import '../theme.dart';
import 'source_badge.dart';

/// The fully opaque "incoming call" screen used on Windows (always on top)
/// and as the in-app fallback. It shows the reminder, its time and remark.
class CallAlarmOverlay extends StatefulWidget {
  final ReminderTask task;
  final bool zh;
  final int defaultSnoozeMinutes;
  final VoidCallback onAcceptDone;
  final VoidCallback onOpenRemark;
  final void Function(int minutes) onSnooze;
  final VoidCallback onDismiss;
  final VoidCallback onSpeakAgain;

  const CallAlarmOverlay({
    super.key,
    required this.task,
    required this.zh,
    required this.defaultSnoozeMinutes,
    required this.onAcceptDone,
    required this.onOpenRemark,
    required this.onSnooze,
    required this.onDismiss,
    required this.onSpeakAgain,
  });

  @override
  State<CallAlarmOverlay> createState() => _CallAlarmOverlayState();
}

class _CallAlarmOverlayState extends State<CallAlarmOverlay>
    with SingleTickerProviderStateMixin {
  /// Solid dark navy base, so nothing behind the call ever shows through.
  static const _base = Color(0xFF070B16);
  static const _gold = Color(0xFFFBBF24);
  static const _sky = Color(0xFF93C5FD);

  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  ReminderTask get task => widget.task;
  S get s => S(widget.zh);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Color.lerp(_base, task.source.brandColor, 0.16)!;
    return Material(
      color: _base,
      child: Container(
        key: const Key('call_alarm_opaque_backdrop'),
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_base, accent, _base],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 18,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _header(),
                    Expanded(child: SingleChildScrollView(child: _details())),
                    _actions(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() => Column(
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.phone_in_talk_rounded,
            color: AppTheme.accentMint,
            size: 18,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              s.incomingCallHeader,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.accentMint,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      SourceBadge(source: task.source, zh: widget.zh),
    ],
  );

  Widget _details() {
    final when = task.eventTime ?? task.triggerTime;
    final time = when == null
        ? DateFormat('HH:mm').format(DateTime.now())
        : DateFormat('MMM d, HH:mm').format(when);
    final original = task.originalMessage.trim();
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(height: 16),
        _pulsingAvatar(),
        const SizedBox(height: 16),
        Text(
          task.sender.isNotEmpty
              ? task.sender
              : task.source.label(zh: widget.zh),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          task.title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.w800,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.schedule_rounded, size: 16, color: _gold),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '${s.eventTime}: $time',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _gold,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (task.remark.trim().isNotEmpty) ...[
          const SizedBox(height: 16),
          _InfoBox(
            icon: Icons.sticky_note_2_rounded,
            iconSize: 16,
            label: s.remarkLabel,
            labelColor: _sky,
            text: task.remark,
            textStyle: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              height: 1.4,
            ),
            fill: const Color(0xFF131D35),
            border: const Color(0xFF334155),
          ),
        ],
        if (original.isNotEmpty && original != task.remark.trim()) ...[
          const SizedBox(height: 10),
          _InfoBox(
            icon: Icons.message_rounded,
            iconSize: 15,
            label: s.originalMsgLabel,
            labelColor: const Color(0xFF94A3B8),
            text: task.originalMessage,
            textStyle: const TextStyle(
              color: Colors.white70,
              fontSize: 14,
              height: 1.4,
            ),
            fill: const Color(0xFF0F172A),
            border: const Color(0xFF1E293B),
          ),
        ],
        const SizedBox(height: 10),
        TextButton.icon(
          onPressed: widget.onSpeakAgain,
          icon: const Icon(Icons.volume_up_rounded, color: Colors.white70),
          label: Text(
            s.speakAgain,
            style: const TextStyle(color: Colors.white70),
          ),
        ),
      ],
    );
  }

  Widget _pulsingAvatar() {
    final brand = task.source.brandColor;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) => Stack(
        alignment: Alignment.center,
        children: [
          Transform.scale(
            scale: 1.0 + _pulse.value * 0.14,
            child: Container(
              width: 104,
              height: 104,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: brand.withValues(
                  alpha: 0.24 * (1.1 - _pulse.value * 0.5),
                ),
              ),
            ),
          ),
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: brand,
              boxShadow: [
                BoxShadow(color: brand.withValues(alpha: 0.5), blurRadius: 22),
              ],
            ),
            child: Icon(task.source.icon, size: 38, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _actions() {
    Widget outlined(
      Color color,
      IconData icon,
      String label,
      VoidCallback on,
    ) => OutlinedButton.icon(
      onPressed: on,
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color),
      ),
      icon: Icon(icon, size: 17),
      label: Text(label),
    );
    final mins = widget.defaultSnoozeMinutes;
    return Column(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            outlined(
              _gold,
              Icons.snooze_rounded,
              '${s.snoozeCall} ${mins}m',
              () => widget.onSnooze(mins),
            ),
            outlined(
              _gold,
              Icons.snooze_rounded,
              s.snooze15,
              () => widget.onSnooze(15),
            ),
            outlined(
              _sky,
              Icons.edit_note_rounded,
              s.answerAndRemark,
              widget.onOpenRemark,
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Expanded(
              child: _RoundCallButton(
                color: const Color(0xFFEF4444),
                icon: Icons.call_end_rounded,
                label: s.dismissCall,
                onTap: widget.onDismiss,
              ),
            ),
            Expanded(
              child: _RoundCallButton(
                color: AppTheme.accentEmerald,
                icon: Icons.call_rounded,
                label: s.acceptDone,
                onTap: widget.onAcceptDone,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A labelled, bordered box for the remark or the original message.
class _InfoBox extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final String label;
  final Color labelColor;
  final String text;
  final TextStyle textStyle;
  final Color fill;
  final Color border;

  const _InfoBox({
    required this.icon,
    required this.iconSize,
    required this.label,
    required this.labelColor,
    required this.text,
    required this.textStyle,
    required this.fill,
    required this.border,
  });

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: labelColor, size: iconSize),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: labelColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(text, style: textStyle),
      ],
    ),
  );
}

class _RoundCallButton extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _RoundCallButton({
    required this.color,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(18),
    child: Padding(
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              boxShadow: [
                BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 18),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 30),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}
