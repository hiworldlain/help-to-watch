import 'package:flutter_test/flutter_test.dart';
import 'package:help_to_watch/models/captured_message.dart';
import 'package:help_to_watch/models/message_source.dart';
import 'package:help_to_watch/services/app_controller.dart';
import 'package:help_to_watch/services/lan_sync_service.dart';
import 'package:help_to_watch/services/ringtone_generator.dart';

void main() {
  group('AppController + SQLite in-memory lifecycle', () {
    late AppController controller;

    setUp(() async {
      controller = AppController();
      await controller.init(inMemory: true);
    });

    tearDown(() {
      controller.dispose();
    });

    test('ingests useful message, deduplicates repeat, and creates linked reminder & remark', () async {
      final first = await controller.ingestRawMessage(
        source: MessageSource.wechat,
        sender: 'Manager Lin',
        body: 'Urgent meeting tomorrow at 3pm, please bring the Q4 deck!',
        receivedAt: DateTime(2026, 12, 10, 10, 0),
      );
      expect(first, isNotNull);
      expect(first!.isUseful, isTrue);
      expect(first.linkedTaskId, isNotNull);
      expect(controller.activeTasks.length, 1);
      expect(controller.activeTasks.first.remark, contains('Manager Lin'));

      // Identical message within same 5-minute window should be deduplicated
      final dup = await controller.ingestRawMessage(
        source: MessageSource.wechat,
        sender: 'Manager Lin',
        body: 'Urgent meeting tomorrow at 3pm, please bring the Q4 deck!',
        receivedAt: DateTime(2026, 12, 10, 10, 1),
      );
      expect(dup, isNull);
      expect(controller.messages.length, 1);

      // Mark task done
      await controller.markTaskDone(controller.activeTasks.first.id);
      expect(controller.activeTasks, isEmpty);
      expect(controller.completedTasks.length, 1);
    });

    test('clearNoiseMessages removes low-priority noise and keeps detecting new messages afterward', () async {
      // 1. Ingest a low-priority OTP message and a useful message
      await controller.ingestRawMessage(
        source: MessageSource.qq,
        sender: 'QQ安全中心',
        body: '您的登录验证码为 123456，5分钟内有效',
        receivedAt: DateTime(2026, 12, 10, 10, 0),
      );
      await controller.ingestRawMessage(
        source: MessageSource.wechat,
        sender: 'Boss',
        body: 'Urgent meeting tomorrow at 2pm!',
        receivedAt: DateTime(2026, 12, 10, 10, 1),
      );
      expect(controller.messages.length, 2);

      // 2. Clear low-priority messages -> removes OTP, keeps useful meeting
      final cleared = controller.clearNoiseMessages();
      expect(cleared, 1);
      expect(controller.messages.length, 1);
      expect(controller.messages.first.isUseful, isTrue);

      // 3. Subsequent messages (both low-priority and useful, even identical text) MUST still be detected!
      final afterLow = await controller.ingestRawMessage(
        source: MessageSource.qq,
        sender: 'QQ安全中心',
        body: '您的登录验证码为 123456，5分钟内有效',
        receivedAt: DateTime(2026, 12, 10, 10, 2),
      );
      expect(afterLow, isNotNull);

      final afterUseful = await controller.ingestRawMessage(
        source: MessageSource.whatsapp,
        sender: 'Sarah',
        body: 'Flight check-in starts in 2 hours at Gate A5',
        receivedAt: DateTime(2026, 12, 10, 10, 3),
      );
      expect(afterUseful, isNotNull);
      expect(controller.messages.length, 3);
    });
  });

  group('LanSyncService HTTP Server & PIN auth', () {
    test('authenticates pairing PIN and forwards captured messages over loopback', () async {
      final server = LanSyncService();
      CapturedMessage? received;
      server.onMessageReceived = (msg) async {
        received = msg;
      };

      const port = 58931;
      const pin = '918273';
      final (started, _) = await server.startServer(port: port, token: pin);
      expect(started, isTrue);

      try {
        final (badOk, _) = await server.pingPeer(
          targetHost: '127.0.0.1',
          targetPort: port,
          token: '000000',
        );
        expect(badOk, isFalse);

        final (goodOk, _) = await server.pingPeer(
          targetHost: '127.0.0.1',
          targetPort: port,
          token: pin,
        );
        expect(goodOk, isTrue);

        final pushed = await server.pushMessage(
          targetHost: '127.0.0.1',
          targetPort: port,
          token: pin,
          message: CapturedMessage(
            id: 'sync-msg-1',
            dedupeHash: 'hash1',
            source: MessageSource.whatsapp,
            sender: 'David',
            body: 'Dinner tomorrow at 7pm',
            receivedAt: DateTime(2026, 12, 10, 12, 0),
            originDevice: 'android',
          ),
        );
        expect(pushed, isTrue);
        expect(received, isNotNull);
        expect(received!.source, MessageSource.whatsapp);
        expect(received!.sender, 'David');
      } finally {
        await server.stopServer();
      }
    });
  });

  group('RingtoneGenerator', () {
    test('generates valid RIFF WAVE PCM ringtone bytes', () {
      final wav = RingtoneGenerator.buildCallRingtoneWavBytes();
      expect(wav.length, greaterThan(44000));
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    });
  });
}
