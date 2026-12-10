import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_strings.dart';
import '../../models/reminder_task.dart';
import '../../services/app_controller.dart';
import '../widgets/message_tester_sheet.dart';
import '../widgets/source_badge.dart';
import '../widgets/task_editor_dialog.dart';

/// Primary dashboard showing live stats, upcoming Call Alarms & Notices,
/// inline remarks, and quick controls to create, snooze, or test alarms.
class RemindersScreen extends StatefulWidget {
  final AppController controller;

  const RemindersScreen({super.key, required this.controller});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final zh = c.settings.isZh;
    final s = S(zh);

    final query = _search.trim().toLowerCase();
    bool matches(ReminderTask t) {
      if (query.isEmpty) return true;
      return t.title.toLowerCase().contains(query) ||
          t.remark.toLowerCase().contains(query) ||
          t.sender.toLowerCase().contains(query);
    }

    final active = c.activeTasks.where(matches).toList();
    final completed = c.completedTasks.where(matches).toList();

    final isNarrow = MediaQuery.sizeOf(context).width < 600;

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.fromLTRB(isNarrow ? 14 : 20, 14, isNarrow ? 14 : 20, 96),
        children: [
          // Top hero header & action buttons
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.appName,
                style: (isNarrow
                        ? Theme.of(context).textTheme.titleLarge
                        : Theme.of(context).textTheme.headlineSmall)
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 2),
              Text(
                s.appTagline,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () => MessageTesterSheet.show(context, c),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                    label: Text(s.simulateMessage),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => c.triggerTestCallAlarm(),
                    icon: const Icon(Icons.ring_volume_rounded, size: 17),
                    label: Text(s.testCallNow),
                  ),
                  FilledButton.icon(
                    onPressed: () async {
                      final created =
                          await TaskEditorDialog.show(context, zh: zh);
                      if (created != null) {
                        await c.saveTask(created);
                      }
                    },
                    icon: const Icon(Icons.add_alarm_rounded, size: 17),
                    label: Text(s.newReminder),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Live KPI Stat Strip
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth > 700 ? 4 : 2;
              return GridView.count(
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: cols == 4 ? 2.6 : 1.95,
                children: [
                  _StatCard(
                    icon: Icons.alarm_on_rounded,
                    color: const Color(0xFF818CF8),
                    label: s.statsActive,
                    value: '${c.activeTasks.length}',
                  ),
                  _StatCard(
                    icon: Icons.phone_in_talk_rounded,
                    color: const Color(0xFFF43F5E),
                    label: s.statsCalls,
                    value: '${c.activeCallAlarmCount}',
                  ),
                  _StatCard(
                    icon: Icons.radar_rounded,
                    color: const Color(0xFF38BDF8),
                    label: s.statsCaptured,
                    value: '${c.messages.length}',
                  ),
                  _StatCard(
                    icon: Icons.star_rounded,
                    color: const Color(0xFF10B981),
                    label: s.statsUseful,
                    value: '${c.usefulMessageCount}',
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          // Search bar
          TextField(
            onChanged: (v) => setState(() => _search = v),
            decoration: InputDecoration(
              hintText: s.search,
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
            ),
          ),
          const SizedBox(height: 20),

          // Upcoming & Active section
          Row(
            children: [
              const Icon(Icons.notifications_active_rounded, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${s.upcomingTitle} (${active.length})',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (active.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  children: [
                    Icon(
                      Icons.verified_user_rounded,
                      size: 48,
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.7),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      s.noRemindersTitle,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      s.noRemindersSubtitle,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            )
          else
            ...active.map(
              (task) => _TaskCard(
                task: task,
                zh: zh,
                onRingNow: () => c.triggerCallAlarmForTask(task),
                onDone: () => c.markTaskDone(task.id),
                onSnooze: () => c.snoozeTask(
                  task.id,
                  Duration(minutes: c.settings.defaultSnoozeMinutes),
                ),
                onEdit: () async {
                  final edited = await TaskEditorDialog.show(
                    context,
                    existing: task,
                    zh: zh,
                  );
                  if (edited != null) {
                    await c.saveTask(edited);
                  }
                },
                onDelete: () => c.deleteTask(task.id),
              ),
            ),

          if (completed.isNotEmpty) ...[
            const SizedBox(height: 24),
            Row(
              children: [
                const Icon(Icons.history_rounded, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${s.completedTitle} (${completed.length})',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...completed.take(20).map(
                  (task) => _TaskCard(
                    task: task,
                    zh: zh,
                    isCompleted: true,
                    onRingNow: () => c.triggerCallAlarmForTask(task),
                    onDone: () {},
                    onSnooze: () => c.snoozeTask(
                      task.id,
                      const Duration(minutes: 15),
                    ),
                    onEdit: () async {
                      final edited = await TaskEditorDialog.show(
                        context,
                        existing: task,
                        zh: zh,
                      );
                      if (edited != null) {
                        await c.saveTask(edited);
                      }
                    },
                    onDelete: () => c.deleteTask(task.id),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _StatCard({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  final ReminderTask task;
  final bool zh;
  final bool isCompleted;
  final VoidCallback onRingNow;
  final VoidCallback onDone;
  final VoidCallback onSnooze;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _TaskCard({
    required this.task,
    required this.zh,
    this.isCompleted = false,
    required this.onRingNow,
    required this.onDone,
    required this.onSnooze,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final s = S(zh);
    final fmt = DateFormat('MMM d, HH:mm');
    final timeText = task.triggerTime != null
        ? fmt.format(task.triggerTime!)
        : (task.eventTime != null ? fmt.format(task.eventTime!) : s.noTimeSet);

    final now = DateTime.now();
    final isOverdue = !isCompleted &&
        task.triggerTime != null &&
        task.triggerTime!.isBefore(now);

    return Opacity(
      opacity: isCompleted ? 0.65 : 1.0,
      child: Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Metadata badges row
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SourceBadge(source: task.source, zh: zh, compact: true),
                  AlertModePill(mode: task.alertMode, zh: zh),
                  Chip(
                    label: Text(
                      task.category.label(zh: zh),
                      style: const TextStyle(fontSize: 11),
                    ),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  ScoreBadge(score: task.importanceScore),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: (isOverdue
                              ? const Color(0xFFF43F5E)
                              : const Color(0xFF38BDF8))
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          size: 13,
                          color: isOverdue
                              ? const Color(0xFFF43F5E)
                              : const Color(0xFF38BDF8),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isOverdue ? '${s.overdue} · $timeText' : timeText,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isOverdue
                                ? const Color(0xFFF43F5E)
                                : const Color(0xFF38BDF8),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Title & Sender
              Text(
                task.title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      decoration:
                          isCompleted ? TextDecoration.lineThrough : null,
                    ),
              ),
              if (task.sender.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  '${s.senderLabel}: ${task.sender}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],

              // Remark callout box
              if (task.remark.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.sticky_note_2_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          task.remark,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 10),
              // Quick action buttons
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (!isCompleted)
                    FilledButton.tonalIcon(
                      onPressed: onDone,
                      icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
                      label: Text(s.markDone),
                    ),
                  if (!isCompleted)
                    OutlinedButton.icon(
                      onPressed: onSnooze,
                      icon: const Icon(Icons.snooze_rounded, size: 16),
                      label: Text(s.snooze5),
                    ),
                  OutlinedButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_note_rounded, size: 16),
                    label: Text(s.editRemark),
                  ),
                  OutlinedButton.icon(
                    onPressed: onRingNow,
                    icon: const Icon(Icons.ring_volume_rounded, size: 16),
                    label: Text(s.triggerCall),
                  ),
                  IconButton(
                    tooltip: s.delete,
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
