import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../l10n/app_strings.dart';
import '../../models/message_source.dart';
import '../../models/reminder_task.dart';

/// Modal dialog for creating or editing a ReminderTask and its Remark/Memo.
class TaskEditorDialog extends StatefulWidget {
  final ReminderTask? existing;
  final bool zh;

  const TaskEditorDialog({super.key, this.existing, required this.zh});

  static Future<ReminderTask?> show(
    BuildContext context, {
    ReminderTask? existing,
    required bool zh,
  }) {
    return showDialog<ReminderTask>(
      context: context,
      builder: (_) => TaskEditorDialog(existing: existing, zh: zh),
    );
  }

  @override
  State<TaskEditorDialog> createState() => _TaskEditorDialogState();
}

class _TaskEditorDialogState extends State<TaskEditorDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _remarkCtrl;
  late final TextEditingController _senderCtrl;
  late MessageSource _source;
  late AlertMode _alertMode;
  late TaskCategory _category;
  DateTime? _triggerTime;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _remarkCtrl = TextEditingController(text: e?.remark ?? '');
    _senderCtrl = TextEditingController(text: e?.sender ?? '');
    _source = e?.source ?? MessageSource.manual;
    // Two choices only: Call or Notification. Old "silent" reminders open as Notification.
    final mode = e?.alertMode ?? AlertMode.call;
    _alertMode = mode == AlertMode.silent ? AlertMode.notice : mode;
    _category = e?.category ?? TaskCategory.general;
    _triggerTime =
        e?.triggerTime ??
        e?.eventTime ??
        DateTime.now().add(const Duration(minutes: 15));
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _remarkCtrl.dispose();
    _senderCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime() async {
    final base =
        _triggerTime ?? DateTime.now().add(const Duration(minutes: 15));
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (pickedTime == null || !mounted) return;
    setState(() {
      _triggerTime = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime.hour,
        pickedTime.minute,
      );
    });
  }

  void _save() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) return;
    final now = DateTime.now();
    final e = widget.existing;
    final result = ReminderTask(
      id: e?.id ?? const Uuid().v4(),
      title: title,
      remark: _remarkCtrl.text.trim(),
      source: _source,
      sender: _senderCtrl.text.trim(),
      originalMessage: e?.originalMessage ?? '',
      sourceMessageId: e?.sourceMessageId,
      eventTime: _triggerTime,
      triggerTime: _triggerTime,
      alertMode: _alertMode,
      importanceScore: _alertMode == AlertMode.call ? 90 : 60,
      category: _category,
      status: TaskStatus.pending,
      alarmTriggered: false,
      createdAt: e?.createdAt ?? now,
      updatedAt: now,
    );
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final s = S(widget.zh);
    final formattedTime = _triggerTime != null
        ? DateFormat('yyyy-MM-dd HH:mm').format(_triggerTime!)
        : s.noTimeSet;

    return AlertDialog(
      title: Text(widget.existing == null ? s.newReminder : s.editRemark),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _titleCtrl,
                decoration: InputDecoration(
                  labelText: s.taskTitleLabel,
                  prefixIcon: const Icon(Icons.task_alt_rounded),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _remarkCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: s.remarkLabel,
                  hintText: s.remarkHint,
                  alignLabelWithHint: true,
                  prefixIcon: const Padding(
                    padding: EdgeInsets.only(bottom: 36),
                    child: Icon(Icons.sticky_note_2_rounded),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                s.alertModeLabel,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    selected: _alertMode == AlertMode.call,
                    avatar: const Icon(Icons.ring_volume_rounded, size: 16),
                    label: Text(s.alertCall),
                    onSelected: (_) =>
                        setState(() => _alertMode = AlertMode.call),
                  ),
                  ChoiceChip(
                    selected: _alertMode == AlertMode.notice,
                    avatar: const Icon(Icons.notifications_rounded, size: 16),
                    label: Text(s.alertNotice),
                    onSelected: (_) =>
                        setState(() => _alertMode = AlertMode.notice),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.alarm_rounded, size: 20),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.alarmTime,
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                          Text(
                            formattedTime,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ],
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _pickDateTime,
                    icon: const Icon(Icons.calendar_month_rounded, size: 18),
                    label: Text(s.pickDateTime),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: Text(s.quickIn1Min),
                    onPressed: () => setState(
                      () => _triggerTime = DateTime.now().add(
                        const Duration(minutes: 1),
                      ),
                    ),
                  ),
                  ActionChip(
                    label: Text(s.quickIn15Min),
                    onPressed: () => setState(
                      () => _triggerTime = DateTime.now().add(
                        const Duration(minutes: 15),
                      ),
                    ),
                  ),
                  ActionChip(
                    label: Text(s.quickIn1Hour),
                    onPressed: () => setState(
                      () => _triggerTime = DateTime.now().add(
                        const Duration(hours: 1),
                      ),
                    ),
                  ),
                  ActionChip(
                    label: Text(s.quickTomorrow9),
                    onPressed: () {
                      final tmr = DateTime.now().add(const Duration(days: 1));
                      setState(
                        () => _triggerTime = DateTime(
                          tmr.year,
                          tmr.month,
                          tmr.day,
                          9,
                          0,
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<MessageSource>(
                      initialValue: _source,
                      decoration: InputDecoration(labelText: s.sourceLabel),
                      items: MessageSource.values
                          .map(
                            (src) => DropdownMenuItem(
                              value: src,
                              child: Text(src.label(zh: widget.zh)),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _source = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<TaskCategory>(
                      initialValue: _category,
                      decoration: InputDecoration(labelText: s.categoryLabel),
                      items: TaskCategory.values
                          .map(
                            (cat) => DropdownMenuItem(
                              value: cat,
                              child: Text(cat.label(zh: widget.zh)),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _category = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _senderCtrl,
                decoration: InputDecoration(
                  labelText: s.senderLabel,
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                ),
              ),
              if ((widget.existing?.originalMessage ?? '').isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  s.originalMsgLabel,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    widget.existing!.originalMessage,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        FilledButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text(s.save),
        ),
      ],
    );
  }
}
