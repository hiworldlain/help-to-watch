import 'package:material_ui/material_ui.dart';

/// Supported messaging and email platforms monitored by Help to Watch.
enum MessageSource {
  wechat,
  qq,
  whatsapp,
  instagram,
  facebook,
  email,
  manual,
  other;

  String get id => name;

  static MessageSource fromId(String? value) {
    if (value == null) return MessageSource.other;
    for (final s in MessageSource.values) {
      if (s.name == value.toLowerCase()) return s;
    }
    return MessageSource.other;
  }

  /// Identifies the source from an Android package name or Windows AUMID / window title.
  static MessageSource detectFromPlatformId(String identifier) {
    final lower = identifier.toLowerCase();
    if (lower.contains('tencent.mm') ||
        lower.contains('tencent.wework') ||
        lower.contains('wechat') ||
        lower.contains('weixin') ||
        lower.contains('微信')) {
      return MessageSource.wechat;
    }
    if (lower.contains('tencent.mobileqq') ||
        lower.contains('tencent.tim') ||
        lower.contains('tencent.qqlite') ||
        lower.contains('tencent.qq') ||
        lower == 'qq' ||
        lower.startsWith('qq ') ||
        lower.contains('qq.exe') ||
        lower.contains('txguifoundation')) {
      return MessageSource.qq;
    }
    if (lower.contains('whatsapp')) {
      return MessageSource.whatsapp;
    }
    if (lower.contains('instagram')) {
      return MessageSource.instagram;
    }
    if (lower.contains('facebook') ||
        lower.contains('messenger') ||
        lower.contains('com.facebook.orca') ||
        lower.contains('com.facebook.katana')) {
      return MessageSource.facebook;
    }
    if (lower.contains('gmail') ||
        lower.contains('google.android.gm') ||
        lower.contains('outlook') ||
        lower.contains('mail') ||
        lower.contains('thunderbird') ||
        lower.contains('imap') ||
        lower.contains('foxmail')) {
      return MessageSource.email;
    }
    return MessageSource.other;
  }

  Color get brandColor {
    switch (this) {
      case MessageSource.wechat:
        return const Color(0xFF07C160);
      case MessageSource.qq:
        return const Color(0xFF12B7F5);
      case MessageSource.whatsapp:
        return const Color(0xFF25D366);
      case MessageSource.instagram:
        return const Color(0xFFE1306C);
      case MessageSource.facebook:
        return const Color(0xFF1877F2);
      case MessageSource.email:
        return const Color(0xFFEA4335);
      case MessageSource.manual:
        return const Color(0xFF6366F1);
      case MessageSource.other:
        return const Color(0xFF64748B);
    }
  }

  IconData get icon {
    switch (this) {
      case MessageSource.wechat:
        return Icons.chat_bubble_rounded;
      case MessageSource.qq:
        return Icons.forum_rounded;
      case MessageSource.whatsapp:
        return Icons.call_rounded;
      case MessageSource.instagram:
        return Icons.camera_alt_rounded;
      case MessageSource.facebook:
        return Icons.public_rounded;
      case MessageSource.email:
        return Icons.mail_rounded;
      case MessageSource.manual:
        return Icons.edit_note_rounded;
      case MessageSource.other:
        return Icons.notifications_active_rounded;
    }
  }

  String label({bool zh = false}) {
    switch (this) {
      case MessageSource.wechat:
        return zh ? '微信 WeChat' : 'WeChat';
      case MessageSource.qq:
        return 'QQ';
      case MessageSource.whatsapp:
        return 'WhatsApp';
      case MessageSource.instagram:
        return 'Instagram';
      case MessageSource.facebook:
        return zh ? 'Facebook / Messenger' : 'Facebook';
      case MessageSource.email:
        return zh ? '邮件 Email' : 'Email';
      case MessageSource.manual:
        return zh ? '手动添加' : 'Manual';
      case MessageSource.other:
        return zh ? '其他通知' : 'Other';
    }
  }

  /// Default Android package names associated with each monitored platform.
  List<String> get androidPackages {
    switch (this) {
      case MessageSource.wechat:
        return ['com.tencent.mm', 'com.tencent.wework'];
      case MessageSource.qq:
        return [
          'com.tencent.mobileqq',
          'com.tencent.tim',
          'com.tencent.qqlite',
        ];
      case MessageSource.whatsapp:
        return ['com.whatsapp', 'com.whatsapp.w4b'];
      case MessageSource.instagram:
        return ['com.instagram.android'];
      case MessageSource.facebook:
        return [
          'com.facebook.katana',
          'com.facebook.orca',
          'com.facebook.mlite',
          'com.facebook.lite',
        ];
      case MessageSource.email:
        return [
          'com.google.android.gm',
          'com.microsoft.office.outlook',
          'com.tencent.androidqqmail',
          'com.netease.mail',
          'com.netease.mobimail',
          'com.android.email',
          'com.huawei.email',
          'com.samsung.android.email.provider',
        ];
      case MessageSource.manual:
      case MessageSource.other:
        return const [];
    }
  }

  static List<MessageSource> get monitorableSources => const [
    MessageSource.wechat,
    MessageSource.qq,
    MessageSource.whatsapp,
    MessageSource.instagram,
    MessageSource.facebook,
    MessageSource.email,
  ];
}
