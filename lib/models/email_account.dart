/// Preset configurations for common email providers supporting IMAP over TLS.
class EmailProviderPreset {
  final String id;
  final String name;
  final String host;
  final int port;
  final String helpEn;
  final String helpZh;

  const EmailProviderPreset({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.helpEn,
    required this.helpZh,
  });

  static const List<EmailProviderPreset> presets = [
    EmailProviderPreset(
      id: 'gmail',
      name: 'Gmail (Google)',
      host: 'imap.gmail.com',
      port: 993,
      helpEn: 'Enable 2-Step Verification in Google Account -> Security -> App Passwords, generate a 16-character App Password, and paste it below.',
      helpZh: '请在 Google 账号 -> 安全性中开启“两步验证”，然后生成 16 位“应用专用密码（App Password）”并填在下方密码栏。',
    ),
    EmailProviderPreset(
      id: 'outlook',
      name: 'Outlook / Hotmail',
      host: 'outlook.office365.com',
      port: 993,
      helpEn: 'Use your Microsoft email address and an App Password (with IMAP enabled in Outlook web settings).',
      helpZh: '请使用 Microsoft 邮箱地址和应用专用密码（确保 Outlook 网页版设置已开启 IMAP）。',
    ),
    EmailProviderPreset(
      id: 'qqmail',
      name: 'QQ Mail (QQ邮箱)',
      host: 'imap.qq.com',
      port: 993,
      helpEn: 'In QQ Mail Web -> Settings -> Account -> Enable IMAP/SMTP and copy the 16-character Authorization Code.',
      helpZh: '在 QQ 邮箱网页版 -> 设置 -> 账户中开启 IMAP/SMTP 服务，并填入生成的 16 位授权码。',
    ),
    EmailProviderPreset(
      id: '163',
      name: '163 Mail (网易邮箱)',
      host: 'imap.163.com',
      port: 993,
      helpEn: 'In 163 Mail Settings -> POP3/SMTP/IMAP -> Enable IMAP and use the generated Authorization Password.',
      helpZh: '在网易邮箱设置 -> POP3/SMTP/IMAP 中开启 IMAP 服务，并使用授权密码登录。',
    ),
    EmailProviderPreset(
      id: 'icloud',
      name: 'iCloud Mail',
      host: 'imap.mail.me.com',
      port: 993,
      helpEn: 'Generate an App-Specific Password at appleid.apple.com -> Sign-In and Security.',
      helpZh: '请在 appleid.apple.com -> 登录与安全性中生成“App 专用密码”。',
    ),
    EmailProviderPreset(
      id: 'custom',
      name: 'Custom IMAP',
      host: '',
      port: 993,
      helpEn: 'Enter any IMAP over TLS (port 993) server host and credentials.',
      helpZh: '输入任意支持 TLS（默认 993 端口）的 IMAP 服务器地址与账号密码。',
    ),
  ];
}

/// Configured email account monitored via direct TLS IMAP.
class EmailAccount {
  final String id;
  final String providerId;
  final String displayName;
  final String email;
  final String password; // App password / authorization code
  final String imapHost;
  final int imapPort;
  final bool enabled;
  final int lastSeenUid;
  final DateTime? lastCheckedAt;
  final String lastStatus;

  const EmailAccount({
    required this.id,
    required this.providerId,
    required this.displayName,
    required this.email,
    required this.password,
    required this.imapHost,
    this.imapPort = 993,
    this.enabled = true,
    this.lastSeenUid = 0,
    this.lastCheckedAt,
    this.lastStatus = '',
  });

  EmailAccount copyWith({
    String? id,
    String? providerId,
    String? displayName,
    String? email,
    String? password,
    String? imapHost,
    int? imapPort,
    bool? enabled,
    int? lastSeenUid,
    DateTime? lastCheckedAt,
    String? lastStatus,
  }) {
    return EmailAccount(
      id: id ?? this.id,
      providerId: providerId ?? this.providerId,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      password: password ?? this.password,
      imapHost: imapHost ?? this.imapHost,
      imapPort: imapPort ?? this.imapPort,
      enabled: enabled ?? this.enabled,
      lastSeenUid: lastSeenUid ?? this.lastSeenUid,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      lastStatus: lastStatus ?? this.lastStatus,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'provider_id': providerId,
    'display_name': displayName,
    'email': email,
    'password': password,
    'imap_host': imapHost,
    'imap_port': imapPort,
    'enabled': enabled ? 1 : 0,
    'last_seen_uid': lastSeenUid,
    'last_checked_at': lastCheckedAt?.millisecondsSinceEpoch,
    'last_status': lastStatus,
  };

  factory EmailAccount.fromMap(Map<String, dynamic> map) {
    final checkedMs = (map['last_checked_at'] as num?)?.toInt();
    return EmailAccount(
      id: map['id'] as String,
      providerId: map['provider_id'] as String? ?? 'gmail',
      displayName: map['display_name'] as String? ?? '',
      email: map['email'] as String? ?? '',
      password: map['password'] as String? ?? '',
      imapHost: map['imap_host'] as String? ?? 'imap.gmail.com',
      imapPort: (map['imap_port'] as num?)?.toInt() ?? 993,
      enabled: ((map['enabled'] as num?)?.toInt() ?? 1) == 1,
      lastSeenUid: (map['last_seen_uid'] as num?)?.toInt() ?? 0,
      lastCheckedAt: checkedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(checkedMs)
          : null,
      lastStatus: map['last_status'] as String? ?? '',
    );
  }
}
