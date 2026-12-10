import 'package:flutter_test/flutter_test.dart';
import 'package:help_to_watch/models/message_source.dart';
import 'package:help_to_watch/services/imap_email_service.dart';
import 'package:help_to_watch/services/windows_toast_reader.dart';

void main() {
  group('ImapEmailService MIME decoding', () {
    test('decodes UTF-8 Base64 RFC 2047 subject headers (Chinese + English)', () {
      // Base64 of "明天下午三点开会"
      const encoded = '=?UTF-8?B?5piO5aSp5LiL5Y2I5LiJ54K55byA5Lya?=';
      expect(ImapEmailService.decodeMimeHeader(encoded), '明天下午三点开会');
    });

    test('decodes UTF-8 Quoted-Printable RFC 2047 headers', () {
      const encoded = '=?UTF-8?Q?Meeting_at_3=3A30_PM?=';
      expect(ImapEmailService.decodeMimeHeader(encoded), 'Meeting at 3:30 PM');
    });

    test('extracts clean plain text from HTML email bodies', () {
      const html = '''
<html><body>
<style>.x { color: red; }</style>
<div>Urgent: Contract due tomorrow at 4pm.<br/>Please sign &amp; reply.</div>
</body></html>
''';
      final clean = ImapEmailService.extractPlainTextBody(html);
      expect(clean, contains('Urgent: Contract due tomorrow at 4pm.'));
      expect(clean, contains('Please sign & reply.'));
      expect(clean, isNot(contains('<div')));
      expect(clean, isNot(contains('color: red')));
    });
  });

  group('WindowsToastReader & Platform Source Detection', () {
    test('extracts text nodes from Windows Toast XML payloads', () {
      const xml = '''
<toast><visual><binding template="ToastGeneric">
  <text>Sarah (WhatsApp)</text>
  <text>Don&apos;t forget our sync tomorrow at 10:30am &amp; send slides!</text>
</binding></visual></toast>
''';
      final texts = WindowsToastReader.parseToastXmlTexts(xml);
      expect(texts.length, 2);
      expect(texts[0], 'Sarah (WhatsApp)');
      expect(texts[1], "Don't forget our sync tomorrow at 10:30am & send slides!");
    });

    test('maps Android packages and Windows AUMIDs to accurate MessageSource', () {
      expect(MessageSource.detectFromPlatformId('com.tencent.mm'), MessageSource.wechat);
      expect(MessageSource.detectFromPlatformId('com.tencent.mobileqq'), MessageSource.qq);
      expect(MessageSource.detectFromPlatformId('5319275A.WhatsAppDesktop'), MessageSource.whatsapp);
      expect(MessageSource.detectFromPlatformId('com.instagram.android'), MessageSource.instagram);
      expect(MessageSource.detectFromPlatformId('com.facebook.orca'), MessageSource.facebook);
      expect(MessageSource.detectFromPlatformId('com.google.android.gm'), MessageSource.email);
    });
  });
}
