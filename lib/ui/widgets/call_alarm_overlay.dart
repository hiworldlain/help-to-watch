import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_strings.dart';
import '../../models/reminder_task.dart';
import 'source_badge.dart';

/// 100% solid opaque full-screen "Incoming Call" ringing overlay shown on Windows x64
/// (always-on-top) and in-app fallback, displaying the exact extracted message, time, and remark.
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
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S(widget.zh);
    final task = widget.task;
    final brand = task.source.brandColor;
    // Blend with solid opaque dark navy so NO background UI ever bleeds through like a translucent film
    const solidBase = Color(0xFF070B16);
    final solidAccent = Color.lerp(solidBase, brand, 0.16)!;
    final timeStr = task.eventTime != null
        ? DateFormat('MMM d, HH:mm').format(task.eventTime!)
        : (task.triggerTime != null
              ? DateFormat('MMM d, HH:mm').format(task.triggerTime!)
              : DateFormat('HH:mm').format(DateTime.now()));

    final showOriginalMessage =
        task.originalMessage.trim().isNotEmpty &&
        task.originalMessage.trim() != task.remark.trim();

    return Material(
      color: solidBase,
      child: Container(
        key: const Key('call_alarm_opaque_backdrop'),
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [solidBase, solidAccent, solidBase],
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
                    // Header strip
                    Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.phone_in_talk_rounded,
                              color: Color(0xFF34D399),
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                s.incomingCallHeader,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFF34D399),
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
                    ),

                    // Pulsing Caller Avatar + Extracted Task, Remark & Original Message
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(height: 16),
                            AnimatedBuilder(
                              animation: _pulse,
                              builder: (context, child) {
                                final scale = 1.0 + _pulse.value * 0.14;
                                return Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Transform.scale(
                                      scale: scale,
                                      child: Container(
                                        width: 104,
                                        height: 104,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: brand.withValues(
                                            alpha:
                                                0.24 *
                                                (1.1 - _pulse.value * 0.5),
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
                                          BoxShadow(
                                            color: brand.withValues(alpha: 0.5),
                                            blurRadius: 22,
                                          ),
                                        ],
                                      ),
                                      child: Icon(
                                        task.source.icon,
                                        size: 38,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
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
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1E293B),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.schedule_rounded,
                                    size: 16,
                                    color: Color(0xFFFBBF24),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      '${s.eventTime}: $timeStr',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFFFBBF24),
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
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF131D35),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: const Color(0xFF334155),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.sticky_note_2_rounded,
                                          color: Color(0xFF93C5FD),
                                          size: 16,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            s.remarkLabel,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Color(0xFF93C5FD),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      task.remark,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (showOriginalMessage) ...[
                              const SizedBox(height: 10),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F172A),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: const Color(0xFF1E293B),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.message_rounded,
                                          color: Color(0xFF94A3B8),
                                          size: 15,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            s.originalMsgLabel,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Color(0xFF94A3B8),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      task.originalMessage,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 14,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            TextButton.icon(
                              onPressed: widget.onSpeakAgain,
                              icon: const Icon(
                                Icons.volume_up_rounded,
                                color: Colors.white70,
                              ),
                              label: Text(
                                s.speakAgain,
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Call Action Buttons
                    Column(
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () =>
                                  widget.onSnooze(widget.defaultSnoozeMinutes),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFBBF24),
                                side: const BorderSide(
                                  color: Color(0xFFFBBF24),
                                ),
                              ),
                              icon: const Icon(Icons.snooze_rounded, size: 17),
                              label: Text(
                                '${s.snoozeCall} ${widget.defaultSnoozeMinutes}m',
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => widget.onSnooze(15),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFBBF24),
                                side: const BorderSide(
                                  color: Color(0xFFFBBF24),
                                ),
                              ),
                              icon: const Icon(Icons.snooze_rounded, size: 17),
                              label: Text(s.snooze15),
                            ),
                            OutlinedButton.icon(
                              onPressed: widget.onOpenRemark,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF93C5FD),
                                side: const BorderSide(
                                  color: Color(0xFF93C5FD),
                                ),
                              ),
                              icon: const Icon(
                                Icons.edit_note_rounded,
                                size: 17,
                              ),
                              label: Text(s.answerAndRemark),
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
                                color: const Color(0xFF10B981),
                                icon: Icons.call_rounded,
                                label: s.acceptDone,
                                onTap: widget.onAcceptDone,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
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
                  BoxShadow(
                    color: color.withValues(alpha: 0.45),
                    blurRadius: 18,
                  ),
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
}
