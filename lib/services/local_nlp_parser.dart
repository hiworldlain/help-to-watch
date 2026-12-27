import '../models/app_settings.dart';
import '../models/message_source.dart';
import '../models/reminder_task.dart';

/// Result of analyzing a message for usefulness, schedule time, alert mode, and remarks.
class MessageAnalysisResult {
  final bool isUseful;
  final int importanceScore; // 0..100
  final AlertMode alertMode;
  final TaskCategory category;
  final String suggestedTitle;
  final String suggestedRemark;
  final DateTime? eventTime;
  final DateTime? triggerTime;
  final String reason;
  final String engine; // 'local', 'ai', 'hybrid'

  const MessageAnalysisResult({
    required this.isUseful,
    required this.importanceScore,
    required this.alertMode,
    required this.category,
    required this.suggestedTitle,
    required this.suggestedRemark,
    this.eventTime,
    this.triggerTime,
    required this.reason,
    this.engine = 'local',
  });
}

/// Fast, 100% offline bilingual (English + Simplified Chinese) NLP message analyzer
/// and date/time extractor tailored for WeChat, QQ, WhatsApp, Instagram, Facebook, and Email.
class LocalNlpParser {
  static final RegExp _otpNoiseRegex = RegExp(
    r'(验证码|动态码|校验码|verification code|one-time password|\botp\b|security code|login code|2fa code|登录确认码)',
    caseSensitive: false,
  );

  static final RegExp _spamNoiseRegex = RegExp(
    r'(unsubscribe|退订|回复TD|回T退订|促销|限时特惠|优惠券|砍一刀|拼多多|双十一|618大促|关注公众号|点赞了你|liked your photo|started following you|sent a sticker|发送了一个表情|语音通话已取消|typing\.\.\.|正在输入)',
    caseSensitive: false,
  );

  static final RegExp _urgentRegex = RegExp(
    r'(urgent|asap|immediately|emergency|critical|important|don\x27t forget|must|deadline|due|final reminder|action required|overdue|紧急|急|务必|千万别忘|别忘了|一定|马上|立刻|截止|最后期限|逾期|重要通知|速回|抓紧)',
    caseSensitive: false,
  );

  static final RegExp _meetingRegex = RegExp(
    r'(meeting|call|zoom|teams|google meet|interview|standup|sync|conference|webinar|appointment|clinic|doctor|dentist|开会|会议|腾讯会议|钉钉会议|面试|约会|面谈|答辩|汇报|复诊|挂号|预约)',
    caseSensitive: false,
  );

  static final RegExp _deadlineWorkRegex = RegExp(
    r'(submit|deliver|report|homework|assignment|project|review|deploy|release|sign|contract|proposal|task|todo|remind|提交|上交|交作业|作业|报告|签字|合同|发给我|审核|上线|发布|打卡|提醒我|记得)',
    caseSensitive: false,
  );

  static final RegExp _financeRegex = RegExp(
    r'(invoice|payment|pay |bill|rent|credit card|transfer|tax|salary|refund|tuition|账单|还款|信用卡|缴费|房租|转账|报销|学费|水电费|物业费|发工资|到期还款)',
    caseSensitive: false,
  );

  static final RegExp _travelRegex = RegExp(
    r'(flight|boarding|train|gate |check-in|check in|hotel|pickup|airport|station|departure|航班|登机|值机|高铁|动车|火车|检票|接机|接站|出发|机场|酒店入住|取件|快递)',
    caseSensitive: false,
  );

  /// Analyzes a message locally and returns structured task, time, urgency, and remark.
  MessageAnalysisResult analyze({
    required MessageSource source,
    required String sender,
    required String subject,
    required String body,
    required AppSettings settings,
    DateTime? referenceTime,
  }) {
    final now = referenceTime ?? DateTime.now();
    final combined = subject.trim().isEmpty
        ? body.trim()
        : '$subject\n$body'.trim();
    final lowerAll = '${sender.toLowerCase()} ${combined.toLowerCase()}';
    final reasons = <String>[];

    // 1. Check VIP contact match first (VIPs bypass spam filtering!)
    final isVip = settings.vipContacts.any(
      (vip) =>
          vip.trim().isNotEmpty &&
          sender.toLowerCase().contains(vip.trim().toLowerCase()),
    );

    // 2. Check custom mute keywords
    final isCustomMuted = settings.muteKeywords.any(
      (kw) =>
          kw.trim().isNotEmpty && lowerAll.contains(kw.trim().toLowerCase()),
    );

    if (!isVip && isCustomMuted) {
      return MessageAnalysisResult(
        isUseful: false,
        importanceScore: 5,
        alertMode: AlertMode.silent,
        category: TaskCategory.general,
        suggestedTitle: _buildTitle(sender, subject, body, settings.isZh),
        suggestedRemark: '',
        reason: settings.isZh ? '命中屏蔽关键词' : 'Matched muted keyword',
      );
    }

    // 3. Check OTP / promotional noise (unless VIP)
    if (!isVip && _otpNoiseRegex.hasMatch(combined)) {
      return MessageAnalysisResult(
        isUseful: false,
        importanceScore: 10,
        alertMode: AlertMode.silent,
        category: TaskCategory.general,
        suggestedTitle: _buildTitle(sender, subject, body, settings.isZh),
        suggestedRemark: '',
        reason: settings.isZh ? '验证码/安全码类一次性通知' : 'One-time verification code',
      );
    }

    if (!isVip && _spamNoiseRegex.hasMatch(combined)) {
      return MessageAnalysisResult(
        isUseful: false,
        importanceScore: 12,
        alertMode: AlertMode.silent,
        category: TaskCategory.general,
        suggestedTitle: _buildTitle(sender, subject, body, settings.isZh),
        suggestedRemark: '',
        reason: settings.isZh
            ? '营销/社交互动噪音'
            : 'Promotional or low-value social noise',
      );
    }

    // 4. Extract date/time from bilingual text
    final extractedTime = extractDateTime(combined, now);

    // 5. Score importance
    int score = 15;
    TaskCategory category = TaskCategory.general;

    if (isVip) {
      score += 45;
      reasons.add(settings.isZh ? 'VIP联系人' : 'VIP contact');
    }

    if (extractedTime != null) {
      score += 35;
      reasons.add(settings.isZh ? '检测到明确时间' : 'Detected schedule time');
    }

    if (_urgentRegex.hasMatch(combined)) {
      score += 30;
      reasons.add(settings.isZh ? '包含紧急/截止关键词' : 'Urgent/deadline wording');
    }

    if (_meetingRegex.hasMatch(combined)) {
      score += 24;
      category = TaskCategory.meeting;
      reasons.add(settings.isZh ? '会议/预约事项' : 'Meeting or appointment');
    } else if (_travelRegex.hasMatch(combined)) {
      score += 24;
      category = TaskCategory.travel;
      reasons.add(settings.isZh ? '出行/航班/取件' : 'Travel or delivery');
    } else if (_financeRegex.hasMatch(combined)) {
      score += 22;
      category = TaskCategory.finance;
      reasons.add(settings.isZh ? '账单/财务事项' : 'Billing or finance');
    } else if (_deadlineWorkRegex.hasMatch(combined)) {
      score += 20;
      category = TaskCategory.deadline;
      reasons.add(settings.isZh ? '待办/任务要求' : 'Action item / task');
    }

    // Custom priority boost keywords
    for (final kw in settings.boostKeywords) {
      final clean = kw.trim();
      if (clean.isNotEmpty && lowerAll.contains(clean.toLowerCase())) {
        score += 25;
        reasons.add('${settings.isZh ? '关键词' : 'Keyword'}: $clean');
        break;
      }
    }

    // Emails with actionable subjects get a small boost over casual chat pings
    if (source == MessageSource.email &&
        subject.trim().isNotEmpty &&
        score >= 35) {
      score += 5;
    }

    // Very short vague chatter without time/urgency/VIP stays low
    if (!isVip && extractedTime == null && combined.length < 6 && score < 40) {
      score = 10;
    }

    score = score.clamp(0, 100);

    // 6. Decide alert mode & trigger time
    AlertMode alertMode = AlertMode.silent;
    if (score >= settings.callThresholdScore) {
      alertMode = AlertMode.call;
    } else if (score >= settings.noticeThresholdScore) {
      alertMode = AlertMode.notice;
    }

    final isUseful = score >= settings.noticeThresholdScore;

    DateTime? triggerTime;
    if (extractedTime != null) {
      final candidate = extractedTime.subtract(
        Duration(minutes: settings.defaultLeadMinutes),
      );
      // If subtracting lead time puts it in the past while event is still upcoming, trigger soon
      if (candidate.isBefore(now) && extractedTime.isAfter(now)) {
        triggerTime = now.add(const Duration(seconds: 30));
      } else {
        triggerTime = candidate;
      }
    } else if (isUseful && score >= settings.callThresholdScore) {
      // High-urgency message with no explicit clock time -> remind immediately (15s) or ASAP
      triggerTime = now.add(const Duration(seconds: 15));
    }

    final title = _buildTitle(sender, subject, body, settings.isZh);
    final remark = _buildRemark(
      source: source,
      sender: sender,
      combined: combined,
      eventTime: extractedTime,
      zh: settings.isZh,
    );

    return MessageAnalysisResult(
      isUseful: isUseful,
      importanceScore: score,
      alertMode: alertMode,
      category: category,
      suggestedTitle: title,
      suggestedRemark: remark,
      eventTime: extractedTime,
      triggerTime: triggerTime,
      reason: reasons.isEmpty
          ? (settings.isZh ? '常规消息' : 'General message')
          : reasons.join(' · '),
      engine: 'local',
    );
  }

  /// Extracts a future/relevant DateTime from English or Chinese natural text.
  DateTime? extractDateTime(String text, DateTime now) {
    final normalized = text.replaceAll('：', ':').replaceAll('　', ' ');

    // 1. Relative offset in minutes / hours / days (English & Chinese)
    final relOffset = _parseRelativeOffset(normalized, now);
    if (relOffset != null) return relOffset;

    // 2. Determine base date (explicit YYYY-MM-DD / M月D日 / Dec 15 / tomorrow / next Friday / 下周三)
    final dateMatch = _parseDatePart(normalized, now);

    // 3. Determine clock time (15:30 / 3:30pm / 下午3点半 / 晚上八点十五 / 明早9点)
    final timeMatch = _parseTimePart(normalized);

    if (dateMatch == null && timeMatch == null) {
      return null;
    }

    int year = dateMatch?.year ?? now.year;
    int month = dateMatch?.month ?? now.month;
    int day = dateMatch?.day ?? now.day;
    int hour =
        timeMatch?.hour ?? 9; // Default to 9:00 AM if only a date is specified
    int minute = timeMatch?.minute ?? 0;

    // Handle "tonight / 今晚" without explicit hour -> 20:00
    if (timeMatch == null &&
        RegExp(
          r'(tonight|今晚|今天晚上|明晚|明天晚上)',
          caseSensitive: false,
        ).hasMatch(normalized)) {
      hour = 20;
      minute = 0;
    } else if (timeMatch == null &&
        RegExp(
          r'(明早|今早|明天早上|tomorrow morning)',
          caseSensitive: false,
        ).hasMatch(normalized)) {
      hour = 8;
      minute = 30;
    } else if (timeMatch == null &&
        RegExp(
          r'(下午|this afternoon|tomorrow afternoon)',
          caseSensitive: false,
        ).hasMatch(normalized)) {
      hour = 14;
      minute = 0;
    }

    var result = DateTime(year, month, day, hour, minute);

    // If only a clock time was given (no explicit date) and it already passed today, roll to tomorrow
    if (dateMatch == null && !result.isAfter(now)) {
      result = result.add(const Duration(days: 1));
    }

    return result;
  }

  DateTime? _parseRelativeOffset(String text, DateTime now) {
    // Chinese half-hour / quarter-hour
    if (RegExp(r'(半小时后|半个小时后|半小时内|半个小时内)').hasMatch(text)) {
      return now.add(const Duration(minutes: 30));
    }
    if (RegExp(r'in half an hour', caseSensitive: false).hasMatch(text)) {
      return now.add(const Duration(minutes: 30));
    }

    // Chinese: 15分钟后 / 2小时后 / 3天后 / 两小时后
    final zhOffset = RegExp(
      r'([0-9]+|[一二两三四五六七八九十]+)\s*(分钟|小时|个小时|天)(后|之后|内|以内)',
    ).firstMatch(text);
    if (zhOffset != null) {
      final n = _parseNumberOrChinese(zhOffset.group(1)!);
      final unit = zhOffset.group(2)!;
      if (n != null && n > 0 && n <= 365) {
        if (unit == '分钟') return now.add(Duration(minutes: n));
        if (unit.contains('小时')) return now.add(Duration(hours: n));
        if (unit == '天') return now.add(Duration(days: n));
      }
    }

    // English: in 30 minutes / in 2 hours / in 3 days / after 20 mins
    final enOffset = RegExp(
      r'\b(?:in|after)\s+(\d{1,3})\s*(min|mins|minute|minutes|hr|hrs|hour|hours|day|days)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (enOffset != null) {
      final n = int.tryParse(enOffset.group(1)!);
      final unit = enOffset.group(2)!.toLowerCase();
      if (n != null && n > 0 && n <= 365) {
        if (unit.startsWith('min')) return now.add(Duration(minutes: n));
        if (unit.startsWith('h')) return now.add(Duration(hours: n));
        if (unit.startsWith('day')) return now.add(Duration(days: n));
      }
    }

    return null;
  }

  DateTime? _parseDatePart(String text, DateTime now) {
    // 1) ISO / numeric full date: 2026-12-15 or 2026/12/15 or 2026年12月15日
    final ymd = RegExp(r'(20\d{2})[-/.年](\d{1,2})[-/.月](\d{1,2})[日号]?')
        .firstMatch(text);
    if (ymd != null) {
      final y = int.parse(ymd.group(1)!);
      final m = int.parse(ymd.group(2)!);
      final d = int.parse(ymd.group(3)!);
      if (_isValidDate(y, m, d)) return DateTime(y, m, d);
    }

    // 2) Chinese month/day: 12月15日 / 12月15号
    final zhMd = RegExp(r'(\d{1,2})月(\d{1,2})[日号]').firstMatch(text);
    if (zhMd != null) {
      final m = int.parse(zhMd.group(1)!);
      final d = int.parse(zhMd.group(2)!);
      if (_isValidDate(now.year, m, d)) {
        var dt = DateTime(now.year, m, d);
        if (dt.isBefore(DateTime(now.year, now.month, now.day))) {
          dt = DateTime(now.year + 1, m, d);
        }
        return dt;
      }
    }

    // 3) English Month Name + Day: Dec 15 / December 15th / 15 Dec
    const months = {
      'jan': 1,
      'january': 1,
      'feb': 2,
      'february': 2,
      'mar': 3,
      'march': 3,
      'apr': 4,
      'april': 4,
      'may': 5,
      'jun': 6,
      'june': 6,
      'jul': 7,
      'july': 7,
      'aug': 8,
      'august': 8,
      'sep': 9,
      'sept': 9,
      'september': 9,
      'oct': 10,
      'october': 10,
      'nov': 11,
      'november': 11,
      'dec': 12,
      'december': 12,
    };
    final enMd = RegExp(
      r'\b(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t|tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\s+(\d{1,2})(?:st|nd|rd|th)?\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (enMd != null) {
      final m = months[enMd.group(1)!.toLowerCase()]!;
      final d = int.parse(enMd.group(2)!);
      if (_isValidDate(now.year, m, d)) {
        var dt = DateTime(now.year, m, d);
        if (dt.isBefore(DateTime(now.year, now.month, now.day))) {
          dt = DateTime(now.year + 1, m, d);
        }
        return dt;
      }
    }

    // 4) Numeric MM/DD (e.g. 12/20)
    final slashMd = RegExp(r'\b(\d{1,2})/(\d{1,2})\b').firstMatch(text);
    if (slashMd != null) {
      final m = int.parse(slashMd.group(1)!);
      final d = int.parse(slashMd.group(2)!);
      if (_isValidDate(now.year, m, d)) {
        var dt = DateTime(now.year, m, d);
        if (dt.isBefore(DateTime(now.year, now.month, now.day))) {
          dt = DateTime(now.year + 1, m, d);
        }
        return dt;
      }
    }

    // 5) Relative day keywords (Chinese & English)
    final today = DateTime(now.year, now.month, now.day);
    if (RegExp(r'(大后天)').hasMatch(text)) {
      return today.add(const Duration(days: 3));
    }
    if (RegExp(
      r'(后天|day after tomorrow)',
      caseSensitive: false,
    ).hasMatch(text)) {
      return today.add(const Duration(days: 2));
    }
    if (RegExp(
      r'(明天|明早|明晚|明日|\btomorrow\b|\btmr\b)',
      caseSensitive: false,
    ).hasMatch(text)) {
      return today.add(const Duration(days: 1));
    }
    if (RegExp(
      r'(今天|今早|今晚|今日|\btoday\b|\btonight\b)',
      caseSensitive: false,
    ).hasMatch(text)) {
      return today;
    }

    // 6) Chinese weekday: 下周一 / 本周五 / 这周三 / 星期五 / 周四
    final zhWd = RegExp(r'(下|本|这)?(?:周|星期)([一二三四五六日天])').firstMatch(text);
    if (zhWd != null) {
      final prefix = zhWd.group(1);
      final dayChar = zhWd.group(2)!;
      final targetWeekday = _zhWeekdayToInt(dayChar);
      if (targetWeekday != null) {
        return _resolveWeekday(
          today,
          targetWeekday,
          forceNextWeek: prefix == '下',
        );
      }
    }

    // 7) English weekday: next Monday / this Friday / on Tuesday
    final enWd = RegExp(
      r'\b(next|this|on)?\s*(monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tue|wed|thu|fri|sat|sun)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (enWd != null) {
      final prefix = enWd.group(1)?.toLowerCase();
      final wd = _enWeekdayToInt(enWd.group(2)!.toLowerCase());
      if (wd != null) {
        return _resolveWeekday(today, wd, forceNextWeek: prefix == 'next');
      }
    }

    return null;
  }

  _TimeOfDayValue? _parseTimePart(String text) {
    // 1) Chinese clock: 下午3点半 / 晚上八点十五 / 上午9点 / 明天早上8点30分 / 14点20
    final zhClock = RegExp(
      r'(凌晨|早上|早晨|早|上午|中午|下午|傍晚|晚上|晚)?\s*([0-2]?\d|[一二两三四五六七八九十]{1,3})\s*[点时](?:\s*(半|一刻|三刻|[0-5]?\d|[一二三四五六七八九十]{1,3})\s*分?)?',
    ).firstMatch(text);
    if (zhClock != null) {
      final period = zhClock.group(1) ?? '';
      final hourRaw = zhClock.group(2)!;
      final minRaw = zhClock.group(3);
      var hour = _parseNumberOrChinese(hourRaw);
      if (hour != null && hour >= 0 && hour <= 23) {
        int minute = 0;
        if (minRaw == '半') {
          minute = 30;
        } else if (minRaw == '一刻') {
          minute = 15;
        } else if (minRaw == '三刻') {
          minute = 45;
        } else if (minRaw != null && minRaw.isNotEmpty) {
          minute = _parseNumberOrChinese(minRaw) ?? 0;
        }

        if ((period == '下午' ||
                period == '傍晚' ||
                period == '晚上' ||
                period == '晚') &&
            hour >= 1 &&
            hour <= 11) {
          hour += 12;
        } else if (period == '中午' && hour >= 1 && hour <= 4) {
          hour += 12;
        } else if (period == '凌晨' && hour == 12) {
          hour = 0;
        }
        if (minute >= 0 && minute <= 59) {
          return _TimeOfDayValue(hour, minute);
        }
      }
    }

    // 2) 12-hour English clock: 3:30pm / 3:30 PM / 9am / 11 am
    final en12 = RegExp(
      r'\b(1[0-2]|0?[1-9])(?::([0-5]\d))?\s*(am|pm|a\.m\.|p\.m\.)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (en12 != null) {
      var hour = int.parse(en12.group(1)!);
      final minute = en12.group(2) != null ? int.parse(en12.group(2)!) : 0;
      final meridiem = en12.group(3)!.toLowerCase();
      if (meridiem.startsWith('p') && hour < 12) hour += 12;
      if (meridiem.startsWith('a') && hour == 12) hour = 0;
      return _TimeOfDayValue(hour, minute);
    }

    // 3) 24-hour clock: 14:30 / 09:05 (avoiding matching random timestamps unless valid HH:MM)
    final clock24 = RegExp(
      r'(?:下午|晚上|上午|早上|at\s+|by\s+|before\s+|@)?\s*\b([01]?\d|2[0-3]):([0-5]\d)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (clock24 != null) {
      var hour = int.parse(clock24.group(1)!);
      final minute = int.parse(clock24.group(2)!);
      final full = clock24.group(0) ?? '';
      if ((full.contains('下午') || full.contains('晚上')) &&
          hour >= 1 &&
          hour <= 11) {
        hour += 12;
      }
      return _TimeOfDayValue(hour, minute);
    }

    // 4) "at 9" / "by 5"
    final enAt = RegExp(
      r'\b(?:at|by|before)\s+([01]?\d|2[0-3])\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (enAt != null) {
      var hour = int.parse(enAt.group(1)!);
      // "at 3" usually means 3 PM in a business context.
      if (hour >= 1 && hour <= 6) hour += 12;
      return _TimeOfDayValue(hour, 0);
    }

    return null;
  }

  DateTime _resolveWeekday(
    DateTime today,
    int targetWeekday, {
    required bool forceNextWeek,
  }) {
    if (forceNextWeek) {
      // Days until Monday of next week + (targetWeekday - 1)
      final daysToNextMonday = 8 - today.weekday;
      return today.add(Duration(days: daysToNextMonday + (targetWeekday - 1)));
    }
    var diff = targetWeekday - today.weekday;
    if (diff < 0) diff += 7;
    return today.add(Duration(days: diff));
  }

  int? _zhWeekdayToInt(String c) {
    const map = {
      '一': 1,
      '二': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '日': 7,
      '天': 7,
    };
    return map[c];
  }

  int? _enWeekdayToInt(String w) {
    if (w.startsWith('mon')) return 1;
    if (w.startsWith('tue')) return 2;
    if (w.startsWith('wed')) return 3;
    if (w.startsWith('thu')) return 4;
    if (w.startsWith('fri')) return 5;
    if (w.startsWith('sat')) return 6;
    if (w.startsWith('sun')) return 7;
    return null;
  }

  int? _parseNumberOrChinese(String input) {
    final direct = int.tryParse(input);
    if (direct != null) return direct;
    const digits = {
      '零': 0,
      '一': 1,
      '二': 2,
      '两': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
    };
    if (input == '十') return 10;
    if (input.length == 1) return digits[input];
    if (input.startsWith('十') && input.length == 2) {
      final ones = digits[input[1]];
      return ones != null ? 10 + ones : null;
    }
    if (input.endsWith('十') && input.length == 2) {
      final tens = digits[input[0]];
      return tens != null ? tens * 10 : null;
    }
    if (input.length == 3 && input[1] == '十') {
      final tens = digits[input[0]];
      final ones = digits[input[2]];
      if (tens != null && ones != null) return tens * 10 + ones;
    }
    return null;
  }

  bool _isValidDate(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1 || d > 31) return false;
    final dt = DateTime(y, m, d);
    return dt.year == y && dt.month == m && dt.day == d;
  }

  String _buildTitle(String sender, String subject, String body, bool zh) {
    final cleanSubject = subject.trim();
    if (cleanSubject.isNotEmpty) {
      return cleanSubject.length > 64
          ? '${cleanSubject.substring(0, 61)}...'
          : cleanSubject;
    }
    final firstLine = body
        .trim()
        .split(RegExp(r'[\r\n]+'))
        .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    if (firstLine.isNotEmpty) {
      final prefix = sender.trim().isNotEmpty ? '${sender.trim()}: ' : '';
      final full = '$prefix$firstLine';
      return full.length > 68 ? '${full.substring(0, 65)}...' : full;
    }
    return zh ? '来自 $sender 的重要消息' : 'Important message from $sender';
  }

  String _buildRemark({
    required MessageSource source,
    required String sender,
    required String combined,
    required DateTime? eventTime,
    required bool zh,
  }) {
    final buf = StringBuffer();
    buf.write('[${source.label(zh: zh)}] ');
    if (sender.trim().isNotEmpty) {
      buf.write('${sender.trim()} — ');
    }
    final snippet = combined.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (snippet.length > 140) {
      buf.write('${snippet.substring(0, 137)}...');
    } else {
      buf.write(snippet);
    }
    return buf.toString();
  }
}

class _TimeOfDayValue {
  final int hour;
  final int minute;
  const _TimeOfDayValue(this.hour, this.minute);
}
