import 'package:material_ui/material_ui.dart';

/// The messaging and email platforms Help to Watch can monitor.
enum MessageSource {
  wechat(Color(0xFF07C160), Icons.chat_bubble_rounded, 'WeChat', '微信 WeChat', [
    'com.tencent.mm',
    'com.tencent.wework',
  ]),
  qq(Color(0xFF12B7F5), Icons.forum_rounded, 'QQ', 'QQ', [
    'com.tencent.mobileqq',
    'com.tencent.tim',
    'com.tencent.qqlite',
  ]),
  whatsapp(Color(0xFF25D366), Icons.call_rounded, 'WhatsApp', 'WhatsApp', [
    'com.whatsapp',
    'com.whatsapp.w4b',
  ]),
  instagram(
    Color(0xFFE1306C),
    Icons.camera_alt_rounded,
    'Instagram',
    'Instagram',
    ['com.instagram.android'],
  ),
  facebook(
    Color(0xFF1877F2),
    Icons.public_rounded,
    'Facebook',
    'Facebook / Messenger',
    [
      'com.facebook.katana',
      'com.facebook.orca',
      'com.facebook.mlite',
      'com.facebook.lite',
    ],
  ),
  email(Color(0xFFEA4335), Icons.mail_rounded, 'Email', '邮件 Email', [
    'com.google.android.gm',
    'com.microsoft.office.outlook',
    'com.tencent.androidqqmail',
    'com.netease.mail',
    'com.netease.mobimail',
    'com.android.email',
    'com.huawei.email',
    'com.samsung.android.email.provider',
  ]),
  manual(Color(0xFF6366F1), Icons.edit_note_rounded, 'Manual', '手动添加', []),
  other(
    Color(0xFF64748B),
    Icons.notifications_active_rounded,
    'Other',
    '其他通知',
    [],
  );

  final Color brandColor;
  final IconData icon;
  final String _labelEn;
  final String _labelZh;

  /// Default Android package names for this platform.
  final List<String> androidPackages;

  const MessageSource(
    this.brandColor,
    this.icon,
    this._labelEn,
    this._labelZh,
    this.androidPackages,
  );

  String get id => name;

  String label({bool zh = false}) => zh ? _labelZh : _labelEn;

  static MessageSource fromId(String? value) =>
      values.where((s) => s.name == value?.toLowerCase()).firstOrNull ?? other;

  /// Platform keywords, checked in this order, that identify each source in
  /// an Android package name, a Windows AUMID or a window title.
  static const _keywords = {
    wechat: ['tencent.mm', 'tencent.wework', 'wechat', 'weixin', '微信'],
    qq: [
      'tencent.mobileqq',
      'tencent.tim',
      'tencent.qqlite',
      'tencent.qq',
      'qq.exe',
      'txguifoundation',
    ],
    whatsapp: ['whatsapp'],
    instagram: ['instagram'],
    facebook: ['facebook', 'messenger'],
    email: [
      'gmail',
      'google.android.gm',
      'outlook',
      'mail',
      'thunderbird',
      'imap',
      'foxmail',
    ],
  };

  /// Identifies the source from an Android package name or Windows AUMID /
  /// window title.
  static MessageSource detectFromPlatformId(String identifier) {
    final lower = identifier.toLowerCase();
    for (final MapEntry(:key, value: words) in _keywords.entries) {
      if (words.any(lower.contains)) return key;
      if (key == qq && (lower == 'qq' || lower.startsWith('qq '))) return qq;
    }
    return other;
  }

  static List<MessageSource> get monitorableSources => const [
    wechat,
    qq,
    whatsapp,
    instagram,
    facebook,
    email,
  ];
}
