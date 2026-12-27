import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_strings.dart';
import '../../models/reminder_task.dart';
import '../../services/app_controller.dart';
import '../theme.dart';
import '../widgets/source_badge.dart';
import '../widgets/task_editor_dialog.dart';

/// The home dashboard: live stats, upcoming calls and notices with their
/// remarks, and quick actions to create, snooze or ring a reminder.
class RemindersScreen extends StatefulWidget {
  final AppController controller;

  const RemindersScreen({super.key, required this.controller});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  String _search = '';

  AppController get c => widget.controller;
  bool get zh => c.settings.isZh;

  bool _matches(ReminderTask t) {
    final q = _search.trim().toLowerCase();
    return q.isEmpty ||
        [t.title, t.remark, t.sender].any((f) => f.toLowerCase().contains(q));
  }

  /// Opens the editor for [task] (or a blank one) and saves the result.
  Future<void> _edit([ReminderTask? task]) async {
    final edited = await TaskEditorDialog.show(context, existing: task, zh: zh);
    if (edited != null) await c.saveTask(edited);
  }

  @override
  Widget build(BuildContext context) {
    final s = S(zh);
    final text = Theme.of(context).textTheme;
    final active = c.activeTasks.where(_matches).toList();
    final completed = c.completedTasks.where(_matches).toList();
    final isNarrow = MediaQuery.sizeOf(context).width < 600;
    final pad = isNarrow ? 14.0 : 20.0;

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.fromLTRB(pad, 14, pad, 96),
        children: [
          Text(
            s.appName,
            style: (isNarrow ? text.titleLarge : text.headlineSmall)?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(s.appTagline, style: text.bodySmall),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _edit,
              icon: const Icon(Icons.add_alarm_rounded, size: 17),
              label: Text(s.newReminder),
            ),
          ),
          const SizedBox(height: 16),
          _stats(s),
          const SizedBox(height: 16),
          TextField(
            onChanged: (v) => setState(() => _search = v),
            decoration: InputDecoration(
              hintText: s.search,
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
            ),
          ),
          const SizedBox(height: 20),
          _heading(
            Icons.notifications_active_rounded,
            '${s.upcomingTitle} (${active.length})',
          ),
          if (active.isEmpty) _emptyState(s),
          for (final task in active) _card(task),
          if (completed.isNotEmpty) ...[
            const SizedBox(height: 24),
            _heading(
              Icons.history_rounded,
              '${s.completedTitle} (${completed.length})',
            ),
            for (final task in completed.take(20)) _card(task, completed: true),
          ],
        ],
      ),
    );
  }

  Widget _card(ReminderTask task, {bool completed = false}) => _TaskCard(
    task: task,
    zh: zh,
    isCompleted: completed,
    onRingNow: () => c.triggerCallAlarmForTask(task),
    onDone: () => c.markTaskDone(task.id),
    onSnooze: () => c.snoozeTask(
      task.id,
      Duration(minutes: c.settings.defaultSnoozeMinutes),
    ),
    onEdit: () => _edit(task),
    onDelete: () => c.deleteTask(task.id),
  );

  Widget _heading(IconData icon, String title) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  Widget _stats(S s) => LayoutBuilder(
    builder: (context, box) {
      final cols = box.maxWidth > 700 ? 4 : 2;
      return GridView.count(
        crossAxisCount: cols,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: cols == 4 ? 2.6 : 1.95,
        children: [
          _StatCard(
            Icons.alarm_on_rounded,
            AppTheme.accentViolet,
            s.statsActive,
            c.activeTasks.length,
          ),
          _StatCard(
            Icons.phone_in_talk_rounded,
            AppTheme.accentRose,
            s.statsCalls,
            c.activeCallAlarmCount,
          ),
          _StatCard(
            Icons.radar_rounded,
            AppTheme.accentSky,
            s.statsCaptured,
            c.messages.length,
          ),
          _StatCard(
            Icons.star_rounded,
            AppTheme.accentEmerald,
            s.statsUseful,
            c.usefulMessageCount,
          ),
        ],
      );
    },
  );

  Widget _emptyState(S s) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          children: [
            Icon(
              Icons.verified_user_rounded,
              size: 48,
              color: theme.colorScheme.primary.withValues(alpha: 0.7),
            ),
            const SizedBox(height: 12),
            Text(
              s.noRemindersTitle,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              s.noRemindersSubtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final int value;

  const _StatCard(this.icon, this.color, this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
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
                    '$value',
                    style: text.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall,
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
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Opacity(
      opacity: isCompleted ? 0.65 : 1.0,
      child: Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                  _timePill(s),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                task.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  decoration: isCompleted ? TextDecoration.lineThrough : null,
                ),
              ),
              if (task.sender.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  '${s.senderLabel}: ${task.sender}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if (task.remark.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: primary.withValues(alpha: 0.2)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.sticky_note_2_rounded,
                        size: 16,
                        color: primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          task.remark,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              _actions(s),
            ],
          ),
        ),
      ),
    );
  }

  Widget _timePill(S s) {
    final fmt = DateFormat('MMM d, HH:mm');
    final when = task.triggerTime ?? task.eventTime;
    final time = when == null ? s.noTimeSet : fmt.format(when);
    final overdue =
        !isCompleted &&
        task.triggerTime != null &&
        task.triggerTime!.isBefore(DateTime.now());
    final color = overdue ? AppTheme.accentRose : AppTheme.accentSky;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule_rounded, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            overdue ? '${s.overdue} · $time' : time,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _actions(S s) {
    Widget outlined(IconData icon, String label, VoidCallback onPressed) =>
        OutlinedButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 16),
          label: Text(label),
        );
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        if (!isCompleted) ...[
          FilledButton.tonalIcon(
            onPressed: onDone,
            icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
            label: Text(s.markDone),
          ),
          outlined(Icons.snooze_rounded, s.snooze5, onSnooze),
        ],
        outlined(Icons.edit_note_rounded, s.editRemark, onEdit),
        outlined(Icons.ring_volume_rounded, s.triggerCall, onRingNow),
        IconButton(
          tooltip: s.delete,
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline_rounded, size: 18),
        ),
      ],
    );
  }
}
