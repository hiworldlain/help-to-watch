import 'dart:convert';
import 'message_source.dart';

/// Optional LLM provider for hybrid message understanding.
enum AiProvider {
  disabled,
  openai,
  gemini,
  deepseek,
  ollama,
  custom;

  static AiProvider fromId(String? id) {
    for (final v in AiProvider.values) {
      if (v.name == id?.toLowerCase()) return v;
    }
    return AiProvider.disabled;
  }

  String get defaultBaseUrl {
    switch (this) {
      case AiProvider.disabled:
        return '';
      case AiProvider.openai:
        return 'https://api.openai.com/v1';
      case AiProvider.gemini:
        return 'https://generativelanguage.googleapis.com/v1beta';
      case AiProvider.deepseek:
        return 'https://api.deepseek.com/v1';
      case AiProvider.ollama:
        return 'http://127.0.0.1:11434/v1';
      case AiProvider.custom:
        return 'https://api.openai.com/v1';
    }
  }

  String get defaultModel {
    switch (this) {
      case AiProvider.disabled:
        return '';
      case AiProvider.openai:
        return 'gpt-4o-mini';
      case AiProvider.gemini:
        return 'gemini-2.5-flash';
      case AiProvider.deepseek:
        return 'deepseek-chat';
      case AiProvider.ollama:
        return 'qwen2.5:7b';
      case AiProvider.custom:
        return 'gpt-4o-mini';
    }
  }
}

/// Voice readout synthesis engine mode.
enum SpeechMode {
  system, // Built-in offline OS TTS (Windows OneCore/SAPI + Android TextToSpeech on USAGE_ALARM)
  neural; // Optional Neural TTS API (OpenAI / compatible /v1/audio/speech) with auto-fallback to system

  static SpeechMode fromId(String? id) {
    if (id?.toLowerCase() == 'neural') return SpeechMode.neural;
    return SpeechMode.system;
  }
}

/// Call-Style Alarm audio & vibration behavior mode.
enum AlarmSoundMode {
  ringAndVibrate, // Ringtone + Vibration
  vibrateOnly,    // Vibration only (no ringtone)
  ringOnly,       // Ringtone only (no vibration)
  off;            // Silent / Off (visual full-screen alert only, no ring, no vibrate, no auto-voice)

  static AlarmSoundMode fromId(String? id) {
    for (final m in AlarmSoundMode.values) {
      if (m.name == id) return m;
    }
    return AlarmSoundMode.ringAndVibrate;
  }

  bool get playsRingtone =>
      this == AlarmSoundMode.ringAndVibrate || this == AlarmSoundMode.ringOnly;

  bool get vibrates =>
      this == AlarmSoundMode.ringAndVibrate ||
      this == AlarmSoundMode.vibrateOnly;

  bool get allowsAutoVoice => this != AlarmSoundMode.off;
}

/// Update channel for GitHub sync.
enum UpdateChannel {
  stable, // Standard release tracking `main` branch & official stable Releases
  beta;   // Beta/Test channel tracking latest pre-release or newest `release/v*` test build

  static UpdateChannel fromId(String? id) {
    if (id?.toLowerCase() == 'beta') return UpdateChannel.beta;
    return UpdateChannel.stable;
  }
}

/// Complete application configuration persisted locally.
class AppSettings {
  final String languageCode; // 'en' or 'zh'
  final String themeMode;    // 'system', 'light', 'dark'

  // Monitored sources
  final Set<MessageSource> enabledSources;
  final List<String> customAndroidPackages;

  // Windows specific watchers
  final bool watchWindowsNotifications;
  final bool watchDesktopChatWindows;
  final bool watchClipboardSmart;
  final bool startWithWindows;
  final bool minimizeToTrayOnClose;

  // Email polling
  final int emailPollIntervalMinutes;

  /// Captured messages older than this are deleted automatically (unless
  /// linked to a reminder). 0 keeps them forever.
  final int messageRetentionDays;

  // Hybrid Analyzer
  final AiProvider aiProvider;
  final String aiApiKey;
  final String aiBaseUrl;
  final String aiModel;
  final List<String> vipContacts;
  final List<String> boostKeywords;
  final List<String> muteKeywords;
  final int callThresholdScore;   // >= triggers Call-Style Alarm (default 70)
  final int noticeThresholdScore; // >= triggers Standard Notice (default 40)
  final int defaultLeadMinutes;   // remind X minutes before eventTime (default 10)

  // Call-Style Alarm & Voice
  final AlarmSoundMode alarmSoundMode;
  final bool enableVoiceReadout;
  final bool enableVibration;
  final int defaultSnoozeMinutes;
  final SpeechMode speechMode;
  final String ttsApiBaseUrl;
  final String ttsApiKey;
  final String ttsModel;
  final String ttsVoice;

  // Local Wi-Fi (LAN) Sync between Android & Windows
  final bool lanSyncServerEnabled; // Usually enabled on Windows PC
  final int lanSyncPort;
  final String lanSyncToken;
  final bool lanSyncPushEnabled;   // Usually enabled on Android to forward to PC
  final String lanSyncTargetHost;  // e.g. '192.168.1.100'
  final int lanSyncTargetPort;

  // GitHub auto-update checking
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
    this.enableVibration = true,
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

  bool get isAiConfigured {
    if (aiProvider == AiProvider.disabled) return false;
    if (aiProvider == AiProvider.ollama) return true;
    return aiApiKey.trim().isNotEmpty;
  }

  String get effectiveTtsBaseUrl =>
      ttsApiBaseUrl.trim().isNotEmpty ? ttsApiBaseUrl.trim() : 'https://api.openai.com/v1';

  String get effectiveTtsApiKey =>
      ttsApiKey.trim().isNotEmpty
          ? ttsApiKey.trim()
          : (aiProvider == AiProvider.openai ? aiApiKey.trim() : '');

  String get effectiveTtsModel =>
      ttsModel.trim().isNotEmpty ? ttsModel.trim() : 'tts-1';

  String get effectiveTtsVoice =>
      ttsVoice.trim().isNotEmpty ? ttsVoice.trim() : 'nova';

  bool get isNeuralTtsConfigured {
    if (speechMode != SpeechMode.neural) return false;
    final base = effectiveTtsBaseUrl.toLowerCase();
    // Local OpenAI-compatible neural TTS servers (e.g. Kokoro/ChatTTS/CosyVoice on localhost/LAN) need no key
    if (base.contains('127.0.0.1') || base.contains('localhost') || base.contains('192.168.')) {
      return true;
    }
    return effectiveTtsApiKey.isNotEmpty;
  }

  String get effectiveBaseUrl =>
      aiBaseUrl.trim().isNotEmpty ? aiBaseUrl.trim() : aiProvider.defaultBaseUrl;

  String get effectiveModel =>
      aiModel.trim().isNotEmpty ? aiModel.trim() : aiProvider.defaultModel;

  /// All Android package names currently watched based on enabled sources + custom packages.
  Set<String> get activeAndroidPackages {
    final result = <String>{};
    for (final s in enabledSources) {
      result.addAll(s.androidPackages);
    }
    for (final pkg in customAndroidPackages) {
      final clean = pkg.trim();
      if (clean.isNotEmpty) result.add(clean);
    }
    return result;
  }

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
    bool? enableVibration,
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
  }) {
    final nextMode = alarmSoundMode ?? this.alarmSoundMode;
    return AppSettings(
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
      minimizeToTrayOnClose:
          minimizeToTrayOnClose ?? this.minimizeToTrayOnClose,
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
      alarmSoundMode: nextMode,
      enableVoiceReadout: enableVoiceReadout ?? this.enableVoiceReadout,
      enableVibration: enableVibration ??
          (alarmSoundMode != null ? nextMode.vibrates : this.enableVibration),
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
  }

  Map<String, dynamic> toJson() => {
    'languageCode': languageCode,
    'themeMode': themeMode,
    'enabledSources': enabledSources.map((e) => e.id).toList(),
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

  factory AppSettings.decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const AppSettings();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final sourcesRaw = (map['enabledSources'] as List?)?.cast<String>();
      final legacyVibrate = map['enableVibration'] as bool? ?? true;
      final parsedMode = map.containsKey('alarmSoundMode')
          ? AlarmSoundMode.fromId(map['alarmSoundMode'] as String?)
          : (legacyVibrate
              ? AlarmSoundMode.ringAndVibrate
              : AlarmSoundMode.ringOnly);
      return AppSettings(
        languageCode: map['languageCode'] as String? ?? 'en',
        themeMode: map['themeMode'] as String? ?? 'dark',
        enabledSources: sourcesRaw != null
            ? sourcesRaw.map(MessageSource.fromId).toSet()
            : const AppSettings().enabledSources,
        customAndroidPackages:
            (map['customAndroidPackages'] as List?)?.cast<String>() ?? const [],
        watchWindowsNotifications:
            map['watchWindowsNotifications'] as bool? ?? true,
        watchDesktopChatWindows:
            map['watchDesktopChatWindows'] as bool? ?? true,
        watchClipboardSmart: map['watchClipboardSmart'] as bool? ?? false,
        startWithWindows: map['startWithWindows'] as bool? ?? false,
        minimizeToTrayOnClose: map['minimizeToTrayOnClose'] as bool? ?? true,
        emailPollIntervalMinutes:
            (map['emailPollIntervalMinutes'] as num?)?.toInt() ?? 3,
        messageRetentionDays:
            (map['messageRetentionDays'] as num?)?.toInt() ?? 90,
        aiProvider: AiProvider.fromId(map['aiProvider'] as String?),
        aiApiKey: map['aiApiKey'] as String? ?? '',
        aiBaseUrl: map['aiBaseUrl'] as String? ?? '',
        aiModel: map['aiModel'] as String? ?? '',
        vipContacts: (map['vipContacts'] as List?)?.cast<String>() ?? const [],
        boostKeywords:
            (map['boostKeywords'] as List?)?.cast<String>() ?? const [],
        muteKeywords:
            (map['muteKeywords'] as List?)?.cast<String>() ?? const [],
        callThresholdScore:
            (map['callThresholdScore'] as num?)?.toInt() ?? 70,
        noticeThresholdScore:
            (map['noticeThresholdScore'] as num?)?.toInt() ?? 40,
        defaultLeadMinutes:
            (map['defaultLeadMinutes'] as num?)?.toInt() ?? 10,
        alarmSoundMode: parsedMode,
        enableVoiceReadout: map['enableVoiceReadout'] as bool? ?? true,
        enableVibration: parsedMode.vibrates,
        defaultSnoozeMinutes:
            (map['defaultSnoozeMinutes'] as num?)?.toInt() ?? 5,
        speechMode: SpeechMode.fromId(map['speechMode'] as String?),
        ttsApiBaseUrl:
            map['ttsApiBaseUrl'] as String? ?? 'https://api.openai.com/v1',
        ttsApiKey: map['ttsApiKey'] as String? ?? '',
        ttsModel: map['ttsModel'] as String? ?? 'tts-1',
        ttsVoice: map['ttsVoice'] as String? ?? 'nova',
        lanSyncServerEnabled: map['lanSyncServerEnabled'] as bool? ?? false,
        lanSyncPort: (map['lanSyncPort'] as num?)?.toInt() ?? 58721,
        lanSyncToken: map['lanSyncToken'] as String? ?? '',
        lanSyncPushEnabled: map['lanSyncPushEnabled'] as bool? ?? false,
        lanSyncTargetHost: map['lanSyncTargetHost'] as String? ?? '',
        lanSyncTargetPort:
            (map['lanSyncTargetPort'] as num?)?.toInt() ?? 58721,
        autoCheckUpdates: map['autoCheckUpdates'] as bool? ?? true,
        updateChannel: UpdateChannel.fromId(map['updateChannel'] as String?),
      );
    } catch (_) {
      return const AppSettings();
    }
  }
}
