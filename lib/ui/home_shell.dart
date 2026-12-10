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
/// and NavigationBar on Android / mobile, with full-screen CallAlarmOverlay support.
class HomeShell extends StatefulWidget {
  final AppController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final zh = c.settings.isZh;
    final s = S(zh);
    final isWide = MediaQuery.sizeOf(context).width >= 820;

    final activeCall = c.activeCallTask;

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
                    child: Column(
                      children: [
                        Container(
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
                      ],
                    ),
                  ),
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: TextButton(
                          onPressed: () => c.updateSettings(
                            c.settings.copyWith(languageCode: zh ? 'en' : 'zh'),
                          ),
                          child: Text(
                            zh ? 'EN' : '中文',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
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
                Expanded(child: _buildActiveScreen()),
              ],
            ),
          )
        : Scaffold(
            appBar: AppBar(
              title: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF6366F1), Color(0xFF10B981)],
                      ),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(
                      Icons.radar_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    s.appName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                ],
              ),
              actions: [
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
            body: _buildActiveScreen(),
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
