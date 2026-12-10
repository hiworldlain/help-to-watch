import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_strings.dart';
import '../../models/reminder_task.dart';
import 'source_badge.dart';

/// Full-screen animated "Incoming Call" ringing overlay shown on Windows x64
/// (always-on-top) and in-app on Android when a Call-Style Alarm triggers.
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
    final timeStr = task.eventTime != null
        ? DateFormat('MMM d, HH:mm').format(task.eventTime!)
        : DateFormat('HH:mm').format(DateTime.now());

    return Material(
      color: Colors.transparent,
      child: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFF090E1E),
              brand.withValues(alpha: 0.25),
              const Color(0xFF060914),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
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
                        const SizedBox(height: 12),
                        SourceBadge(source: task.source, zh: widget.zh),
                      ],
                    ),

                    // Pulsing Caller Avatar + Task & Remark Card
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(height: 20),
                            AnimatedBuilder(
                              animation: _pulse,
                              builder: (context, child) {
                                final scale = 1.0 + _pulse.value * 0.16;
                                return Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Transform.scale(
                                      scale: scale,
                                      child: Container(
                                        width: 112,
                                        height: 112,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: brand.withValues(
                                            alpha: 0.24 * (1.1 - _pulse.value * 0.5),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      width: 86,
                                      height: 86,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: brand,
                                        boxShadow: [
                                          BoxShadow(
                                            color: brand.withValues(alpha: 0.55),
                                            blurRadius: 24,
                                          ),
                                        ],
                                      ),
                                      child: Icon(
                                        task.source.icon,
                                        size: 40,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 20),
                            Text(
                              task.sender.isNotEmpty
                                  ? task.sender
                                  : task.source.label(zh: widget.zh),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              task.title,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 24,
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
                                color: Colors.white.withValues(alpha: 0.1),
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
                                  Text(
                                    '${s.eventTime}: $timeStr',
                                    style: const TextStyle(
                                      color: Color(0xFFFBBF24),
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (task.remark.trim().isNotEmpty) ...[
                              const SizedBox(height: 18),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.16),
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
                                        Text(
                                          s.remarkLabel,
                                          style: const TextStyle(
                                            color: Color(0xFF93C5FD),
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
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
                            const SizedBox(height: 12),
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
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () =>
                                  widget.onSnooze(widget.defaultSnoozeMinutes),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFBBF24),
                                side: const BorderSide(color: Color(0xFFFBBF24)),
                              ),
                              icon: const Icon(Icons.snooze_rounded, size: 18),
                              label: Text(
                                '${s.snoozeCall} ${widget.defaultSnoozeMinutes}m',
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => widget.onSnooze(15),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFBBF24),
                                side: const BorderSide(color: Color(0xFFFBBF24)),
                              ),
                              icon: const Icon(Icons.snooze_rounded, size: 18),
                              label: Text(s.snooze15),
                            ),
                            OutlinedButton.icon(
                              onPressed: widget.onOpenRemark,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF93C5FD),
                                side: const BorderSide(color: Color(0xFF93C5FD)),
                              ),
                              icon: const Icon(Icons.edit_note_rounded, size: 18),
                              label: Text(s.answerAndRemark),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _RoundCallButton(
                              color: const Color(0xFFEF4444),
                              icon: Icons.call_end_rounded,
                              label: s.dismissCall,
                              onTap: widget.onDismiss,
                            ),
                            _RoundCallButton(
                              color: const Color(0xFF10B981),
                              icon: Icons.call_rounded,
                              label: s.acceptDone,
                              onTap: widget.onAcceptDone,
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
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
              child: Icon(icon, color: Colors.white, size: 32),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
