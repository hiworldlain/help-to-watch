import 'package:material_ui/material_ui.dart';

import '../../core/app_info.dart';
import '../../l10n/app_strings.dart';
import '../../models/app_settings.dart';
import '../../services/app_controller.dart';
import '../../services/app_updater_service.dart';

/// Settings screen for Bilingual Language switching (EN / 简体中文), Theme,
/// GitHub Update Sync (`main` & Releases), Hybrid AI LLM API configuration,
/// VIP contacts, keyword rules, and Call Alarm TTS.
class SettingsScreen extends StatefulWidget {
  final AppController controller;

  const SettingsScreen({super.key, required this.controller});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _baseUrlCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _vipCtrl;
  late final TextEditingController _boostCtrl;
  late final TextEditingController _muteCtrl;
  late final TextEditingController _ttsBaseUrlCtrl;
  late final TextEditingController _ttsApiKeyCtrl;
  late final TextEditingController _ttsModelCtrl;
  late final TextEditingController _ttsVoiceCtrl;

  bool _testingAi = false;
  String _aiTestMsg = '';

  @override
  void initState() {
    super.initState();
    final st = widget.controller.settings;
    _apiKeyCtrl = TextEditingController(text: st.aiApiKey);
    _baseUrlCtrl = TextEditingController(text: st.aiBaseUrl);
    _modelCtrl = TextEditingController(text: st.aiModel);
    _vipCtrl = TextEditingController(text: st.vipContacts.join(', '));
    _boostCtrl = TextEditingController(text: st.boostKeywords.join(', '));
    _muteCtrl = TextEditingController(text: st.muteKeywords.join(', '));
    _ttsBaseUrlCtrl = TextEditingController(text: st.ttsApiBaseUrl);
    _ttsApiKeyCtrl = TextEditingController(text: st.ttsApiKey);
    _ttsModelCtrl = TextEditingController(text: st.ttsModel);
    _ttsVoiceCtrl = TextEditingController(text: st.ttsVoice);
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _vipCtrl.dispose();
    _boostCtrl.dispose();
    _muteCtrl.dispose();
    _ttsBaseUrlCtrl.dispose();
    _ttsApiKeyCtrl.dispose();
    _ttsModelCtrl.dispose();
    _ttsVoiceCtrl.dispose();
    super.dispose();
  }

  List<String> _splitCsv(String raw) => raw
      .split(RegExp(r'[,，\n]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  Future<void> _saveTextFields() async {
    final st = widget.controller.settings;
    await widget.controller.updateSettings(
      st.copyWith(
        aiApiKey: _apiKeyCtrl.text.trim(),
        aiBaseUrl: _baseUrlCtrl.text.trim(),
        aiModel: _modelCtrl.text.trim(),
        vipContacts: _splitCsv(_vipCtrl.text),
        boostKeywords: _splitCsv(_boostCtrl.text),
        muteKeywords: _splitCsv(_muteCtrl.text),
        ttsApiBaseUrl: _ttsBaseUrlCtrl.text.trim(),
        ttsApiKey: _ttsApiKeyCtrl.text.trim(),
        ttsModel: _ttsModelCtrl.text.trim(),
        ttsVoice: _ttsVoiceCtrl.text.trim(),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          st.isZh ? '设置已保存！' : 'Settings saved!',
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
    final isNarrow = MediaQuery.sizeOf(context).width < 600;
    final upd = c.latestUpdate;

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.fromLTRB(isNarrow ? 14 : 20, 16, isNarrow ? 14 : 20, 96),
        children: [
          Text(
            s.settingsTitle,
            style: (isNarrow
                    ? Theme.of(context).textTheme.titleLarge
                    : Theme.of(context).textTheme.headlineSmall)
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),

          // 1. Version & GitHub main Update Sync Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.system_update_rounded,
                        color: Color(0xFF10B981),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.updateSection,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(s.updateDesc, style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text(
                        s.updateChannelLabel,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      SegmentedButton<UpdateChannel>(
                        segments: [
                          ButtonSegment(
                            value: UpdateChannel.stable,
                            label: Text(s.updateChannelStable),
                          ),
                          ButtonSegment(
                            value: UpdateChannel.beta,
                            label: Text(s.updateChannelBeta),
                          ),
                        ],
                        selected: {st.updateChannel},
                        onSelectionChanged: (set) {
                          c.updateSettings(
                            st.copyWith(updateChannel: set.first),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${s.currentVersionLabel}: ${AppInfo.displayVersion}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${s.trackedSourceLabel}: ${st.updateChannel == UpdateChannel.beta ? s.updateChannelBeta : s.updateChannelStable}'
                          '${(upd != null && upd.error == null) ? ' (${upd.trackedRef})' : ''}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (upd != null) ...[
                          const SizedBox(height: 6),
                          if (upd.error != null)
                            Text(
                              upd.error!,
                              style: const TextStyle(color: Color(0xFFF43F5E), fontSize: 12),
                            )
                          else ...[
                            if (upd.latestReleaseTag != null)
                              Text(
                                '${upd.isBetaBuild ? s.latestBetaLabel : s.latestReleaseLabel}: ${upd.latestReleaseTag}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            if (upd.shortMainSha.isNotEmpty)
                              Text(
                                '${s.latestMainLabel}: ${upd.shortMainSha}'
                                '${(upd.latestMainMessage ?? '').isNotEmpty ? ' — ${upd.latestMainMessage}' : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Icon(
                                  upd.hasAnyUpdate
                                      ? Icons.new_releases_rounded
                                      : Icons.check_circle_rounded,
                                  size: 16,
                                  color: upd.hasAnyUpdate
                                      ? const Color(0xFFF59E0B)
                                      : const Color(0xFF10B981),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    upd.hasAnyUpdate
                                        ? '${s.updateAvailableTitle}!'
                                        : s.upToDate,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                      color: upd.hasAnyUpdate
                                          ? const Color(0xFFF59E0B)
                                          : const Color(0xFF10B981),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                        if (c.updateProgress.stage != InAppUpdateStage.idle) ...[
                          const SizedBox(height: 10),
                          _buildInAppUpdateProgressBox(context, c, s),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.autoCheckUpdatesLabel),
                    value: st.autoCheckUpdates,
                    onChanged: (v) =>
                        c.updateSettings(st.copyWith(autoCheckUpdates: v)),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: (c.isCheckingUpdate || c.isUpdatingInApp)
                            ? null
                            : () => c.checkForUpdates(),
                        icon: c.isCheckingUpdate
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync_rounded, size: 17),
                        label: Text(
                          c.isCheckingUpdate
                              ? s.checkingUpdates
                              : s.checkUpdateNow,
                        ),
                      ),
                      if (upd?.canInstallInApp ?? false) ...[
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: c.isUpdatingInApp
                              ? null
                              : () => c.startInAppUpdate(),
                          icon: c.isUpdatingInApp
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.system_update_alt_rounded,
                                  size: 17,
                                ),
                          label: Text(
                            c.updateProgress.stage == InAppUpdateStage.failed
                                ? s.retryInstallUpdate
                                : s.installInAppNow,
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => c.openUpdateDownload(),
                          icon: const Icon(Icons.download_rounded, size: 16),
                          label: Text(s.browserDownload),
                        ),
                      ] else if (upd?.hasAnyUpdate ?? false)
                        FilledButton.tonalIcon(
                          onPressed: () => c.openUpdateDownload(),
                          icon: const Icon(Icons.download_rounded, size: 17),
                          label: Text(s.downloadUpdate),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => c.openReleasePage(),
                        icon: const Icon(Icons.open_in_new_rounded, size: 16),
                        label: Text(s.openReleases),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => c.openMainBranch(),
                        icon: const Icon(Icons.code_rounded, size: 16),
                        label: Text(s.openMainBranch),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 2. Language & Appearance (Responsive for narrow mobile screens)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.appearanceSection,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  if (isNarrow) ...[
                    Text(
                      s.languageLabel,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'en', label: Text('English')),
                          ButtonSegment(value: 'zh', label: Text('简体中文')),
                        ],
                        selected: {st.languageCode},
                        onSelectionChanged: (set) => c.updateSettings(
                          st.copyWith(languageCode: set.first),
                        ),
                      ),
                    ),
                  ] else
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Text(s.languageLabel),
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'en', label: Text('English')),
                            ButtonSegment(value: 'zh', label: Text('简体中文')),
                          ],
                          selected: {st.languageCode},
                          onSelectionChanged: (set) => c.updateSettings(
                            st.copyWith(languageCode: set.first),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  if (isNarrow) ...[
                    Text(
                      s.themeLabel,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        segments: [
                          ButtonSegment(value: 'dark', label: Text(s.themeDark)),
                          ButtonSegment(
                              value: 'light', label: Text(s.themeLight)),
                          ButtonSegment(
                              value: 'system', label: Text(s.themeSystem)),
                        ],
                        selected: {st.themeMode},
                        onSelectionChanged: (set) =>
                            c.updateSettings(st.copyWith(themeMode: set.first)),
                      ),
                    ),
                  ] else
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Text(s.themeLabel),
                        SegmentedButton<String>(
                          segments: [
                            ButtonSegment(value: 'dark', label: Text(s.themeDark)),
                            ButtonSegment(
                                value: 'light', label: Text(s.themeLight)),
                            ButtonSegment(
                                value: 'system', label: Text(s.themeSystem)),
                          ],
                          selected: {st.themeMode},
                          onSelectionChanged: (set) =>
                              c.updateSettings(st.copyWith(themeMode: set.first)),
                        ),
                      ],
                    ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<int>(
                    key: const Key('message_retention_dropdown'),
                    isExpanded: true,
                    initialValue: st.messageRetentionDays,
                    decoration: InputDecoration(
                      labelText: s.messageRetentionLabel,
                      helperText: s.messageRetentionHelp,
                      helperMaxLines: 2,
                    ),
                    items: [
                      for (final days in const [30, 90, 365, 0])
                        DropdownMenuItem(
                          value: days,
                          child: Text(
                            s.messageRetentionOption(days),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (days) {
                      if (days != null) {
                        c.updateSettings(st.copyWith(messageRetentionDays: days));
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 3. Hybrid AI LLM Analyzer
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.auto_awesome_rounded,
                          color: Color(0xFF818CF8)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.aiSection,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(s.aiDesc, style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<AiProvider>(
                    isExpanded: true,
                    initialValue: st.aiProvider,
                    decoration: InputDecoration(labelText: s.aiProviderLabel),
                    items: [
                      DropdownMenuItem(
                        value: AiProvider.disabled,
                        child: Text(
                          zh
                              ? '仅使用离线内置解析引擎（免费/隐私）'
                              : 'Offline Local Engine Only (Free & Private)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const DropdownMenuItem(
                        value: AiProvider.openai,
                        child: Text('OpenAI (GPT-4o-mini)'),
                      ),
                      const DropdownMenuItem(
                        value: AiProvider.gemini,
                        child: Text('Google Gemini (gemini-2.5-flash)'),
                      ),
                      const DropdownMenuItem(
                        value: AiProvider.deepseek,
                        child: Text('DeepSeek (deepseek-chat)'),
                      ),
                      const DropdownMenuItem(
                        value: AiProvider.ollama,
                        child: Text('Local Ollama (127.0.0.1:11434)'),
                      ),
                      DropdownMenuItem(
                        value: AiProvider.custom,
                        child: Text(zh
                            ? '自定义 OpenAI 兼容接口'
                            : 'Custom OpenAI-Compatible API'),
                      ),
                    ],
                    onChanged: (provider) {
                      if (provider == null) return;
                      _baseUrlCtrl.text = provider.defaultBaseUrl;
                      _modelCtrl.text = provider.defaultModel;
                      c.updateSettings(
                        st.copyWith(
                          aiProvider: provider,
                          aiBaseUrl: provider.defaultBaseUrl,
                          aiModel: provider.defaultModel,
                        ),
                      );
                    },
                  ),
                  if (st.aiProvider != AiProvider.disabled) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _apiKeyCtrl,
                      obscureText: true,
                      decoration: InputDecoration(labelText: s.aiApiKeyLabel),
                    ),
                    const SizedBox(height: 10),
                    if (isNarrow) ...[
                      TextField(
                        controller: _baseUrlCtrl,
                        decoration:
                            InputDecoration(labelText: s.aiBaseUrlLabel),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _modelCtrl,
                        decoration: InputDecoration(labelText: s.aiModelLabel),
                      ),
                    ] else
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _baseUrlCtrl,
                              decoration:
                                  InputDecoration(labelText: s.aiBaseUrlLabel),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _modelCtrl,
                              decoration:
                                  InputDecoration(labelText: s.aiModelLabel),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.tonal(
                          onPressed: _saveTextFields,
                          child: Text(s.save),
                        ),
                        OutlinedButton.icon(
                          onPressed: _testingAi
                              ? null
                              : () async {
                                  await _saveTextFields();
                                  setState(() {
                                    _testingAi = true;
                                    _aiTestMsg =
                                        zh ? '正在测试 AI...' : 'Testing AI...';
                                  });
                                  final (_, msg) = await c.analyzer.aiService
                                      .testConnection(c.settings);
                                  if (mounted) {
                                    setState(() {
                                      _testingAi = false;
                                      _aiTestMsg = msg;
                                    });
                                  }
                                },
                          icon: const Icon(Icons.bolt_rounded, size: 16),
                          label: Text(s.testAiConnection),
                        ),
                        if (_aiTestMsg.isNotEmpty)
                          Text(
                            _aiTestMsg,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 4. VIP, Keywords & Threshold Rules
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.rulesSection,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _vipCtrl,
                    decoration: InputDecoration(
                      labelText: s.vipContactsLabel,
                      hintText: zh ? '例如: 老板, 妈妈, 张经理' : 'e.g. Boss, Mom, Alex',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _boostCtrl,
                    decoration: InputDecoration(
                      labelText: s.boostKeywordsLabel,
                      hintText: zh
                          ? '例如: 面试, 合同, 航班'
                          : 'e.g. interview, contract, flight',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _muteCtrl,
                    decoration: InputDecoration(
                      labelText: s.muteKeywordsLabel,
                      hintText: zh
                          ? '例如: 广告, 拼团, 推广'
                          : 'e.g. newsletter, promo, sale',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${s.callThresholdLabel}: ${st.callThresholdScore}%',
                  ),
                  Slider(
                    value: st.callThresholdScore.toDouble(),
                    min: 40,
                    max: 95,
                    divisions: 11,
                    label: '${st.callThresholdScore}%',
                    onChanged: (v) => c.updateSettings(
                      st.copyWith(callThresholdScore: v.round()),
                    ),
                  ),
                  Text(
                    '${s.leadMinutesLabel}: ${st.defaultLeadMinutes} min',
                  ),
                  Slider(
                    value: st.defaultLeadMinutes.toDouble(),
                    min: 0,
                    max: 60,
                    divisions: 12,
                    label: '${st.defaultLeadMinutes}m',
                    onChanged: (v) => c.updateSettings(
                      st.copyWith(defaultLeadMinutes: v.round()),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: _saveTextFields,
                      child: Text(s.save),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 5. Call-Style Alarm & Voice Readout (System TTS Diagnostics + Optional Neural TTS API)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.record_voice_over_rounded,
                          color: Color(0xFF34D399)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.alarmSection,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<AlarmSoundMode>(
                    isExpanded: true,
                    initialValue: st.alarmSoundMode,
                    decoration: InputDecoration(
                      labelText: s.alarmSoundModeLabel,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: AlarmSoundMode.ringAndVibrate,
                        child: Text(
                          s.alarmModeRingVibrate,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: AlarmSoundMode.vibrateOnly,
                        child: Text(
                          s.alarmModeVibrateOnly,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: AlarmSoundMode.off,
                        child: Text(
                          s.alarmModeOff,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    onChanged: (mode) {
                      if (mode != null) {
                        c.updateSettings(st.copyWith(alarmSoundMode: mode));
                      }
                    },
                  ),
                  if (st.alarmSoundMode == AlarmSoundMode.off) ...[
                    const SizedBox(height: 6),
                    Text(
                      s.alarmModeOffHint,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: const Color(0xFFF59E0B),
                          ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.voiceReadoutLabel),
                    value: st.enableVoiceReadout,
                    onChanged: st.alarmSoundMode == AlarmSoundMode.off
                        ? null
                        : (v) => c.updateSettings(
                              st.copyWith(enableVoiceReadout: v),
                            ),
                  ),
                  const SizedBox(height: 8),

                  const SizedBox(height: 4),
                  Text(
                    s.testReminderHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () async {
                      await _saveTextFields();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(s.testReminderScheduled)),
                      );
                      await c.triggerTestCallAlarm();
                    },
                    icon: const Icon(Icons.ring_volume_rounded, size: 17),
                    label: Text(s.testCallNow),
                  ),
                  const SizedBox(height: 8),
                  Theme(
                    data: Theme.of(context)
                        .copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      key: ValueKey(st.speechMode),
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(bottom: 8),
                      title: Text(s.advancedVoiceSettings),
                      initiallyExpanded: st.speechMode == SpeechMode.neural,
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                  // Device Voice Diagnostics Box
                  Builder(
                    builder: (context) {
                      final diag = c.ttsDiagnostics;
                      final missing = !diag.hasChineseVoice || !diag.hasEnglishVoice;
                      return Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest
                              .withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${s.voiceDiagTitle}: ${diag.engineName.isEmpty ? (zh ? '本机语音引擎' : 'System TTS') : diag.engineName}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                Chip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(
                                    '中文语音: ${diag.hasChineseVoice ? 'OK' : '未检测到'}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: diag.hasChineseVoice
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFFF59E0B),
                                    ),
                                  ),
                                ),
                                Chip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(
                                    'English: ${diag.hasEnglishVoice ? 'OK' : 'Missing'}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: diag.hasEnglishVoice
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFFF59E0B),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (missing && st.speechMode == SpeechMode.system) ...[
                              const SizedBox(height: 6),
                              Text(
                                s.missingVoiceHint,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),

                  DropdownButtonFormField<SpeechMode>(
                    isExpanded: true,
                    initialValue: st.speechMode,
                    decoration:
                        InputDecoration(labelText: s.speechEngineModeLabel),
                    items: [
                      DropdownMenuItem(
                        value: SpeechMode.system,
                        child: Text(s.speechSystemMode),
                      ),
                      DropdownMenuItem(
                        value: SpeechMode.neural,
                        child: Text(s.speechNeuralMode),
                      ),
                    ],
                    onChanged: (mode) {
                      if (mode != null) {
                        c.updateSettings(st.copyWith(speechMode: mode));
                      }
                    },
                  ),

                  if (st.speechMode == SpeechMode.neural) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _ttsBaseUrlCtrl,
                      decoration: InputDecoration(labelText: s.ttsBaseUrlLabel),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _ttsApiKeyCtrl,
                      obscureText: true,
                      decoration: InputDecoration(labelText: s.ttsApiKeyLabel),
                    ),
                    const SizedBox(height: 10),
                    if (isNarrow) ...[
                      TextField(
                        controller: _ttsModelCtrl,
                        decoration: InputDecoration(labelText: s.ttsModelLabel),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _ttsVoiceCtrl,
                        decoration: InputDecoration(labelText: s.ttsVoiceLabel),
                      ),
                    ] else
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _ttsModelCtrl,
                              decoration:
                                  InputDecoration(labelText: s.ttsModelLabel),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _ttsVoiceCtrl,
                              decoration:
                                  InputDecoration(labelText: s.ttsVoiceLabel),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.tonal(
                        onPressed: _saveTextFields,
                        child: Text(s.save),
                      ),
                    ),
                  ],

                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () => c.nativeBridge.openTtsSettings(),
                          icon: const Icon(Icons.settings_voice_rounded, size: 17),
                          label: Text(s.openSystemVoiceSettings),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInAppUpdateProgressBox(
    BuildContext context,
    AppController c,
    S s,
  ) {
    final prog = c.updateProgress;
    final stage = prog.stage;

    String statusText;
    Color accentColor = const Color(0xFF6366F1);
    IconData icon = Icons.downloading_rounded;

    switch (stage) {
      case InAppUpdateStage.downloading:
        final pctStr = prog.fraction != null ? ' ${prog.percent}%' : '';
        final bytesStr = prog.formattedBytes.isNotEmpty
            ? ' (${prog.formattedBytes})'
            : '';
        statusText = '${s.downloadingUpdate}$pctStr$bytesStr';
        accentColor = const Color(0xFF6366F1);
        icon = Icons.downloading_rounded;
      case InAppUpdateStage.verifying:
        statusText = s.verifyingUpdate;
        accentColor = const Color(0xFF0EA5E9);
        icon = Icons.verified_user_rounded;
      case InAppUpdateStage.installing:
        statusText = s.launchingInstaller;
        accentColor = const Color(0xFF10B981);
        icon = Icons.install_mobile_rounded;
      case InAppUpdateStage.permissionRequired:
        statusText = s.installPermissionRequiredHint;
        accentColor = const Color(0xFFF59E0B);
        icon = Icons.security_update_warning_rounded;
      case InAppUpdateStage.completed:
        statusText = s.installerLaunchedHint;
        accentColor = const Color(0xFF10B981);
        icon = Icons.check_circle_rounded;
      case InAppUpdateStage.failed:
        statusText = prog.errorMessage ?? 'Update installation failed';
        accentColor = const Color(0xFFF43F5E);
        icon = Icons.error_outline_rounded;
      case InAppUpdateStage.idle:
        return const SizedBox.shrink();
    }

    return Container(
      key: const Key('in_app_update_progress_box'),
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accentColor.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 17, color: accentColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  statusText,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: accentColor,
                  ),
                ),
              ),
            ],
          ),
          if (prog.isBusy) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: stage == InAppUpdateStage.downloading
                    ? prog.fraction
                    : null,
                minHeight: 6,
                color: accentColor,
              ),
            ),
          ],
          if (stage == InAppUpdateStage.permissionRequired) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => c.openInstallPermissionSettings(),
                  icon: const Icon(Icons.settings_rounded, size: 15),
                  label: Text(s.grantInstallPermission),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
