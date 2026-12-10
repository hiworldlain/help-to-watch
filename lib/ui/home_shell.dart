import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../services/app_controller.dart';
import 'screens/radar_screen.dart';
import 'screens/remarks_screen.dart';
import 'screens/reminders_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/sources_screen.dart';
import 'widgets/call_alarm_overlay.dart';
import 'widgets/task_editor_dialog.dart';

/// Responsive application shell using NavigationRail on Windows x64 / desktop
/// and NavigationBar on Android / mobile, with lifecycle resume hooks,
/// GitHub update banner, and full-screen CallAlarmOverlay support.
class HomeShell extends StatefulWidget {
  final AppController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.controller.onAppResumed();
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final editId = widget.controller.pendingEditTaskId;
    if (editId != null) {
      widget.controller.clearPendingEditTaskId();
      final task = widget.controller.db.getTaskById(editId);
      if (task != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted) return;
          final edited = await TaskEditorDialog.show(
            context,
            existing: task,
            zh: widget.controller.settings.isZh,
          );
          if (edited != null) {
            await widget.controller.saveTask(edited);
          }
        });
      }
    }
    setState(() {});
  }

  Future<void> _triggerQuickUpdateCheck() async {
    final c = widget.controller;
    final zh = c.settings.isZh;
    final s = S(zh);
    final result = await c.checkForUpdates();
    if (!mounted) return;
    if (result.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            zh ? '检查更新失败：${result.error}' : 'Update check failed: ${result.error}',
          ),
        ),
      );
    } else if (result.hasAnyUpdate) {
      final tag = result.latestReleaseTag ?? result.shortMainSha;
      final canInApp = result.canInstallInApp;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${s.updateAvailableTitle}: $tag'),
          action: SnackBarAction(
            label: canInApp ? s.installInAppNow : s.downloadUpdate,
            onPressed: () =>
                canInApp ? c.startInAppUpdate() : c.openUpdateDownload(),
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${s.upToDate} (v${result.currentVersion})'),
        ),
      );
    }
  }

  Widget _buildActiveScreen() {
    final c = widget.controller;
    return switch (_selectedIndex) {
      0 => RemindersScreen(controller: c),
      1 => RadarScreen(controller: c),
      2 => RemarksScreen(controller: c),
      3 => SourcesScreen(controller: c),
      _ => SettingsScreen(controller: c),
    };
  }

  Widget _buildUpdateBanner(S s, bool zh) {
    final c = widget.controller;
    final upd = c.latestUpdate;
    if (!c.showUpdateBanner || upd == null) {
      return const SizedBox.shrink();
    }

    final prog = c.updateProgress;
    final canInApp = upd.canInstallInApp;
    final versionText = c.isUpdatingInApp
        ? '${s.downloadingUpdate}${prog.fraction != null ? ' ${prog.percent}%' : ''}'
        : (upd.hasReleaseUpdate
              ? '${s.updateAvailableTitle}: ${upd.latestReleaseTag}'
              : '${s.updateAvailableTitle} (main @ ${upd.shortMainSha})');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF4F46E5).withValues(alpha: 0.18),
        border: Border(
          bottom: BorderSide(
            color: const Color(0xFF818CF8).withValues(alpha: 0.35),
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.system_update_rounded,
                    size: 18,
                    color: Color(0xFF818CF8),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      versionText,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: c.isUpdatingInApp
                        ? null
                        : () => canInApp
                              ? c.startInAppUpdate()
                              : c.openUpdateDownload(),
                    icon: c.isUpdatingInApp
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            canInApp
                                ? Icons.system_update_alt_rounded
                                : Icons.download_rounded,
                            size: 16,
                          ),
                    label: Text(
                      canInApp ? s.installInAppNow : s.downloadUpdate,
                    ),
                  ),
                  IconButton(
                    tooltip: s.close,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => c.dismissUpdateBanner(),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
            ],
          ),
          if (c.isUpdatingInApp) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: prog.fraction,
                minHeight: 4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final zh = c.settings.isZh;
    final s = S(zh);
    final isWide = MediaQuery.sizeOf(context).width >= 820;

    final activeCall = c.activeCallTask;

    final mainContent = Column(
      children: [
        _buildUpdateBanner(s, zh),
        Expanded(child: _buildActiveScreen()),
      ],
    );

    final body = isWide
        ? Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _selectedIndex,
                  onDestinationSelected: (i) =>
                      setState(() => _selectedIndex = i),
                  extended: MediaQuery.sizeOf(context).width >= 1120,
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF6366F1), Color(0xFF10B981)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.radar_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                  ),
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: s.checkUpdateNow,
                              onPressed: c.isCheckingUpdate
                                  ? null
                                  : _triggerQuickUpdateCheck,
                              icon: Badge(
                                isLabelVisible:
                                    c.latestUpdate?.hasAnyUpdate ?? false,
                                child: c.isCheckingUpdate
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.system_update_rounded),
                              ),
                            ),
                            TextButton(
                              onPressed: () => c.updateSettings(
                                c.settings.copyWith(
                                  languageCode: zh ? 'en' : 'zh',
                                ),
                              ),
                              child: Text(
                                zh ? 'EN' : '中文',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  destinations: [
                    NavigationRailDestination(
                      icon: Badge(
                        isLabelVisible: c.activeTasks.isNotEmpty,
                        label: Text('${c.activeTasks.length}'),
                        child: const Icon(Icons.alarm_rounded),
                      ),
                      label: Text(s.navReminders),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.radar_rounded),
                      label: Text(s.navRadar),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.sticky_note_2_rounded),
                      label: Text(s.navRemarks),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.hub_rounded),
                      label: Text(s.navSources),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.tune_rounded),
                      label: Text(s.navSettings),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: mainContent),
              ],
            ),
          )
        : Scaffold(
            appBar: AppBar(
              title: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF6366F1), Color(0xFF10B981)],
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.radar_rounded,
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.appName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: s.checkUpdateNow,
                  onPressed:
                      c.isCheckingUpdate ? null : _triggerQuickUpdateCheck,
                  icon: Badge(
                    isLabelVisible: c.latestUpdate?.hasAnyUpdate ?? false,
                    child: c.isCheckingUpdate
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.system_update_rounded, size: 20),
                  ),
                ),
                TextButton(
                  onPressed: () => c.updateSettings(
                    c.settings.copyWith(languageCode: zh ? 'en' : 'zh'),
                  ),
                  child: Text(
                    zh ? 'EN' : '中文',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            body: mainContent,
            bottomNavigationBar: NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (i) => setState(() => _selectedIndex = i),
              destinations: [
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: c.activeTasks.isNotEmpty,
                    label: Text('${c.activeTasks.length}'),
                    child: const Icon(Icons.alarm_rounded),
                  ),
                  label: s.navReminders,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.radar_rounded),
                  label: s.navRadar,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.sticky_note_2_rounded),
                  label: s.navRemarks,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.hub_rounded),
                  label: s.navSources,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.tune_rounded),
                  label: s.navSettings,
                ),
              ],
            ),
          );

    return Stack(
      children: [
        body,
        if (activeCall != null)
          Positioned.fill(
            child: CallAlarmOverlay(
              task: activeCall,
              zh: zh,
              defaultSnoozeMinutes: c.settings.defaultSnoozeMinutes,
              onAcceptDone: () {
                if (activeCall.id.startsWith('demo-call-')) {
                  c.stopActiveCallOverlay();
                } else {
                  c.markTaskDone(activeCall.id);
                }
              },
              onOpenRemark: () async {
                final task = activeCall;
                await c.stopActiveCallOverlay();
                if (!context.mounted) return;
                final edited = await TaskEditorDialog.show(
                  context,
                  existing: task.id.startsWith('demo-call-') ? null : task,
                  zh: zh,
                );
                if (edited != null) {
                  await c.saveTask(edited);
                }
              },
              onSnooze: (mins) {
                if (activeCall.id.startsWith('demo-call-')) {
                  c.stopActiveCallOverlay();
                } else {
                  c.snoozeTask(activeCall.id, Duration(minutes: mins));
                }
              },
              onDismiss: () {
                if (activeCall.id.startsWith('demo-call-')) {
                  c.stopActiveCallOverlay();
                } else {
                  c.dismissTask(activeCall.id);
                }
              },
              onSpeakAgain: () => c.speakActiveCallAgain(),
            ),
          ),
      ],
    );
  }
}
