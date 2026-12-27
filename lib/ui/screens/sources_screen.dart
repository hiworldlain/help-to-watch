import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../l10n/app_strings.dart';
import '../../models/email_account.dart';
import '../../models/message_source.dart';
import '../../services/app_controller.dart';
import '../../services/lan_sync_service.dart';
import '../widgets/source_badge.dart';

/// Platform-tailored Sources & Sync screen:
/// - On Android: NotificationListenerService, Exact Alarm, Battery Exemption, App switches, LAN Push to PC
/// - On Windows x64: Windows Notification Center DB, WeChat/QQ Window Watch, Hotkey Ctrl+Alt+H, Tray/AutoStart, LAN Receiver Server
/// - On Both: Direct TLS IMAP Email Accounts (Gmail, Outlook, QQ Mail, 163 Mail, Custom)
class SourcesScreen extends StatefulWidget {
  final AppController controller;

  const SourcesScreen({super.key, required this.controller});

  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> {
  late final TextEditingController _lanHostCtrl;
  late final TextEditingController _lanPortCtrl;
  late final TextEditingController _lanTokenCtrl;
  String _lanTestResult = '';

  @override
  void initState() {
    super.initState();
    final st = widget.controller.settings;
    _lanHostCtrl = TextEditingController(text: st.lanSyncTargetHost);
    _lanPortCtrl = TextEditingController(text: '${st.lanSyncPort}');
    _lanTokenCtrl = TextEditingController(text: st.lanSyncToken);
  }

  /// Shows an error and returns false if the typed PIN is empty or too weak.
  bool _checkPin(BuildContext context, S s) {
    if (LanSyncService.isUsablePin(_lanTokenCtrl.text)) return true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(s.lanPinTooWeak)),
    );
    return false;
  }

  @override
  void dispose() {
    _lanHostCtrl.dispose();
    _lanPortCtrl.dispose();
    _lanTokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _showAddEmailDialog() async {
    final c = widget.controller;
    final zh = c.settings.isZh;
    final s = S(zh);

    var selectedPreset = EmailProviderPreset.presets.first;
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final hostCtrl = TextEditingController(text: selectedPreset.host);
    final portCtrl = TextEditingController(text: '${selectedPreset.port}');
    String testStatus = '';
    bool testing = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(s.addEmailAccount),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedPreset.id,
                    decoration: InputDecoration(
                      labelText: zh ? '邮箱服务商预设' : 'Email Provider Preset',
                    ),
                    items: EmailProviderPreset.presets
                        .map(
                          (p) => DropdownMenuItem(
                            value: p.id,
                            child: Text(p.name),
                          ),
                        )
                        .toList(),
                    onChanged: (id) {
                      if (id == null) return;
                      final preset = EmailProviderPreset.presets
                          .firstWhere((p) => p.id == id);
                      setDialogState(() {
                        selectedPreset = preset;
                        if (preset.host.isNotEmpty) {
                          hostCtrl.text = preset.host;
                          portCtrl.text = '${preset.port}';
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Theme.of(ctx)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      zh ? selectedPreset.helpZh : selectedPreset.helpEn,
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: emailCtrl,
                    decoration: InputDecoration(
                      labelText: zh ? '邮箱地址' : 'Email Address',
                      hintText: 'you@gmail.com',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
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
                          controller: hostCtrl,
                          decoration: const InputDecoration(
                            labelText: 'IMAP Host',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: portCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Port'),
                        ),
                      ),
                    ],
                  ),
                  if (testStatus.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      testStatus,
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: testing
                  ? null
                  : () async {
                      setDialogState(() {
                        testing = true;
                        testStatus = zh ? '正在测试连接...' : 'Testing connection...';
                      });
                      final acc = EmailAccount(
                        id: const Uuid().v4(),
                        providerId: selectedPreset.id,
                        displayName: selectedPreset.name,
                        email: emailCtrl.text.trim(),
                        password: passCtrl.text.trim(),
                        imapHost: hostCtrl.text.trim(),
                        imapPort: int.tryParse(portCtrl.text.trim()) ?? 993,
                      );
                      final (_, msg) =
                          await c.emailService.testConnection(acc, zh: zh);
                      setDialogState(() {
                        testing = false;
                        testStatus = msg;
                      });
                    },
              child: Text(s.test),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () async {
                if (emailCtrl.text.trim().isEmpty ||
                    hostCtrl.text.trim().isEmpty) {
                  return;
                }
                final acc = EmailAccount(
                  id: const Uuid().v4(),
                  providerId: selectedPreset.id,
                  displayName: selectedPreset.name,
                  email: emailCtrl.text.trim(),
                  password: passCtrl.text.trim(),
                  imapHost: hostCtrl.text.trim(),
                  imapPort: int.tryParse(portCtrl.text.trim()) ?? 993,
                );
                await c.saveEmailAccount(acc);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: Text(s.save),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final st = c.settings;
    final zh = st.isZh;
    final s = S(zh);
    final status = c.platformStatus;

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  s.sourcesTitle,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
              IconButton(
                tooltip: s.refresh,
                onPressed: () => c.refreshPlatformStatus(),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 1. Platform-Specific Native Capture Engine Card
          if (Platform.isAndroid)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.android_rounded, color: Color(0xFF3DDC84)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            s.androidEngineTitle,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      s.androidEngineDesc,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    _PermissionRow(
                      title: s.permNotificationListener,
                      granted: status.notificationListenerEnabled,
                      grantedLabel: s.granted,
                      grantLabel: s.grantPermission,
                      onGrant: () =>
                          c.nativeBridge.openNotificationListenerSettings(),
                    ),
                    _PermissionRow(
                      title: s.permPostNotifications,
                      granted: status.postNotificationsGranted,
                      grantedLabel: s.granted,
                      grantLabel: s.grantPermission,
                      onGrant: () =>
                          c.nativeBridge.requestPostNotificationsPermission(),
                    ),
                    _PermissionRow(
                      title: s.permExactAlarm,
                      granted: status.exactAlarmGranted,
                      grantedLabel: s.granted,
                      grantLabel: s.grantPermission,
                      onGrant: () => c.nativeBridge.openExactAlarmSettings(),
                    ),
                    _PermissionRow(
                      title: s.permBattery,
                      granted: status.batteryOptimizationIgnored,
                      grantedLabel: s.granted,
                      grantLabel: s.grantPermission,
                      onGrant: () =>
                          c.nativeBridge.requestIgnoreBatteryOptimizations(),
                    ),
                  ],
                ),
              ),
            )
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.desktop_windows_rounded,
                            color: Color(0xFF38BDF8)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            s.windowsEngineTitle,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      s.windowsEngineDesc,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF38BDF8).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.keyboard_command_key_rounded,
                              size: 18, color: Color(0xFF38BDF8)),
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
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.watchWinToast),
                      value: st.watchWindowsNotifications,
                      onChanged: (v) => c.updateSettings(
                        st.copyWith(watchWindowsNotifications: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.watchDesktopChat),
                      value: st.watchDesktopChatWindows,
                      onChanged: (v) => c.updateSettings(
                        st.copyWith(watchDesktopChatWindows: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.watchClipboard),
                      value: st.watchClipboardSmart,
                      onChanged: (v) => c.updateSettings(
                        st.copyWith(watchClipboardSmart: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.minimizeToTray),
                      value: st.minimizeToTrayOnClose,
                      onChanged: (v) => c.updateSettings(
                        st.copyWith(minimizeToTrayOnClose: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.startWithWindows),
                      value: st.startWithWindows,
                      onChanged: (v) => c.updateSettings(
                        st.copyWith(startWithWindows: v),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          const SizedBox(height: 14),

          // 2. Monitored Platform Toggles (WeChat, QQ, WhatsApp, Instagram, Facebook, Email)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.monitoredAppsTitle,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: MessageSource.monitorableSources.map((src) {
                      final active = st.enabledSources.contains(src);
                      return FilterChip(
                        selected: active,
                        avatar: Icon(src.icon, size: 16, color: src.brandColor),
                        label: Text(src.label(zh: zh)),
                        onSelected: (v) {
                          final next = Set<MessageSource>.from(st.enabledSources);
                          if (v) {
                            next.add(src);
                          } else {
                            next.remove(src);
                          }
                          c.updateSettings(st.copyWith(enabledSources: next));
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // 3. Direct Email (IMAP) Accounts
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SourceBadge(
                        source: MessageSource.email,
                        zh: zh,
                        compact: true,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.emailImapTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (c.emailAccounts.isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: c.isSyncingEmails
                              ? null
                              : () => c.pollAllEmailsNow(),
                          icon: c.isSyncingEmails
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2),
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
                  Text(
                    s.emailImapDesc,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  if (c.emailAccounts.isEmpty)
                    Text(
                      s.noEmailAccounts,
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else
                    ...c.emailAccounts.map(
                      (acc) => ListTile(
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
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // 4. Android <-> Windows Local Wi-Fi (LAN) Sync Bridge
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.wifi_tethering_rounded,
                          color: Color(0xFF10B981)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.lanSyncTitle,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.lanSyncDesc,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  if (c.localLanIps.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${s.lanServerAddress}: ${c.localLanIps.join(", ")}  ·  ${s.lanPort}: ${st.lanSyncPort}  ·  ${s.lanToken}: ${st.lanSyncToken}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: s.copy,
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: c.localLanIps.first),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(s.copied)),
                              );
                            },
                            icon: const Icon(Icons.copy_rounded, size: 16),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.lanServerToggle),
                    subtitle: Text(
                      c.lanSync.isServerRunning
                          ? '${s.active} (:${c.lanSync.activePort})'
                          : s.disabled,
                    ),
                    value: st.lanSyncServerEnabled,
                    onChanged: (v) {
                      if (v && !_checkPin(context, s)) return;
                      c.updateSettings(
                      st.copyWith(
                        lanSyncServerEnabled: v,
                        lanSyncPort:
                            int.tryParse(_lanPortCtrl.text.trim()) ?? 58721,
                        lanSyncToken: _lanTokenCtrl.text.trim(),
                      ),
                    );
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.lanPushToggle),
                    value: st.lanSyncPushEnabled,
                    onChanged: (v) {
                      if (v && !_checkPin(context, s)) return;
                      c.updateSettings(
                      st.copyWith(
                        lanSyncPushEnabled: v,
                        lanSyncTargetHost: _lanHostCtrl.text.trim(),
                        lanSyncTargetPort:
                            int.tryParse(_lanPortCtrl.text.trim()) ?? 58721,
                        lanSyncToken: _lanTokenCtrl.text.trim(),
                      ),
                    );
                    },
                  ),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth < 520) {
                        return Column(
                          children: [
                            TextField(
                              controller: _lanHostCtrl,
                              decoration:
                                  InputDecoration(labelText: s.lanTargetHost),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _lanPortCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration:
                                        InputDecoration(labelText: s.lanPort),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: _lanTokenCtrl,
                                    decoration:
                                        InputDecoration(labelText: s.lanToken),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _lanHostCtrl,
                              decoration:
                                  InputDecoration(labelText: s.lanTargetHost),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _lanPortCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(labelText: s.lanPort),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _lanTokenCtrl,
                              decoration: InputDecoration(labelText: s.lanToken),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.tonal(
                        onPressed: () async {
                          if (!_checkPin(context, s)) return;
                          await c.updateSettings(
                            st.copyWith(
                              lanSyncTargetHost: _lanHostCtrl.text.trim(),
                              lanSyncPort:
                                  int.tryParse(_lanPortCtrl.text.trim()) ??
                                      58721,
                              lanSyncTargetPort:
                                  int.tryParse(_lanPortCtrl.text.trim()) ??
                                      58721,
                              lanSyncToken: _lanTokenCtrl.text.trim(),
                            ),
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(s.save)),
                          );
                        },
                        child: Text(s.save),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          setState(
                            () => _lanTokenCtrl.text =
                                LanSyncService.generatePairingPin(),
                          );
                        },
                        icon: const Icon(Icons.key_rounded, size: 16),
                        label: Text(s.regeneratePin),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final (_, msg) = await c.lanSync.pingPeer(
                            targetHost: _lanHostCtrl.text.trim(),
                            targetPort:
                                int.tryParse(_lanPortCtrl.text.trim()) ?? 58721,
                            token: _lanTokenCtrl.text.trim(),
                            zh: zh,
                          );
                          if (mounted) {
                            setState(() => _lanTestResult = msg);
                          }
                        },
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
              ),
            ),
          ),
        ],
      ),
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
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(
        granted ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
        color: granted ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
      ),
      title: Text(title),
      trailing: granted
          ? Chip(
              label: Text(
                grantedLabel,
                style: const TextStyle(fontSize: 11, color: Color(0xFF10B981)),
              ),
            )
          : FilledButton.tonal(
              onPressed: onGrant,
              child: Text(grantLabel),
            ),
    );
  }
}
