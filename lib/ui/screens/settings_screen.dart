import 'package:material_ui/material_ui.dart';

import '../../core/app_info.dart';
import '../../l10n/app_strings.dart';
import '../../models/app_settings.dart';
import '../../services/app_controller.dart';
import '../../services/app_updater_service.dart';
import '../theme.dart';

/// Language and theme, update channel and in-app updates, the optional AI
/// analyzer, VIP and keyword rules, and the call alarm's voice settings.
class SettingsScreen extends StatefulWidget {
  final AppController controller;

  const SettingsScreen({super.key, required this.controller});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppController get c => widget.controller;
  AppSettings get st => c.settings;
  S get s => S(st.isZh);
  bool get zh => st.isZh;

  late final _apiKey = TextEditingController(text: st.aiApiKey);
  late final _baseUrl = TextEditingController(text: st.aiBaseUrl);
  late final _model = TextEditingController(text: st.aiModel);
  late final _vip = TextEditingController(text: st.vipContacts.join(', '));
  late final _boost = TextEditingController(text: st.boostKeywords.join(', '));
  late final _mute = TextEditingController(text: st.muteKeywords.join(', '));
  late final _ttsBaseUrl = TextEditingController(text: st.ttsApiBaseUrl);
  late final _ttsApiKey = TextEditingController(text: st.ttsApiKey);
  late final _ttsModel = TextEditingController(text: st.ttsModel);
  late final _ttsVoice = TextEditingController(text: st.ttsVoice);

  late final _fields = [
    _apiKey, _baseUrl, _model, _vip, _boost, //
    _mute, _ttsBaseUrl, _ttsApiKey, _ttsModel, _ttsVoice,
  ];

  bool _testingAi = false;
  String _aiTestMsg = '';
  bool _isNarrow = false;

  @override
  void dispose() {
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  void _set(AppSettings next) => c.updateSettings(next);

  static List<String> _splitCsv(String raw) => raw
      .split(RegExp(r'[,，\n]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  Future<void> _saveTextFields() async {
    await c.updateSettings(
      st.copyWith(
        aiApiKey: _apiKey.text.trim(),
        aiBaseUrl: _baseUrl.text.trim(),
        aiModel: _model.text.trim(),
        vipContacts: _splitCsv(_vip.text),
        boostKeywords: _splitCsv(_boost.text),
        muteKeywords: _splitCsv(_mute.text),
        ttsApiBaseUrl: _ttsBaseUrl.text.trim(),
        ttsApiKey: _ttsApiKey.text.trim(),
        ttsModel: _ttsModel.text.trim(),
        ttsVoice: _ttsVoice.text.trim(),
      ),
    );
    if (mounted) _snack(zh ? '设置已保存！' : 'Settings saved!');
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _testAi() async {
    await _saveTextFields();
    setState(() {
      _testingAi = true;
      _aiTestMsg = zh ? '正在测试 AI...' : 'Testing AI...';
    });
    final (_, msg) = await c.analyzer.aiService.testConnection(c.settings);
    if (mounted) {
      setState(() {
        _testingAi = false;
        _aiTestMsg = msg;
      });
    }
  }

  Future<void> _testCall() async {
    await _saveTextFields();
    if (!mounted) return;
    _snack(s.testReminderScheduled);
    await c.triggerTestCallAlarm();
  }

  @override
  Widget build(BuildContext context) {
    _isNarrow = MediaQuery.sizeOf(context).width < 600;
    final pad = _isNarrow ? 14.0 : 20.0;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.fromLTRB(pad, 16, pad, 96),
        children: [
          Text(
            s.settingsTitle,
            style: (_isNarrow ? text.titleLarge : text.headlineSmall)?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 16),
          for (final section in [
            _updateSection(),
            _appearanceSection(),
            _aiSection(),
            _rulesSection(),
            _alarmSection(),
          ]) ...[section, const SizedBox(height: 14)],
        ],
      ),
    );
  }

  // ───────────────────────── Shared pieces ─────────────────────────

  Widget _gap([double h = 10]) => SizedBox(height: h);

  Widget _field(
    TextEditingController ctrl,
    String label, {
    String? hint,
    bool obscure = false,
  }) => TextField(
    controller: ctrl,
    obscureText: obscure,
    decoration: InputDecoration(labelText: label, hintText: hint),
  );

  /// Two fields side by side, stacked on narrow screens.
  Widget _fieldPair(Widget first, Widget second, {int firstFlex = 1}) =>
      _isNarrow
      ? Column(children: [first, _gap(), second])
      : Row(
          children: [
            Expanded(flex: firstFlex, child: first),
            const SizedBox(width: 10),
            Expanded(child: second),
          ],
        );

  /// A label and segmented control, stacked full-width on narrow screens.
  Widget _segmented<T>(
    String label,
    Map<T, String> options,
    T selected,
    ValueChanged<T> onChanged,
  ) {
    final control = SegmentedButton<T>(
      segments: [
        for (final MapEntry(:key, :value) in options.entries)
          ButtonSegment(value: key, label: Text(value)),
      ],
      selected: {selected},
      onSelectionChanged: (set) => onChanged(set.first),
    );
    const bold = TextStyle(fontWeight: FontWeight.w600);
    if (_isNarrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: bold),
          _gap(8),
          SizedBox(width: double.infinity, child: control),
        ],
      );
    }
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [Text(label), control],
    );
  }

  Widget _dropdown<T>(
    String label,
    T value,
    Map<T, String> options,
    ValueChanged<T> onChanged, {
    Key? key,
    String? helper,
  }) => DropdownButtonFormField<T>(
    key: key,
    isExpanded: true,
    initialValue: value,
    decoration: InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 2,
    ),
    items: [
      for (final MapEntry(:key, :value) in options.entries)
        DropdownMenuItem(
          value: key,
          child: Text(value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) {
      if (v != null) onChanged(v);
    },
  );

  Widget _saveButton({bool tonal = true}) => Align(
    alignment: Alignment.centerRight,
    child: tonal
        ? FilledButton.tonal(onPressed: _saveTextFields, child: Text(s.save))
        : FilledButton(onPressed: _saveTextFields, child: Text(s.save)),
  );

  // ───────────────────────── 1. Updates ─────────────────────────

  Widget _updateSection() {
    final upd = c.latestUpdate;
    final hasUpdate = upd?.hasAnyUpdate ?? false;
    final busy = c.isUpdatingInApp;
    return SectionCard(
      title: s.updateSection,
      icon: Icons.system_update_rounded,
      iconColor: AppTheme.accentEmerald,
      description: s.updateDesc,
      children: [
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
              onSelectionChanged: (set) =>
                  _set(st.copyWith(updateChannel: set.first)),
            ),
          ],
        ),
        _gap(12),
        _versionPanel(),
        _gap(),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.autoCheckUpdatesLabel),
          value: st.autoCheckUpdates,
          onChanged: (v) => _set(st.copyWith(autoCheckUpdates: v)),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: c.isCheckingUpdate || busy ? null : c.checkForUpdates,
              icon: c.isCheckingUpdate
                  ? const ButtonSpinner()
                  : const Icon(Icons.sync_rounded, size: 17),
              label: Text(
                c.isCheckingUpdate ? s.checkingUpdates : s.checkUpdateNow,
              ),
            ),
            if (upd?.canInstallInApp ?? false)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.accentEmerald,
                  foregroundColor: Colors.white,
                ),
                onPressed: busy ? null : c.startInAppUpdate,
                icon: busy
                    ? const ButtonSpinner(color: Colors.white)
                    : const Icon(Icons.system_update_alt_rounded, size: 17),
                label: Text(
                  c.updateProgress.stage == InAppUpdateStage.failed
                      ? s.retryInstallUpdate
                      : s.installInAppNow,
                ),
              )
            else if (hasUpdate)
              FilledButton.tonalIcon(
                onPressed: c.openUpdateDownload,
                icon: const Icon(Icons.download_rounded, size: 17),
                label: Text(s.downloadUpdate),
              ),
            if (hasUpdate)
              OutlinedButton.icon(
                onPressed: c.openReleasePage,
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: Text(s.openReleases),
              ),
          ],
        ),
      ],
    );
  }

  Widget _versionPanel() {
    final upd = c.latestUpdate;
    final small = Theme.of(context).textTheme.bodySmall;
    final beta = st.updateChannel == UpdateChannel.beta;
    return InfoPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${s.currentVersionLabel}: ${AppInfo.displayVersion}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          _gap(4),
          Text(
            '${s.trackedSourceLabel}: ${beta ? s.updateChannelBeta : s.updateChannelStable}',
            style: small,
          ),
          if (upd != null) ...[
            _gap(6),
            if (upd.error != null)
              Text(
                upd.error!,
                style: const TextStyle(
                  color: AppTheme.accentRose,
                  fontSize: 12,
                ),
              )
            else ...[
              if (upd.latestReleaseTag != null)
                Text(
                  '${upd.isBetaBuild ? s.latestBetaLabel : s.latestReleaseLabel}: ${upd.latestReleaseTag}',
                  style: small,
                ),
              _gap(6),
              _updateStatusRow(upd.hasAnyUpdate),
            ],
          ],
          if (c.updateProgress.stage != InAppUpdateStage.idle) ...[
            _gap(),
            _inAppUpdateProgress(),
          ],
        ],
      ),
    );
  }

  Widget _updateStatusRow(bool hasUpdate) {
    final color = hasUpdate ? AppTheme.accentAmber : AppTheme.accentEmerald;
    return Row(
      children: [
        Icon(
          hasUpdate ? Icons.new_releases_rounded : Icons.check_circle_rounded,
          size: 16,
          color: color,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            hasUpdate ? '${s.updateAvailableTitle}!' : s.upToDate,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _inAppUpdateProgress() {
    final prog = c.updateProgress;
    final stage = prog.stage;
    final (String text, Color accent, IconData icon) = switch (stage) {
      InAppUpdateStage.idle => ('', AppTheme.accentIndigo, Icons.downloading),
      InAppUpdateStage.downloading => (
        [
          s.downloadingUpdate,
          if (prog.fraction != null) ' ${prog.percent}%',
          if (prog.formattedBytes.isNotEmpty) ' (${prog.formattedBytes})',
        ].join(),
        AppTheme.accentIndigo,
        Icons.downloading_rounded,
      ),
      InAppUpdateStage.verifying => (
        s.verifyingUpdate,
        const Color(0xFF0EA5E9),
        Icons.verified_user_rounded,
      ),
      InAppUpdateStage.installing => (
        s.launchingInstaller,
        AppTheme.accentEmerald,
        Icons.install_mobile_rounded,
      ),
      InAppUpdateStage.permissionRequired => (
        s.installPermissionRequiredHint,
        AppTheme.accentAmber,
        Icons.security_update_warning_rounded,
      ),
      InAppUpdateStage.completed => (
        s.installerLaunchedHint,
        AppTheme.accentEmerald,
        Icons.check_circle_rounded,
      ),
      InAppUpdateStage.failed => (
        prog.errorMessage ?? 'Update installation failed',
        AppTheme.accentRose,
        Icons.error_outline_rounded,
      ),
    };
    if (stage == InAppUpdateStage.idle) return const SizedBox.shrink();

    return InfoPanel(
      key: const Key('in_app_update_progress_box'),
      accent: accent,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 17, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          if (prog.isBusy) ...[
            _gap(8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: stage == InAppUpdateStage.downloading
                    ? prog.fraction
                    : null,
                minHeight: 6,
                color: accent,
              ),
            ),
          ],
          if (stage == InAppUpdateStage.permissionRequired) ...[
            _gap(8),
            FilledButton.tonalIcon(
              onPressed: c.openInstallPermissionSettings,
              icon: const Icon(Icons.settings_rounded, size: 15),
              label: Text(s.grantInstallPermission),
            ),
          ],
        ],
      ),
    );
  }

  // ───────────────────────── 2. Appearance ─────────────────────────

  Widget _appearanceSection() => SectionCard(
    title: s.appearanceSection,
    children: [
      _segmented(
        s.languageLabel,
        const {'en': 'English', 'zh': '简体中文'},
        st.languageCode,
        (v) => _set(st.copyWith(languageCode: v)),
      ),
      _gap(12),
      _segmented(
        s.themeLabel,
        {'dark': s.themeDark, 'light': s.themeLight, 'system': s.themeSystem},
        st.themeMode,
        (v) => _set(st.copyWith(themeMode: v)),
      ),
      _gap(14),
      _dropdown<int>(
        s.messageRetentionLabel,
        st.messageRetentionDays,
        {
          for (final d in const [30, 90, 365, 0])
            d: s.messageRetentionOption(d),
        },
        (d) => _set(st.copyWith(messageRetentionDays: d)),
        key: const Key('message_retention_dropdown'),
        helper: s.messageRetentionHelp,
      ),
    ],
  );

  // ───────────────────────── 3. AI analyzer ─────────────────────────

  void _selectProvider(AiProvider p) {
    _baseUrl.text = p.defaultBaseUrl;
    _model.text = p.defaultModel;
    _set(
      st.copyWith(
        aiProvider: p,
        aiBaseUrl: p.defaultBaseUrl,
        aiModel: p.defaultModel,
      ),
    );
  }

  Widget _aiSection() => SectionCard(
    title: s.aiSection,
    icon: Icons.auto_awesome_rounded,
    iconColor: AppTheme.accentViolet,
    description: s.aiDesc,
    children: [
      _dropdown<AiProvider>(s.aiProviderLabel, st.aiProvider, {
        AiProvider.disabled: zh
            ? '仅使用离线内置解析引擎（免费/隐私）'
            : 'Offline Local Engine Only (Free & Private)',
        AiProvider.openai: 'OpenAI (GPT-4o-mini)',
        AiProvider.gemini: 'Google Gemini (gemini-2.5-flash)',
        AiProvider.deepseek: 'DeepSeek (deepseek-chat)',
        AiProvider.ollama: 'Local Ollama (127.0.0.1:11434)',
        AiProvider.custom: zh
            ? '自定义 OpenAI 兼容接口'
            : 'Custom OpenAI-Compatible API',
      }, _selectProvider),
      if (st.aiProvider != AiProvider.disabled) ...[
        _gap(),
        _field(_apiKey, s.aiApiKeyLabel, obscure: true),
        _gap(),
        _fieldPair(
          _field(_baseUrl, s.aiBaseUrlLabel),
          _field(_model, s.aiModelLabel),
          firstFlex: 2,
        ),
        _gap(12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.tonal(onPressed: _saveTextFields, child: Text(s.save)),
            OutlinedButton.icon(
              onPressed: _testingAi ? null : _testAi,
              icon: const Icon(Icons.bolt_rounded, size: 16),
              label: Text(s.testAiConnection),
            ),
            if (_aiTestMsg.isNotEmpty)
              Text(_aiTestMsg, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ],
    ],
  );

  // ───────────────────────── 4. Rules ─────────────────────────

  Widget _slider(
    String label,
    int value,
    String unit,
    double min,
    double max,
    int divisions,
    AppSettings Function(int) apply,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label),
      Slider(
        value: value.toDouble(),
        min: min,
        max: max,
        divisions: divisions,
        label: '$value$unit',
        onChanged: (v) => _set(apply(v.round())),
      ),
    ],
  );

  Widget _rulesSection() => SectionCard(
    title: s.rulesSection,
    children: [
      _field(
        _vip,
        s.vipContactsLabel,
        hint: zh ? '例如: 老板, 妈妈, 张经理' : 'e.g. Boss, Mom, Alex',
      ),
      _gap(),
      _field(
        _boost,
        s.boostKeywordsLabel,
        hint: zh ? '例如: 面试, 合同, 航班' : 'e.g. interview, contract, flight',
      ),
      _gap(),
      _field(
        _mute,
        s.muteKeywordsLabel,
        hint: zh ? '例如: 广告, 拼团, 推广' : 'e.g. newsletter, promo, sale',
      ),
      _gap(12),
      _slider(
        '${s.callThresholdLabel}: ${st.callThresholdScore}%',
        st.callThresholdScore,
        '%',
        40,
        95,
        11,
        (v) => st.copyWith(callThresholdScore: v),
      ),
      _slider(
        '${s.leadMinutesLabel}: ${st.defaultLeadMinutes} min',
        st.defaultLeadMinutes,
        'm',
        0,
        60,
        12,
        (v) => st.copyWith(defaultLeadMinutes: v),
      ),
      _saveButton(tonal: false),
    ],
  );

  // ───────────────────────── 5. Call alarm & voice ─────────────────────────

  Widget _alarmSection() {
    final off = st.alarmSoundMode == AlarmSoundMode.off;
    final small = Theme.of(context).textTheme.bodySmall;
    return SectionCard(
      title: s.alarmSection,
      icon: Icons.record_voice_over_rounded,
      iconColor: AppTheme.accentMint,
      children: [
        _dropdown<AlarmSoundMode>(s.alarmSoundModeLabel, st.alarmSoundMode, {
          AlarmSoundMode.ringAndVibrate: s.alarmModeRingVibrate,
          AlarmSoundMode.vibrateOnly: s.alarmModeVibrateOnly,
          AlarmSoundMode.off: s.alarmModeOff,
        }, (m) => _set(st.copyWith(alarmSoundMode: m))),
        if (off) ...[
          _gap(6),
          Text(
            s.alarmModeOffHint,
            style: small?.copyWith(color: AppTheme.accentAmber),
          ),
        ],
        _gap(4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.voiceReadoutLabel),
          value: st.enableVoiceReadout,
          onChanged: off
              ? null
              : (v) => _set(st.copyWith(enableVoiceReadout: v)),
        ),
        _gap(12),
        Text(s.testReminderHint, style: small),
        _gap(8),
        FilledButton.icon(
          onPressed: _testCall,
          icon: const Icon(Icons.ring_volume_rounded, size: 17),
          label: Text(s.testCallNow),
        ),
        _gap(8),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: ValueKey(st.speechMode),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            title: Text(s.advancedVoiceSettings),
            initiallyExpanded: st.speechMode == SpeechMode.neural,
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: _advancedVoice(),
          ),
        ),
      ],
    );
  }

  List<Widget> _advancedVoice() => [
    _voiceDiagnostics(),
    _gap(12),
    _dropdown<SpeechMode>(s.speechEngineModeLabel, st.speechMode, {
      SpeechMode.system: s.speechSystemMode,
      SpeechMode.neural: s.speechNeuralMode,
    }, (m) => _set(st.copyWith(speechMode: m))),
    if (st.speechMode == SpeechMode.neural) ...[
      _gap(),
      _field(_ttsBaseUrl, s.ttsBaseUrlLabel),
      _gap(),
      _field(_ttsApiKey, s.ttsApiKeyLabel, obscure: true),
      _gap(),
      _fieldPair(
        _field(_ttsModel, s.ttsModelLabel),
        _field(_ttsVoice, s.ttsVoiceLabel),
      ),
      _gap(),
      _saveButton(),
    ],
    _gap(12),
    OutlinedButton.icon(
      onPressed: c.nativeBridge.openTtsSettings,
      icon: const Icon(Icons.settings_voice_rounded, size: 17),
      label: Text(s.openSystemVoiceSettings),
    ),
  ];

  Widget _voiceChip(String label, bool ok) => Chip(
    visualDensity: VisualDensity.compact,
    label: Text(
      label,
      style: TextStyle(
        fontSize: 11,
        color: ok ? AppTheme.accentEmerald : AppTheme.accentAmber,
      ),
    ),
  );

  Widget _voiceDiagnostics() {
    final diag = c.ttsDiagnostics;
    final engine = diag.engineName.isNotEmpty
        ? diag.engineName
        : (zh ? '本机语音引擎' : 'System TTS');
    final missing = !diag.hasChineseVoice || !diag.hasEnglishVoice;
    return InfoPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${s.voiceDiagTitle}: $engine',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
          _gap(6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _voiceChip(
                '中文语音: ${diag.hasChineseVoice ? 'OK' : '未检测到'}',
                diag.hasChineseVoice,
              ),
              _voiceChip(
                'English: ${diag.hasEnglishVoice ? 'OK' : 'Missing'}',
                diag.hasEnglishVoice,
              ),
            ],
          ),
          if (missing && st.speechMode == SpeechMode.system) ...[
            _gap(6),
            Text(
              s.missingVoiceHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}
