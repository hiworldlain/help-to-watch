import 'dart:convert';

import 'package:enough_convert/enough_convert.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:help_to_watch/models/message_source.dart';
import 'package:help_to_watch/services/app_controller.dart';
import 'package:help_to_watch/services/imap_email_service.dart';
import 'package:help_to_watch/services/native_platform_bridge.dart';
import 'package:help_to_watch/services/windows_toast_reader.dart';

/// Text as the IMAP socket now hands it over: one char per raw byte.
String socketText(List<int> bytes) => latin1.decode(bytes);

void main() {
  group('Email decoding', () {
    test('decodes a GBK quoted-printable body', () {
      final gbkBytes = const GbkCodec().encode('明天下午三点开会');
      final qp = gbkBytes.map((b) => '=${b.toRadixString(16).toUpperCase().padLeft(2, '0')}').join();
      final raw = 'Content-Type: text/plain; charset="gb2312"\n'
          'Content-Transfer-Encoding: quoted-printable\n\n$qp\n';
      expect(ImapEmailService.extractPlainTextBody(raw), '明天下午三点开会');
    });

    test('decodes a single-part base64 email using the message headers', () {
      final body = base64.encode(utf8.encode('Contract due tomorrow at 4pm'));
      final text = ImapEmailService.extractPlainTextBody(
        '$body\n',
        topHeaders: 'content-type: text/plain; charset=utf-8\n'
            'content-transfer-encoding: base64',
      );
      expect(text, 'Contract due tomorrow at 4pm');
    });

    test('decodes a single-part 8-bit GBK email', () {
      final raw = socketText(const GbkCodec().encode('请于周五前回复'));
      final text = ImapEmailService.extractPlainTextBody(
        raw,
        topHeaders: 'content-type: text/plain; charset=GBK',
      );
      expect(text, '请于周五前回复');
    });

    test('decodes UTF-8 text received as raw socket bytes', () {
      final raw = socketText(utf8.encode('明天上午十点面试'));
      expect(ImapEmailService.extractPlainTextBody(raw), '明天上午十点面试');
    });

    test('decodes GBK and Big5 encoded-word subjects', () {
      final gbk = base64.encode(const GbkCodec().encode('会议通知'));
      expect(ImapEmailService.decodeMimeHeader('=?GBK?B?$gbk?='), '会议通知');
      final big5 = base64.encode(const Big5Codec().encode('會議'));
      expect(ImapEmailService.decodeMimeHeader('=?big5?B?$big5?='), '會議');
    });

    test('parses the email Date header with its time zone', () {
      final d = ImapEmailService.parseEmailDate('Tue, 15 Dec 2026 14:05:00 +0800')!;
      expect(d.toUtc(), DateTime.utc(2026, 12, 15, 6, 5));
      expect(ImapEmailService.parseEmailDate('not a date'), isNull);
    });
  });

  group('Duplicate check', () {
    late AppController c;
    setUp(() async {
      c = AppController();
      await c.init(inMemory: true);
    });
    tearDown(() => c.dispose());

    Future<bool> ingest(DateTime at, {String body = 'Lunch at noon?'}) async {
      final m = await c.ingestRawMessage(
        source: MessageSource.whatsapp,
        sender: 'Sam',
        body: body,
        receivedAt: at,
      );
      return m != null;
    }

    test('a re-post just across a 5-minute boundary is still a duplicate', () async {
      final base = DateTime(2026, 12, 16, 9, 4, 50);
      expect(await ingest(base), isTrue);
      expect(await ingest(base.add(const Duration(seconds: 20))), isFalse);
    });

    test('the same text much later is a new message', () async {
      final base = DateTime(2026, 12, 16, 9);
      expect(await ingest(base), isTrue);
      expect(await ingest(base.add(const Duration(hours: 2))), isTrue);
    });
  });

  group('Old messages', () {
    test('a message about something already over does not ring or count as missed', () async {
      final c = AppController();
      await c.init(inMemory: true);
      final sentYesterday = DateTime.now().subtract(const Duration(days: 1));
      await c.ingestRawMessage(
        source: MessageSource.email,
        sender: 'Boss',
        subject: 'Urgent',
        body: 'Urgent: meeting today at 3pm, important deadline',
        receivedAt: DateTime(sentYesterday.year, sentYesterday.month, sentYesterday.day, 9),
        forceCreateTask: true,
      );
      expect(c.tasks, hasLength(1));
      expect(c.tasks.single.alarmTriggered, isTrue);
      c.dispose();
    });
  });

  group('Windows notification watcher', () {
    test("recognises the app's own pop-ups", () {
      final bridge = NativePlatformBridge();
      expect(bridge.isOwnNotice('WeChat · Product review'), isFalse);
      bridge.showStandardNotice(title: 'WeChat · Product review', body: 'x');
      expect(bridge.isOwnNotice('WeChat · Product review'), isTrue);
      expect(bridge.isOwnNotice('WeChat'), isFalse);
      final long = 'Email · ${'a' * 80}';
      bridge.showStandardNotice(title: long, body: 'x');
      expect(bridge.isOwnNotice(long.substring(0, 63)), isTrue);
    });

    test("recognises the app's own app id", () {
      expect(WindowsToastReader.isOwnAppId(r'C:\Program Files\Help to Watch\help_to_watch.exe'), isTrue);
      expect(WindowsToastReader.isOwnAppId('5319275A.WhatsAppDesktop'), isFalse);
    });
  });

  group('Test reminder button', () {
    test('rings a sample and never touches a real reminder', () async {
      final c = AppController();
      await c.init(inMemory: true);
      await c.ingestRawMessage(
        source: MessageSource.wechat,
        sender: 'Boss',
        body: 'Urgent meeting tomorrow at 3pm',
        forceCreateTask: true,
      );
      final real = c.activeTasks.single;
      await c.triggerTestCallAlarm(delay: Duration.zero);
      expect(c.activeCallTask?.id, startsWith('demo-call-'));
      await c.stopActiveCallOverlay();
      final after = c.tasks.singleWhere((t) => t.id == real.id);
      expect(after.status, real.status);
      expect(after.triggerTime, real.triggerTime);
      c.dispose();
    });
  });
}
