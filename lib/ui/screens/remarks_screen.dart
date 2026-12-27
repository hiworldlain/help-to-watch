import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_strings.dart';
import '../../models/reminder_task.dart';
import '../../services/app_controller.dart';
import '../widgets/source_badge.dart';
import '../widgets/task_editor_dialog.dart';

/// Dedicated Remarks & Follow-up Notes workspace for reviewing and editing all remarks.
class RemarksScreen extends StatefulWidget {
  final AppController controller;

  const RemarksScreen({super.key, required this.controller});

  @override
  State<RemarksScreen> createState() => _RemarksScreenState();
}

class _RemarksScreenState extends State<RemarksScreen> {
  String _search = '';
  TaskCategory? _categoryFilter;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final zh = c.settings.isZh;
    final s = S(zh);
    final q = _search.trim().toLowerCase();

    final items = c.tasks.where((t) {
      if (_categoryFilter != null && t.category != _categoryFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        return t.title.toLowerCase().contains(q) ||
            t.remark.toLowerCase().contains(q) ||
            t.sender.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    final isNarrow = MediaQuery.sizeOf(context).width < 600;

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          isNarrow ? 14 : 20,
          14,
          isNarrow ? 14 : 20,
          96,
        ),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.remarksTitle,
                style:
                    (isNarrow
                            ? Theme.of(context).textTheme.titleLarge
                            : Theme.of(context).textTheme.headlineSmall)
                        ?.copyWith(fontWeight: FontWeight.w800),
              ),
              Text(
                s.remarksSubtitle,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () async {
                  final created = await TaskEditorDialog.show(context, zh: zh);
                  if (created != null) {
                    await c.saveTask(created);
                  }
                },
                icon: const Icon(Icons.note_add_rounded, size: 18),
                label: Text(s.quickAddRemark),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            onChanged: (v) => setState(() => _search = v),
            decoration: InputDecoration(
              hintText: s.search,
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilterChip(
                selected: _categoryFilter == null,
                label: Text(s.all),
                onSelected: (_) => setState(() => _categoryFilter = null),
              ),
              ...TaskCategory.values.map(
                (cat) => FilterChip(
                  selected: _categoryFilter == cat,
                  label: Text(cat.label(zh: zh)),
                  onSelected: (_) => setState(
                    () => _categoryFilter = _categoryFilter == cat ? null : cat,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (items.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Center(child: Text(s.noRemarks)),
              ),
            )
          else
            ...items.map((task) {
              final updated = DateFormat('yyyy-MM-dd HH:mm')
                  .format(task.updatedAt);
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  contentPadding: const EdgeInsets.all(14),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          task.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      SourceBadge(source: task.source, zh: zh, compact: true),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 8),
                      Text(
                        task.remark.isNotEmpty
                            ? task.remark
                            : (zh
                                  ? '（点击编辑添加备注）'
                                  : '(Tap edit to add your remark)'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${task.category.label(zh: zh)} · $updated',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              final edited = await TaskEditorDialog.show(
                                context,
                                existing: task,
                                zh: zh,
                              );
                              if (edited != null) {
                                await c.saveTask(edited);
                              }
                            },
                            icon: const Icon(Icons.edit_rounded, size: 16),
                            label: Text(s.edit),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
