import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../l10n/app_strings.dart';
import '../../models/app_settings.dart';
import '../../models/email_account.dart';
import '../../models/message_source.dart';
import '../../services/app_controller.dart';
import '../theme.dart';
import '../widgets/source_badge.dart';

/// Where messages come from, tailored to the platform:
/// - Android: notification access, exact alarms, battery exemption, LAN push.
/// - Windows x64: notification center, WeChat/QQ window watch, Ctrl+Alt+H
///   hotkey, tray and auto-start, LAN receiver.
/// - Both: IMAP email accounts (Gmail, Outlook, QQ Mail, 163 Mail, custom).
class SourcesScreen extends StatefulWidget {
  final AppController controller;

  const SourcesScreen({super.key, required this.controller});

  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> {
  static const _defaultLanPort = 58721;

  AppController get c => widget.controller;
  AppSettings get st => c.settings;
  bool get zh => st.isZh;
  S get s => S(zh);

  late final _lanHost = TextEditingController(text: st.lanSyncTargetHost);
  late final _lanPort = TextEditingController(text: '${st.lanSyncPort}');
  late final _lanToken = TextEditingController(text: st.lanSyncToken);
  String _lanTestResult = '';

  @override
  void dispose() {
    _lanHost.dispose();
    _lanPort.dispose();
    _lanToken.dispose();
    super.dispose();
  }

  int get _port => int.tryParse(_lanPort.text.trim()) ?? _defaultLanPort;

  void _set(AppSettings next) => c.updateSettings(next);

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Widget _switch(
    String title,
    bool value,
    ValueChanged<bool> onChanged, {
    String? subtitle,
  }) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    value: value,
    onChanged: onChanged,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  s.sourcesTitle,
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: s.refresh,
                onPressed: c.refreshPlatformStatus,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (final section in [
            Platform.isAndroid ? _androidEngine() : _windowsEngine(),
            _monitoredApps(),
            _emailAccounts(),
          ]) ...[section, const SizedBox(height: 14)],
          _lanSync(),
        ],
      ),
    );
  }

  // ───────────────────────── Capture engines ─────────────────────────

  Widget _androidEngine() {
    final status = c.platformStatus;
    final bridge = c.nativeBridge;
    Widget perm(String title, bool granted, VoidCallback onGrant) =>
        _PermissionRow(
          title: title,
          granted: granted,
          grantedLabel: s.granted,
          grantLabel: s.grantPermission,
          onGrant: onGrant,
        );
    return SectionCard(
      title: s.androidEngineTitle,
      icon: Icons.android_rounded,
      iconColor: const Color(0xFF3DDC84),
      description: s.androidEngineDesc,
      children: [
        perm(
          s.permNotificationListener,
          status.notificationListenerEnabled,
          bridge.openNotificationListenerSettings,
        ),
        perm(
          s.permPostNotifications,
          status.postNotificationsGranted,
          bridge.requestPostNotificationsPermission,
        ),
        perm(
          s.permExactAlarm,
          status.exactAlarmGranted && status.fullScreenIntentGranted,
          bridge.openExactAlarmSettings,
        ),
        perm(
          s.permBattery,
          status.batteryOptimizationIgnored,
          bridge.requestIgnoreBatteryOptimizations,
        ),
      ],
    );
  }

  Widget _windowsEngine() => SectionCard(
    title: s.windowsEngineTitle,
    icon: Icons.desktop_windows_rounded,
    iconColor: AppTheme.accentSky,
    description: s.windowsEngineDesc,
    gap: 10,
    children: [
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppTheme.accentSky.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.keyboard_command_key_rounded,
              size: 18,
              color: AppTheme.accentSky,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                s.hotkeyHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      _switch(
        s.watchWinToast,
        st.watchWindowsNotifications,
        (v) => _set(st.copyWith(watchWindowsNotifications: v)),
      ),
      _switch(
        s.watchDesktopChat,
        st.watchDesktopChatWindows,
        (v) => _set(st.copyWith(watchDesktopChatWindows: v)),
      ),
      _switch(
        s.watchClipboard,
        st.watchClipboardSmart,
        (v) => _set(st.copyWith(watchClipboardSmart: v)),
      ),
      _switch(
        s.minimizeToTray,
        st.minimizeToTrayOnClose,
        (v) => _set(st.copyWith(minimizeToTrayOnClose: v)),
      ),
      _switch(
        s.startWithWindows,
        st.startWithWindows,
        (v) => _set(st.copyWith(startWithWindows: v)),
      ),
    ],
  );

  Widget _monitoredApps() => SectionCard(
    title: s.monitoredAppsTitle,
    children: [
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final src in MessageSource.monitorableSources)
            FilterChip(
              selected: st.enabledSources.contains(src),
              avatar: Icon(src.icon, size: 16, color: src.brandColor),
              label: Text(src.label(zh: zh)),
              onSelected: (on) => _set(
                st.copyWith(
                  enabledSources: on
                      ? {...st.enabledSources, src}
                      : ({...st.enabledSources}..remove(src)),
                ),
              ),
            ),
        ],
      ),
    ],
  );

  // ───────────────────────── Email ─────────────────────────

  Widget _emailAccounts() {
    final small = Theme.of(context).textTheme.bodySmall;
    return SectionCard(
      title: s.emailImapTitle,
      leading: SourceBadge(source: MessageSource.email, zh: zh, compact: true),
      gap: 8,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (c.emailAccounts.isNotEmpty)
              OutlinedButton.icon(
                onPressed: c.isSyncingEmails ? null : c.pollAllEmailsNow,
                icon: c.isSyncingEmails
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync_rounded, size: 16),
                label: Text(s.checkEmailsNow),
              ),
            FilledButton.tonalIcon(
              onPressed: _showAddEmailDialog,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(s.addEmailAccount),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(s.emailImapDesc, style: small),
        const SizedBox(height: 12),
        if (c.emailAccounts.isEmpty) Text(s.noEmailAccounts, style: small),
        for (final acc in c.emailAccounts)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.mark_email_unread_rounded),
            title: Text('${acc.email} (${acc.displayName})'),
            subtitle: Text(
              '${acc.imapHost}:${acc.imapPort} · ${acc.lastStatus.isEmpty ? s.ready : acc.lastStatus}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Switch(
                  value: acc.enabled,
                  onChanged: (v) =>
                      c.saveEmailAccount(acc.copyWith(enabled: v)),
                ),
                IconButton(
                  onPressed: () => c.deleteEmailAccount(acc.id),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _showAddEmailDialog() => showDialog<void>(
    context: context,
    builder: (_) => _AddEmailDialog(controller: c),
  );

  // ───────────────────────── LAN sync ─────────────────────────

  Widget _lanSync() {
    final serverStatus = c.lanSync.isServerRunning
        ? '${s.active} (:${c.lanSync.activePort})'
        : (st.lanSyncServerEnabled ? c.lanServerError : null) ?? s.disabled;
    return SectionCard(
      title: s.lanSyncTitle,
      icon: Icons.wifi_tethering_rounded,
      iconColor: AppTheme.accentEmerald,
      description: s.lanSyncDesc,
      gap: 10,
      children: [
        if (c.localLanIps.isNotEmpty) _lanAddressBanner(),
        const SizedBox(height: 8),
        _switch(
          s.lanServerToggle,
          st.lanSyncServerEnabled,
          subtitle: serverStatus,
          (v) => _set(
            st.copyWith(
              lanSyncServerEnabled: v,
              lanSyncPort: _port,
              lanSyncToken: _lanToken.text.trim(),
            ),
          ),
        ),
        _switch(
          s.lanPushToggle,
          st.lanSyncPushEnabled,
          (v) => _set(
            st.copyWith(
              lanSyncPushEnabled: v,
              lanSyncTargetHost: _lanHost.text.trim(),
              lanSyncTargetPort: _port,
              lanSyncToken: _lanToken.text.trim(),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _lanFields(),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.tonal(onPressed: _saveLan, child: Text(s.save)),
            OutlinedButton.icon(
              onPressed: () => setState(
                () => _lanToken.text = const Uuid()
                    .v4()
                    .replaceAll('-', '')
                    .substring(0, 12)
                    .toUpperCase(),
              ),
              icon: const Icon(Icons.key_rounded, size: 16),
              label: Text(s.regeneratePin),
            ),
            OutlinedButton.icon(
              onPressed: _testLan,
              icon: const Icon(Icons.network_check_rounded, size: 16),
              label: Text(s.testLanConnection),
            ),
            if (_lanTestResult.isNotEmpty)
              Text(
                _lanTestResult,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ],
    );
  }

  Widget _lanAddressBanner() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: AppTheme.accentEmerald.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            '${s.lanServerAddress}: ${c.localLanIps.join(", ")}  ·  ${s.lanPort}: ${st.lanSyncPort}  ·  ${s.lanToken}: ${st.lanSyncToken}',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
        ),
        IconButton(
          tooltip: s.copy,
          onPressed: () {
            Clipboard.setData(ClipboardData(text: c.localLanIps.first));
            _snack(s.copied);
          },
          icon: const Icon(Icons.copy_rounded, size: 16),
        ),
      ],
    ),
  );

  /// Host, port and PIN: one row when wide, host above port + PIN when narrow.
  Widget _lanFields() => LayoutBuilder(
    builder: (context, box) {
      final host = TextField(
        controller: _lanHost,
        decoration: InputDecoration(labelText: s.lanTargetHost),
      );
      final portAndPin = [
        Expanded(
          child: TextField(
            controller: _lanPort,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: s.lanPort),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: TextField(
            controller: _lanToken,
            decoration: InputDecoration(labelText: s.lanToken),
          ),
        ),
      ];
      if (box.maxWidth < 520) {
        return Column(
          children: [
            host,
            const SizedBox(height: 8),
            Row(children: portAndPin),
          ],
        );
      }
      return Row(
        children: [
          Expanded(flex: 3, child: host),
          const SizedBox(width: 8),
          ...portAndPin,
        ],
      );
    },
  );

  Future<void> _saveLan() async {
    await c.updateSettings(
      st.copyWith(
        lanSyncTargetHost: _lanHost.text.trim(),
        lanSyncPort: _port,
        lanSyncTargetPort: _port,
        lanSyncToken: _lanToken.text.trim(),
      ),
    );
    if (mounted) _snack(s.save);
  }

  Future<void> _testLan() async {
    final (_, msg) = await c.lanSync.pingPeer(
      targetHost: _lanHost.text.trim(),
      targetPort: _port,
      token: _lanToken.text.trim(),
      zh: zh,
    );
    if (mounted) setState(() => _lanTestResult = msg);
  }
}

/// Adds an IMAP account from a provider preset, with a connection test.
class _AddEmailDialog extends StatefulWidget {
  final AppController controller;

  const _AddEmailDialog({required this.controller});

  @override
  State<_AddEmailDialog> createState() => _AddEmailDialogState();
}

class _AddEmailDialogState extends State<_AddEmailDialog> {
  var _preset = EmailProviderPreset.presets.first;
  final _email = TextEditingController();
  final _pass = TextEditingController();
  late final _host = TextEditingController(text: _preset.host);
  late final _port = TextEditingController(text: '${_preset.port}');
  String _status = '';
  bool _testing = false;

  AppController get c => widget.controller;
  bool get zh => c.settings.isZh;

  @override
  void dispose() {
    for (final f in [_email, _pass, _host, _port]) {
      f.dispose();
    }
    super.dispose();
  }

  EmailAccount _account() => EmailAccount(
    id: const Uuid().v4(),
    providerId: _preset.id,
    displayName: _preset.name,
    email: _email.text.trim(),
    password: _pass.text.trim(),
    imapHost: _host.text.trim(),
    imapPort: int.tryParse(_port.text.trim()) ?? 993,
  );

  void _pickPreset(String? id) {
    if (id == null) return;
    setState(() {
      _preset = EmailProviderPreset.presets.firstWhere((p) => p.id == id);
      if (_preset.host.isNotEmpty) {
        _host.text = _preset.host;
        _port.text = '${_preset.port}';
      }
    });
  }

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _status = zh ? '正在测试连接...' : 'Testing connection...';
    });
    final (_, msg) = await c.emailService.testConnection(_account(), zh: zh);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _status = msg;
    });
  }

  Future<void> _save() async {
    if (_email.text.trim().isEmpty || _host.text.trim().isEmpty) return;
    await c.saveEmailAccount(_account());
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = S(zh);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(s.addEmailAccount),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _preset.id,
                decoration: InputDecoration(
                  labelText: zh ? '邮箱服务商预设' : 'Email Provider Preset',
                ),
                items: [
                  for (final p in EmailProviderPreset.presets)
                    DropdownMenuItem(value: p.id, child: Text(p.name)),
                ],
                onChanged: _pickPreset,
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  zh ? _preset.helpZh : _preset.helpEn,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _email,
                decoration: InputDecoration(
                  labelText: zh ? '邮箱地址' : 'Email Address',
                  hintText: 'you@gmail.com',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _pass,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: zh
                      ? '应用专用密码 / 授权码'
                      : 'App Password / Authorization Code',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _host,
                      decoration: const InputDecoration(labelText: 'IMAP Host'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _port,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Port'),
                    ),
                  ),
                ],
              ),
              if (_status.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  _status,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _testing ? null : _test, child: Text(s.test)),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        FilledButton(onPressed: _save, child: Text(s.save)),
      ],
    );
  }
}

class _PermissionRow extends StatelessWidget {
  final String title;
  final bool granted;
  final String grantedLabel;
  final String grantLabel;
  final VoidCallback onGrant;

  const _PermissionRow({
    required this.title,
    required this.granted,
    required this.grantedLabel,
    required this.grantLabel,
    required this.onGrant,
  });

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    leading: Icon(
      granted ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
      color: granted ? AppTheme.accentEmerald : AppTheme.accentAmber,
    ),
    title: Text(title),
    trailing: granted
        ? Chip(
            label: Text(
              grantedLabel,
              style: const TextStyle(
                fontSize: 11,
                color: AppTheme.accentEmerald,
              ),
            ),
          )
        : FilledButton.tonal(onPressed: onGrant, child: Text(grantLabel)),
  );
}
