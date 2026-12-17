import 'dart:convert';

import 'message_source.dart';

/// Optional LLM provider for hybrid message understanding.
enum AiProvider {
  disabled('', ''),
  openai('https://api.openai.com/v1', 'gpt-4o-mini'),
  gemini(
    'https://generativelanguage.googleapis.com/v1beta',
    'gemini-2.5-flash',
  ),
  deepseek('https://api.deepseek.com/v1', 'deepseek-chat'),
  ollama('http://127.0.0.1:11434/v1', 'qwen2.5:7b'),
  custom('https://api.openai.com/v1', 'gpt-4o-mini');

  final String defaultBaseUrl;
  final String defaultModel;

  const AiProvider(this.defaultBaseUrl, this.defaultModel);

  static AiProvider fromId(String? id) =>
      _byName(values, id?.toLowerCase()) ?? disabled;
}

/// How the call alarm speaks.
enum SpeechMode {
  /// Built-in offline voice (Windows OneCore/SAPI, Android TextToSpeech).
  system,

  /// An OpenAI-compatible `/v1/audio/speech` API, falling back to [system].
  neural;

  static SpeechMode fromId(String? id) =>
      id?.toLowerCase() == 'neural' ? neural : system;
}

/// Sound and vibration for the call-style alarm.
enum AlarmSoundMode {
  ringAndVibrate,
  vibrateOnly,

  /// Silent: full-screen alert only, no ring, vibration or automatic voice.
  off;

  /// The old "ringOnly" choice was removed; it now reads as ring + vibrate.
  static AlarmSoundMode fromId(String? id) =>
      _byName(values, id) ?? ringAndVibrate;

  bool get playsRingtone => this == ringAndVibrate;
  bool get vibrates => this != off;
  bool get allowsAutoVoice => this != off;
}

/// Which GitHub releases the app updates from.
enum UpdateChannel {
  /// Official stable releases.
  stable,

  /// The newest pre-release / test build.
  beta;

  static UpdateChannel fromId(String? id) =>
      id?.toLowerCase() == 'beta' ? beta : stable;
}

T? _byName<T extends Enum>(List<T> values, String? name) =>
    values.where((v) => v.name == name).firstOrNull;

/// All user settings, stored locally as one JSON object.
class AppSettings {
  final String languageCode; // 'en' or 'zh'
  final String themeMode; // 'system', 'light' or 'dark'

  // Sources
  final Set<MessageSource> enabledSources;
  final List<String> customAndroidPackages;

  // Windows watchers
  final bool watchWindowsNotifications;
  final bool watchDesktopChatWindows;
  final bool watchClipboardSmart;
  final bool startWithWindows;
  final bool minimizeToTrayOnClose;

  final int emailPollIntervalMinutes;

  /// Captured messages older than this are deleted automatically (unless
  /// linked to a reminder). 0 keeps them forever.
  final int messageRetentionDays;

  // Analyzer
  final AiProvider aiProvider;
  final String aiApiKey;
  final String aiBaseUrl;
  final String aiModel;
  final List<String> vipContacts;
  final List<String> boostKeywords;
  final List<String> muteKeywords;
  final int callThresholdScore; // at or above: call-style alarm
  final int noticeThresholdScore; // at or above: standard notice
  final int defaultLeadMinutes; // remind this long before the event

  // Call alarm and voice
  final AlarmSoundMode alarmSoundMode;
  final bool enableVoiceReadout;
  final int defaultSnoozeMinutes;
  final SpeechMode speechMode;
  final String ttsApiBaseUrl;
  final String ttsApiKey;
  final String ttsModel;
  final String ttsVoice;

  // LAN sync: the PC usually receives, the phone usually pushes.
  final bool lanSyncServerEnabled;
  final int lanSyncPort;
  final String lanSyncToken;
  final bool lanSyncPushEnabled;
  final String lanSyncTargetHost; // e.g. '192.168.1.100'
  final int lanSyncTargetPort;

  // Updates
  final bool autoCheckUpdates;
  final UpdateChannel updateChannel;

  const AppSettings({
    this.languageCode = 'en',
    this.themeMode = 'dark',
    this.enabledSources = const {
      MessageSource.wechat,
      MessageSource.qq,
      MessageSource.whatsapp,
      MessageSource.instagram,
      MessageSource.facebook,
      MessageSource.email,
    },
    this.customAndroidPackages = const [],
    this.watchWindowsNotifications = true,
    this.watchDesktopChatWindows = true,
    this.watchClipboardSmart = false,
    this.startWithWindows = false,
    this.minimizeToTrayOnClose = true,
    this.emailPollIntervalMinutes = 3,
    this.messageRetentionDays = 90,
    this.aiProvider = AiProvider.disabled,
    this.aiApiKey = '',
    this.aiBaseUrl = '',
    this.aiModel = '',
    this.vipContacts = const [],
    this.boostKeywords = const [],
    this.muteKeywords = const [],
    this.callThresholdScore = 70,
    this.noticeThresholdScore = 40,
    this.defaultLeadMinutes = 10,
    this.alarmSoundMode = AlarmSoundMode.ringAndVibrate,
    this.enableVoiceReadout = true,
    this.defaultSnoozeMinutes = 5,
    this.speechMode = SpeechMode.system,
    this.ttsApiBaseUrl = 'https://api.openai.com/v1',
    this.ttsApiKey = '',
    this.ttsModel = 'tts-1',
    this.ttsVoice = 'nova',
    this.lanSyncServerEnabled = false,
    this.lanSyncPort = 58721,
    this.lanSyncToken = '', // a random PIN is generated on first launch
    this.lanSyncPushEnabled = false,
    this.lanSyncTargetHost = '',
    this.lanSyncTargetPort = 58721,
    this.autoCheckUpdates = true,
    this.updateChannel = UpdateChannel.stable,
  });

  bool get isZh => languageCode == 'zh';

  bool get effectivePlayRingtone => alarmSoundMode.playsRingtone;
  bool get effectiveVibrate => alarmSoundMode.vibrates;
  bool get effectiveAutoSpeak =>
      enableVoiceReadout && alarmSoundMode.allowsAutoVoice;

  bool get isAiConfigured => switch (aiProvider) {
    AiProvider.disabled => false,
    AiProvider.ollama => true,
    _ => aiApiKey.trim().isNotEmpty,
  };

  static String _or(String value, String fallback) {
    final v = value.trim();
    return v.isNotEmpty ? v : fallback;
  }

  String get effectiveTtsBaseUrl =>
      _or(ttsApiBaseUrl, 'https://api.openai.com/v1');
  String get effectiveTtsApiKey =>
      _or(ttsApiKey, aiProvider == AiProvider.openai ? aiApiKey.trim() : '');
  String get effectiveTtsModel => _or(ttsModel, 'tts-1');
  String get effectiveTtsVoice => _or(ttsVoice, 'nova');
  String get effectiveBaseUrl => _or(aiBaseUrl, aiProvider.defaultBaseUrl);
  String get effectiveModel => _or(aiModel, aiProvider.defaultModel);

  /// Local OpenAI-compatible TTS servers (Kokoro, ChatTTS, CosyVoice on this
  /// machine or the LAN) need no key.
  bool get isNeuralTtsConfigured {
    if (speechMode != SpeechMode.neural) return false;
    final base = effectiveTtsBaseUrl.toLowerCase();
    return ['127.0.0.1', 'localhost', '192.168.'].any(base.contains) ||
        effectiveTtsApiKey.isNotEmpty;
  }

  /// Android packages to watch: those of enabled sources plus custom ones.
  Set<String> get activeAndroidPackages => {
    for (final s in enabledSources) ...s.androidPackages,
    for (final pkg in customAndroidPackages)
      if (pkg.trim().isNotEmpty) pkg.trim(),
  };

  AppSettings copyWith({
    String? languageCode,
    String? themeMode,
    Set<MessageSource>? enabledSources,
    List<String>? customAndroidPackages,
    bool? watchWindowsNotifications,
    bool? watchDesktopChatWindows,
    bool? watchClipboardSmart,
    bool? startWithWindows,
    bool? minimizeToTrayOnClose,
    int? emailPollIntervalMinutes,
    int? messageRetentionDays,
    AiProvider? aiProvider,
    String? aiApiKey,
    String? aiBaseUrl,
    String? aiModel,
    List<String>? vipContacts,
    List<String>? boostKeywords,
    List<String>? muteKeywords,
    int? callThresholdScore,
    int? noticeThresholdScore,
    int? defaultLeadMinutes,
    AlarmSoundMode? alarmSoundMode,
    bool? enableVoiceReadout,
    int? defaultSnoozeMinutes,
    SpeechMode? speechMode,
    String? ttsApiBaseUrl,
    String? ttsApiKey,
    String? ttsModel,
    String? ttsVoice,
    bool? lanSyncServerEnabled,
    int? lanSyncPort,
    String? lanSyncToken,
    bool? lanSyncPushEnabled,
    String? lanSyncTargetHost,
    int? lanSyncTargetPort,
    bool? autoCheckUpdates,
    UpdateChannel? updateChannel,
  }) => AppSettings(
    languageCode: languageCode ?? this.languageCode,
    themeMode: themeMode ?? this.themeMode,
    enabledSources: enabledSources ?? this.enabledSources,
    customAndroidPackages: customAndroidPackages ?? this.customAndroidPackages,
    watchWindowsNotifications:
        watchWindowsNotifications ?? this.watchWindowsNotifications,
    watchDesktopChatWindows:
        watchDesktopChatWindows ?? this.watchDesktopChatWindows,
    watchClipboardSmart: watchClipboardSmart ?? this.watchClipboardSmart,
    startWithWindows: startWithWindows ?? this.startWithWindows,
    minimizeToTrayOnClose: minimizeToTrayOnClose ?? this.minimizeToTrayOnClose,
    emailPollIntervalMinutes:
        emailPollIntervalMinutes ?? this.emailPollIntervalMinutes,
    messageRetentionDays: messageRetentionDays ?? this.messageRetentionDays,
    aiProvider: aiProvider ?? this.aiProvider,
    aiApiKey: aiApiKey ?? this.aiApiKey,
    aiBaseUrl: aiBaseUrl ?? this.aiBaseUrl,
    aiModel: aiModel ?? this.aiModel,
    vipContacts: vipContacts ?? this.vipContacts,
    boostKeywords: boostKeywords ?? this.boostKeywords,
    muteKeywords: muteKeywords ?? this.muteKeywords,
    callThresholdScore: callThresholdScore ?? this.callThresholdScore,
    noticeThresholdScore: noticeThresholdScore ?? this.noticeThresholdScore,
    defaultLeadMinutes: defaultLeadMinutes ?? this.defaultLeadMinutes,
    alarmSoundMode: alarmSoundMode ?? this.alarmSoundMode,
    enableVoiceReadout: enableVoiceReadout ?? this.enableVoiceReadout,
    defaultSnoozeMinutes: defaultSnoozeMinutes ?? this.defaultSnoozeMinutes,
    speechMode: speechMode ?? this.speechMode,
    ttsApiBaseUrl: ttsApiBaseUrl ?? this.ttsApiBaseUrl,
    ttsApiKey: ttsApiKey ?? this.ttsApiKey,
    ttsModel: ttsModel ?? this.ttsModel,
    ttsVoice: ttsVoice ?? this.ttsVoice,
    lanSyncServerEnabled: lanSyncServerEnabled ?? this.lanSyncServerEnabled,
    lanSyncPort: lanSyncPort ?? this.lanSyncPort,
    lanSyncToken: lanSyncToken ?? this.lanSyncToken,
    lanSyncPushEnabled: lanSyncPushEnabled ?? this.lanSyncPushEnabled,
    lanSyncTargetHost: lanSyncTargetHost ?? this.lanSyncTargetHost,
    lanSyncTargetPort: lanSyncTargetPort ?? this.lanSyncTargetPort,
    autoCheckUpdates: autoCheckUpdates ?? this.autoCheckUpdates,
    updateChannel: updateChannel ?? this.updateChannel,
  );

  Map<String, dynamic> toJson() => {
    'languageCode': languageCode,
    'themeMode': themeMode,
    'enabledSources': [for (final s in enabledSources) s.id],
    'customAndroidPackages': customAndroidPackages,
    'watchWindowsNotifications': watchWindowsNotifications,
    'watchDesktopChatWindows': watchDesktopChatWindows,
    'watchClipboardSmart': watchClipboardSmart,
    'startWithWindows': startWithWindows,
    'minimizeToTrayOnClose': minimizeToTrayOnClose,
    'emailPollIntervalMinutes': emailPollIntervalMinutes,
    'messageRetentionDays': messageRetentionDays,
    'aiProvider': aiProvider.name,
    'aiApiKey': aiApiKey,
    'aiBaseUrl': aiBaseUrl,
    'aiModel': aiModel,
    'vipContacts': vipContacts,
    'boostKeywords': boostKeywords,
    'muteKeywords': muteKeywords,
    'callThresholdScore': callThresholdScore,
    'noticeThresholdScore': noticeThresholdScore,
    'defaultLeadMinutes': defaultLeadMinutes,
    'alarmSoundMode': alarmSoundMode.name,
    'enableVoiceReadout': enableVoiceReadout,
    // Kept for older app versions, which read vibration from here.
    'enableVibration': effectiveVibrate,
    'defaultSnoozeMinutes': defaultSnoozeMinutes,
    'speechMode': speechMode.name,
    'ttsApiBaseUrl': ttsApiBaseUrl,
    'ttsApiKey': ttsApiKey,
    'ttsModel': ttsModel,
    'ttsVoice': ttsVoice,
    'lanSyncServerEnabled': lanSyncServerEnabled,
    'lanSyncPort': lanSyncPort,
    'lanSyncToken': lanSyncToken,
    'lanSyncPushEnabled': lanSyncPushEnabled,
    'lanSyncTargetHost': lanSyncTargetHost,
    'lanSyncTargetPort': lanSyncTargetPort,
    'autoCheckUpdates': autoCheckUpdates,
    'updateChannel': updateChannel.name,
  };

  String encode() => jsonEncode(toJson());

  /// Reads saved settings; anything missing or malformed takes its default.
  factory AppSettings.decode(String? raw) {
    const d = AppSettings();
    if (raw == null || raw.trim().isEmpty) return d;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      T get<T>(String key, T fallback) => map[key] as T? ?? fallback;
      int n(String key, int fallback) =>
          (map[key] as num?)?.toInt() ?? fallback;
      List<String> list(String key) =>
          (map[key] as List?)?.cast<String>() ?? const [];
      final sources = (map['enabledSources'] as List?)?.cast<String>();
      return AppSettings(
        languageCode: get('languageCode', d.languageCode),
        themeMode: get('themeMode', d.themeMode),
        enabledSources:
            sources?.map(MessageSource.fromId).toSet() ?? d.enabledSources,
        customAndroidPackages: list('customAndroidPackages'),
        watchWindowsNotifications: get(
          'watchWindowsNotifications',
          d.watchWindowsNotifications,
        ),
        watchDesktopChatWindows: get(
          'watchDesktopChatWindows',
          d.watchDesktopChatWindows,
        ),
        watchClipboardSmart: get('watchClipboardSmart', d.watchClipboardSmart),
        startWithWindows: get('startWithWindows', d.startWithWindows),
        minimizeToTrayOnClose: get(
          'minimizeToTrayOnClose',
          d.minimizeToTrayOnClose,
        ),
        emailPollIntervalMinutes: n(
          'emailPollIntervalMinutes',
          d.emailPollIntervalMinutes,
        ),
        messageRetentionDays: n('messageRetentionDays', d.messageRetentionDays),
        aiProvider: AiProvider.fromId(map['aiProvider'] as String?),
        aiApiKey: get('aiApiKey', d.aiApiKey),
        aiBaseUrl: get('aiBaseUrl', d.aiBaseUrl),
        aiModel: get('aiModel', d.aiModel),
        vipContacts: list('vipContacts'),
        boostKeywords: list('boostKeywords'),
        muteKeywords: list('muteKeywords'),
        callThresholdScore: n('callThresholdScore', d.callThresholdScore),
        noticeThresholdScore: n('noticeThresholdScore', d.noticeThresholdScore),
        defaultLeadMinutes: n('defaultLeadMinutes', d.defaultLeadMinutes),
        alarmSoundMode: AlarmSoundMode.fromId(map['alarmSoundMode'] as String?),
        enableVoiceReadout: get('enableVoiceReadout', d.enableVoiceReadout),
        defaultSnoozeMinutes: n('defaultSnoozeMinutes', d.defaultSnoozeMinutes),
        speechMode: SpeechMode.fromId(map['speechMode'] as String?),
        ttsApiBaseUrl: get('ttsApiBaseUrl', d.ttsApiBaseUrl),
        ttsApiKey: get('ttsApiKey', d.ttsApiKey),
        ttsModel: get('ttsModel', d.ttsModel),
        ttsVoice: get('ttsVoice', d.ttsVoice),
        lanSyncServerEnabled: get(
          'lanSyncServerEnabled',
          d.lanSyncServerEnabled,
        ),
        lanSyncPort: n('lanSyncPort', d.lanSyncPort),
        lanSyncToken: get('lanSyncToken', d.lanSyncToken),
        lanSyncPushEnabled: get('lanSyncPushEnabled', d.lanSyncPushEnabled),
        lanSyncTargetHost: get('lanSyncTargetHost', d.lanSyncTargetHost),
        lanSyncTargetPort: n('lanSyncTargetPort', d.lanSyncTargetPort),
        autoCheckUpdates: get('autoCheckUpdates', d.autoCheckUpdates),
        updateChannel: UpdateChannel.fromId(map['updateChannel'] as String?),
      );
    } catch (_) {
      return const AppSettings();
    }
  }
}
