import 'package:flutter_test/flutter_test.dart';
import 'package:help_to_watch/models/app_settings.dart';
import 'package:help_to_watch/models/message_source.dart';
import 'package:help_to_watch/models/reminder_task.dart';
import 'package:help_to_watch/services/local_nlp_parser.dart';

void main() {
  final parser = LocalNlpParser();
  final refNow = DateTime(2026, 12, 10, 10, 0); // Thursday, Dec 10, 2026 10:00
  const defaultSettings = AppSettings(languageCode: 'en');
  const zhSettings = AppSettings(languageCode: 'zh');

  group('LocalNlpParser - Bilingual Date/Time Extraction', () {
    test('parses Chinese tomorrow afternoon with half hour (明天下午三点半)', () {
      final dt = parser.extractDateTime('大家明天下午三点半开产品评审会', refNow);
      expect(dt, DateTime(2026, 12, 11, 15, 30));
    });

    test('parses Chinese relative offset (半小时后 / 2小时后 / 15分钟后)', () {
      expect(
        parser.extractDateTime('半小时后记得提交报告', refNow),
        DateTime(2026, 12, 10, 10, 30),
      );
      expect(
        parser.extractDateTime('两小时后登机', refNow),
        DateTime(2026, 12, 10, 12, 0),
      );
      expect(
        parser.extractDateTime('15分钟后电话联系', refNow),
        DateTime(2026, 12, 10, 10, 15),
      );
    });

    test('parses Chinese explicit month/day + evening clock (12月15日晚上8点15分)', () {
      final dt = parser.extractDateTime('12月15日晚上8点15分面试', refNow);
      expect(dt, DateTime(2026, 12, 15, 20, 15));
    });

    test('parses Chinese next weekday (下周一上午9点)', () {
      // Dec 10, 2026 is Thursday -> next Monday is Dec 14, 2026
      final dt = parser.extractDateTime('下周一上午9点汇报工作', refNow);
      expect(dt, DateTime(2026, 12, 14, 9, 0));
    });

    test('parses English relative offset (in 2 hours / in 45 minutes)', () {
      expect(
        parser.extractDateTime('Flight boarding starts in 2 hours at Gate B14', refNow),
        DateTime(2026, 12, 10, 12, 0),
      );
      expect(
        parser.extractDateTime('Call me in 45 minutes', refNow),
        DateTime(2026, 12, 10, 10, 45),
      );
    });

    test('parses English tomorrow + 12-hour clock (tomorrow at 2:30pm)', () {
      final dt = parser.extractDateTime(
        'Please submit the signed contract by tomorrow at 2:30pm',
        refNow,
      );
      expect(dt, DateTime(2026, 12, 11, 14, 30));
    });

    test('parses English month name + 24-hour clock (Dec 18 16:45)', () {
      final dt = parser.extractDateTime(
        'Dentist appointment on Dec 18 at 16:45',
        refNow,
      );
      expect(dt, DateTime(2026, 12, 18, 16, 45));
    });

    test('rolls time-only expression to tomorrow if already passed today', () {
      final dt = parser.extractDateTime('Standup call at 9:00am', refNow);
      expect(dt, DateTime(2026, 12, 11, 9, 0));
    });
  });

  group('LocalNlpParser - Scoring, Filtering & Alert Mode', () {
    test('elevates urgent WeChat Chinese meeting to Call-Style Alarm with 10m lead time', () {
      final res = parser.analyze(
        source: MessageSource.wechat,
        sender: '张总监',
        subject: '',
        body: '紧急提醒：明天下午三点半腾讯会议评审新方案，务必准备PPT！',
        settings: zhSettings,
        referenceTime: refNow,
      );

      expect(res.isUseful, isTrue);
      expect(res.alertMode, AlertMode.call);
      expect(res.importanceScore, greaterThanOrEqualTo(70));
      expect(res.category, TaskCategory.meeting);
      expect(res.eventTime, DateTime(2026, 12, 11, 15, 30));
      expect(res.triggerTime, DateTime(2026, 12, 11, 15, 20));
      expect(res.suggestedRemark, contains('张总监'));
    });

    test('filters out Chinese & English OTP verification codes as low-value noise', () {
      final zhOtp = parser.analyze(
        source: MessageSource.qq,
        sender: 'QQ安全中心',
        subject: '',
        body: '您的登录验证码为 482910，5分钟内有效。',
        settings: zhSettings,
        referenceTime: refNow,
      );
      expect(zhOtp.isUseful, isFalse);
      expect(zhOtp.alertMode, AlertMode.silent);

      final enOtp = parser.analyze(
        source: MessageSource.email,
        sender: 'Google',
        subject: 'Security alert',
        body: 'Your verification code is 993104. Do not share this OTP.',
        settings: defaultSettings,
        referenceTime: refNow,
      );
      expect(enOtp.isUseful, isFalse);
      expect(enOtp.alertMode, AlertMode.silent);
    });

    test('VIP contact bypasses casual filtering and triggers high priority', () {
      final vipSettings = defaultSettings.copyWith(vipContacts: ['Mom', 'Boss']);
      final res = parser.analyze(
        source: MessageSource.whatsapp,
        sender: 'Mom',
        subject: '',
        body: 'Call me back when you see this, urgent!',
        settings: vipSettings,
        referenceTime: refNow,
      );
      expect(res.isUseful, isTrue);
      expect(res.alertMode, AlertMode.call);
      expect(res.importanceScore, greaterThanOrEqualTo(70));
    });

    test('detects finance bills and travel flights into proper categories', () {
      final bill = parser.analyze(
        source: MessageSource.email,
        sender: 'Chase Bank',
        subject: 'Credit card bill due Dec 15',
        body: 'Your payment of \$420 is due on Dec 15 at 5:00pm.',
        settings: defaultSettings,
        referenceTime: refNow,
      );
      expect(bill.isUseful, isTrue);
      expect(bill.category, TaskCategory.finance);

      final flight = parser.analyze(
        source: MessageSource.email,
        sender: 'Air China',
        subject: '航班 CA981 值机提醒',
        body: '您的航班明天上午9点出发，请提前2小时到达机场办理登机。',
        settings: zhSettings,
        referenceTime: refNow,
      );
      expect(flight.isUseful, isTrue);
      expect(flight.category, TaskCategory.travel);
      expect(flight.alertMode, AlertMode.call);
    });

    test('respects custom muted keywords', () {
      final mutedSettings = defaultSettings.copyWith(muteKeywords: ['weekly digest']);
      final res = parser.analyze(
        source: MessageSource.email,
        sender: 'Newsletter',
        subject: 'Weekly Digest: Tech news',
        body: 'Meeting trends tomorrow at 3pm',
        settings: mutedSettings,
        referenceTime: refNow,
      );
      expect(res.isUseful, isFalse);
      expect(res.alertMode, AlertMode.silent);
    });
  });
}
