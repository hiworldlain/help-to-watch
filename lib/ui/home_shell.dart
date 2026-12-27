import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/reminder_task.dart';
import '../services/app_controller.dart';
import 'screens/radar_screen.dart';
import 'screens/remarks_screen.dart';
import 'screens/reminders_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/sources_screen.dart';
import 'theme.dart';
import 'widgets/call_alarm_overlay.dart';
import 'widgets/task_editor_dialog.dart';

/// The app frame: a navigation rail on wide screens (Windows) and a bottom
/// bar on phones, plus the update banner and the full-screen call overlay.
class HomeShell extends StatefulWidget {
  final AppController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _selectedIndex = 0;

  AppController get c => widget.controller;
  bool get zh => c.settings.isZh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    c.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c.removeListener(_onControllerChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) c.onAppResumed();
  }

  /// Rebuilds, and opens the remark editor when a call asked for it.
  void _onControllerChanged() {
    if (!mounted) return;
    final editId = c.pendingEditTaskId;
    if (editId != null) {
      c.clearPendingEditTaskId();
      final task = c.db.getTaskById(editId);
      if (task != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _edit(task);
        });
      }
    }
    setState(() {});
  }

  Future<void> _edit(ReminderTask? task) async {
    final edited = await TaskEditorDialog.show(context, existing: task, zh: zh);
    if (edited != null) await c.saveTask(edited);
  }

  void _toggleLanguage() =>
      c.updateSettings(c.settings.copyWith(languageCode: zh ? 'en' : 'zh'));

  Widget get _languageButton => TextButton(
    onPressed: _toggleLanguage,
    child: Text(
      zh ? 'EN' : '中文',
      style: const TextStyle(fontWeight: FontWeight.w700),
    ),
  );

  Widget _logo(double size, double radius, double iconSize) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [AppTheme.accentIndigo, AppTheme.accentEmerald],
      ),
      borderRadius: BorderRadius.circular(radius),
    ),
    child: Icon(Icons.radar_rounded, color: Colors.white, size: iconSize),
  );

  /// (icon, label) for each tab; the first shows the active reminder count.
  List<(Widget, String)> _destinations(S s) => [
    (
      Badge(
        isLabelVisible: c.activeTasks.isNotEmpty,
        label: Text('${c.activeTasks.length}'),
        child: const Icon(Icons.alarm_rounded),
      ),
      s.navReminders,
    ),
    (const Icon(Icons.radar_rounded), s.navRadar),
    (const Icon(Icons.sticky_note_2_rounded), s.navRemarks),
    (const Icon(Icons.hub_rounded), s.navSources),
    (const Icon(Icons.tune_rounded), s.navSettings),
  ];

  void _select(int i) => setState(() => _selectedIndex = i);

  @override
  Widget build(BuildContext context) {
    final s = S(zh);
    final width = MediaQuery.sizeOf(context).width;
    final content = Column(
      children: [
        _updateBanner(s),
        Expanded(
          child: switch (_selectedIndex) {
            0 => RemindersScreen(controller: c),
            1 => RadarScreen(controller: c),
            2 => RemarksScreen(controller: c),
            3 => SourcesScreen(controller: c),
            _ => SettingsScreen(controller: c),
          },
        ),
      ],
    );
    final activeCall = c.activeCallTask;
    return Stack(
      children: [
        width >= 820
            ? _wideLayout(s, content, extended: width >= 1120)
            : _narrowLayout(s, content),
        if (activeCall != null)
          Positioned.fill(child: _callOverlay(activeCall)),
      ],
    );
  }

  Widget _wideLayout(S s, Widget content, {required bool extended}) => Scaffold(
    body: Row(
      children: [
        NavigationRail(
          selectedIndex: _selectedIndex,
          onDestinationSelected: _select,
          extended: extended,
          leading: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: _logo(44, 14, 26),
          ),
          trailing: Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _languageButton,
              ),
            ),
          ),
          destinations: [
            for (final (icon, label) in _destinations(s))
              NavigationRailDestination(icon: icon, label: Text(label)),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(child: content),
      ],
    ),
  );

  Widget _narrowLayout(S s, Widget content) => Scaffold(
    appBar: AppBar(
      title: Row(
        children: [
          _logo(28, 8, 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              s.appName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
        ],
      ),
      actions: [_languageButton],
    ),
    body: content,
    bottomNavigationBar: NavigationBar(
      selectedIndex: _selectedIndex,
      onDestinationSelected: _select,
      destinations: [
        for (final (icon, label) in _destinations(s))
          NavigationDestination(icon: icon, label: label),
      ],
    ),
  );

  Widget _callOverlay(ReminderTask call) {
    final isDemo = call.id.startsWith('demo-call-');
    // A sample call only closes; a real one updates its reminder.
    void act(Future<void> Function() real) =>
        isDemo ? c.stopActiveCallOverlay() : real();
    return CallAlarmOverlay(
      task: call,
      zh: zh,
      defaultSnoozeMinutes: c.settings.defaultSnoozeMinutes,
      onAcceptDone: () => act(() => c.markTaskDone(call.id)),
      onSnooze: (mins) =>
          act(() => c.snoozeTask(call.id, Duration(minutes: mins))),
      onDismiss: () => act(() => c.dismissTask(call.id)),
      onSpeakAgain: c.speakActiveCallAgain,
      onOpenRemark: () async {
        await c.stopActiveCallOverlay();
        if (mounted) await _edit(isDemo ? null : call);
      },
    );
  }

  Widget _updateBanner(S s) {
    final upd = c.latestUpdate;
    if (!c.showUpdateBanner || upd == null) return const SizedBox.shrink();
    final prog = c.updateProgress;
    final busy = c.isUpdatingInApp;
    final canInApp = upd.canInstallInApp;
    final headline = busy
        ? '${s.downloadingUpdate}${prog.fraction != null ? ' ${prog.percent}%' : ''}'
        : '${s.updateAvailableTitle}: ${upd.latestReleaseTag}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.primarySeed.withValues(alpha: 0.18),
        border: Border(
          bottom: BorderSide(
            color: AppTheme.accentViolet.withValues(alpha: 0.35),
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
                    color: AppTheme.accentViolet,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      headline,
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
                    onPressed: busy
                        ? null
                        : (canInApp
                              ? c.startInAppUpdate
                              : c.openUpdateDownload),
                    icon: busy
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
                    onPressed: c.dismissUpdateBanner,
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
            ],
          ),
          if (busy) ...[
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
}
