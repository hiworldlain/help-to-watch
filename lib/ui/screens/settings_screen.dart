import 'package:material_ui/material_ui.dart';

import '../../l10n/app_strings.dart';
import '../../models/app_settings.dart';
import '../../services/app_controller.dart';

/// Settings screen for Bilingual Language switching (EN / 简体中文), Theme,
/// Hybrid AI LLM API configuration, VIP contacts, keyword rules, and Call Alarm TTS.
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
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _vipCtrl.dispose();
    _boostCtrl.dispose();
    _muteCtrl.dispose();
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

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
        children: [
          Text(
            s.settingsTitle,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 16),

          // 1. Language & Appearance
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
                  Row(
                    children: [
                      Expanded(child: Text(s.languageLabel)),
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
                  Row(
                    children: [
                      Expanded(child: Text(s.themeLabel)),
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
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 2. Hybrid AI LLM Analyzer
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
                    initialValue: st.aiProvider,
                    decoration: InputDecoration(labelText: s.aiProviderLabel),
                    items: [
                      DropdownMenuItem(
                        value: AiProvider.disabled,
                        child: Text(zh
                            ? '仅使用离线内置解析引擎（免费/隐私）'
                            : 'Offline Local Engine Only (Free & Private)'),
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
                        child: Text(zh ? '自定义 OpenAI 兼容接口' : 'Custom OpenAI-Compatible API'),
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

          // 3. VIP, Keywords & Threshold Rules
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
                      hintText: zh ? '例如: 面试, 合同, 航班' : 'e.g. interview, contract, flight',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _muteCtrl,
                    decoration: InputDecoration(
                      labelText: s.muteKeywordsLabel,
                      hintText: zh ? '例如: 广告, 拼团, 推广' : 'e.g. newsletter, promo, sale',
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

          // 4. Call-Style Alarm & Voice Readout
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.alarmSection,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.voiceReadoutLabel),
                    value: st.enableVoiceReadout,
                    onChanged: (v) =>
                        c.updateSettings(st.copyWith(enableVoiceReadout: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.vibrationLabel),
                    value: st.enableVibration,
                    onChanged: (v) =>
                        c.updateSettings(st.copyWith(enableVibration: v)),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => c.triggerTestCallAlarm(),
                    icon: const Icon(Icons.ring_volume_rounded),
                    label: Text(s.testCallNow),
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
