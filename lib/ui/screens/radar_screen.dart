import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_strings.dart';
import '../../models/captured_message.dart';
import '../../models/message_source.dart';
import '../../services/app_controller.dart';
import '../theme.dart';
import '../widgets/message_tester_sheet.dart';
import '../widgets/source_badge.dart';
import '../widgets/task_editor_dialog.dart';

/// Live cross-platform Message Radar showing messages captured from WeChat, QQ,
/// WhatsApp, Instagram, Facebook, and Email with importance scores and 1-tap actions.
class RadarScreen extends StatefulWidget {
  final AppController controller;

  const RadarScreen({super.key, required this.controller});

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> {
  MessageSource? _sourceFilter;
  bool _usefulOnly = false;
  String _search = '';

  bool get _hasActiveFilters =>
      _sourceFilter != null || _usefulOnly || _search.trim().isNotEmpty;

  void _resetFilters() {
    setState(() {
      _sourceFilter = null;
      _usefulOnly = false;
      _search = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final zh = c.settings.isZh;
    final s = S(zh);
    final isNarrow = MediaQuery.sizeOf(context).width < 600;

    final query = _search.trim().toLowerCase();
    final filtered = c.messages.where((m) {
      if (_sourceFilter != null && m.source != _sourceFilter) return false;
      if (_usefulOnly && !m.isUseful) return false;
      if (query.isNotEmpty) {
        return m.sender.toLowerCase().contains(query) ||
            m.subject.toLowerCase().contains(query) ||
            m.body.toLowerCase().contains(query);
      }
      return true;
    }).toList();

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.fromLTRB(isNarrow ? 14 : 20, 14, isNarrow ? 14 : 20, 96),
        children: [
          // Responsive title row (Expanded text prevents mobile English overflow!)
          Row(
            children: [
              Icon(Icons.radar_rounded, color: AppColors.of(context).info),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.radarTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: (isNarrow
                          ? Theme.of(context).textTheme.titleLarge
                          : Theme.of(context).textTheme.headlineSmall)
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: s.refresh,
                onPressed: () => c.onAppResumed(),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Action buttons bar
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () async {
                  await MessageTesterSheet.show(context, c);
                  if (mounted && _hasActiveFilters) {
                    _resetFilters();
                  }
                },
                icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                label: Text(s.simulateMessage),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final count = c.clearNoiseMessages();
                  // Reset filters so newly captured messages are always visible immediately
                  if (_hasActiveFilters) {
                    _resetFilters();
                  }
                  await c.onAppResumed();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        zh
                            ? '已清理 $count 条低价值消息（后续新消息将继续正常检测）'
                            : 'Cleared $count low-priority messages (live detection remains active)',
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                label: Text(s.clearNoise),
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
          const SizedBox(height: 12),

          // Platform filter chips
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilterChip(
                selected: _sourceFilter == null && !_usefulOnly,
                label: Text('${s.all} (${c.messages.length})'),
                onSelected: (_) => setState(() {
                  _sourceFilter = null;
                  _usefulOnly = false;
                }),
              ),
              ...MessageSource.monitorableSources.map(
                (src) => FilterChip(
                  selected: _sourceFilter == src,
                  avatar: Icon(src.icon, size: 15, color: src.brandColor),
                  label: Text(src.label(zh: zh)),
                  onSelected: (_) => setState(
                    () => _sourceFilter = _sourceFilter == src ? null : src,
                  ),
                ),
              ),
              FilterChip(
                selected: _usefulOnly,
                avatar: const Icon(Icons.star_rounded, size: 15),
                label: Text('${s.usefulOnly} (${c.usefulMessageCount})'),
                onSelected: (v) => setState(() => _usefulOnly = v),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (filtered.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(
                      _hasActiveFilters && c.messages.isNotEmpty
                          ? Icons.filter_list_off_rounded
                          : Icons.inbox_rounded,
                      size: 42,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _hasActiveFilters && c.messages.isNotEmpty
                          ? s.hiddenByFilters
                          : s.radarEmpty,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (_hasActiveFilters && c.messages.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        onPressed: _resetFilters,
                        icon: const Icon(Icons.clear_all_rounded, size: 18),
                        label: Text(s.resetFilters),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else
            ...filtered.map(
              (msg) => _CapturedMessageCard(
                msg: msg,
                zh: zh,
                aiConfigured: c.settings.isAiConfigured,
                onConvertToTask: () async {
                  final task = await c.createOrUpdateTaskFromMessage(msg);
                  if (!context.mounted) return;
                  final edited = await TaskEditorDialog.show(
                    context,
                    existing: task,
                    zh: zh,
                  );
                  if (edited != null) {
                    await c.saveTask(edited);
                  }
                },
                onReanalyzeAi: () async {
                  await c.createOrUpdateTaskFromMessage(msg, forceAi: true);
                },
                onDelete: () => c.deleteMessage(msg.id),
              ),
            ),
        ],
      ),
    );
  }
}

class _CapturedMessageCard extends StatelessWidget {
  final CapturedMessage msg;
  final bool zh;
  final bool aiConfigured;
  final VoidCallback onConvertToTask;
  final VoidCallback onReanalyzeAi;
  final VoidCallback onDelete;

  const _CapturedMessageCard({
    required this.msg,
    required this.zh,
    required this.aiConfigured,
    required this.onConvertToTask,
    required this.onReanalyzeAi,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final s = S(zh);
    final timeStr = DateFormat('MM-dd HH:mm').format(msg.receivedAt);

    return Card(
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
                SourceBadge(source: msg.source, zh: zh, compact: true),
                ScoreBadge(score: msg.importanceScore),
                if (msg.isUseful)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.of(context)
                          .success
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      zh ? '已提取提醒' : 'Task Linked',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppColors.of(context).success,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                Text(
                  '$timeStr · ${msg.originDevice}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              msg.subject.isNotEmpty
                  ? '${msg.sender} — ${msg.subject}'
                  : msg.sender,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              msg.body,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (msg.analysisSummary.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '${msg.analysisEngine.toUpperCase()} · ${msg.analysisSummary}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonalIcon(
                  onPressed: onConvertToTask,
                  icon: const Icon(Icons.edit_note_rounded, size: 16),
                  label: Text(s.makeRemark),
                ),
                if (aiConfigured)
                  OutlinedButton.icon(
                    onPressed: onReanalyzeAi,
                    icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                    label: Text(s.reanalyzeAi),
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
    );
  }
}
