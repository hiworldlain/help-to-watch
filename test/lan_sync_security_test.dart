import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:help_to_watch/models/app_settings.dart';
import 'package:help_to_watch/models/captured_message.dart';
import 'package:help_to_watch/models/message_source.dart';
import 'package:help_to_watch/services/app_controller.dart';
import 'package:help_to_watch/services/database_service.dart';
import 'package:help_to_watch/services/lan_sync_service.dart';
import 'package:http/http.dart' as http;

/// In-memory database that starts with settings saved by an older version.
class _SeededDatabase extends DatabaseService {
  _SeededDatabase(this.seed);
  final AppSettings seed;

  @override
  void openInMemory() {
    super.openInMemory();
    saveSettings(seed);
  }
}

CapturedMessage _message(String id) => CapturedMessage(
      id: id,
      dedupeHash: 'hash-$id',
      source: MessageSource.whatsapp,
      sender: 'David',
      body: 'Dinner tomorrow at 7pm',
      receivedAt: DateTime(2026, 12, 10, 12, 0),
      originDevice: 'android',
    );

Map<String, String> _signed(
  String pin,
  String method,
  String path,
  List<int> body, {
  DateTime? at,
  String nonce = '0123456789abcdef0123456789abcdef',
}) {
  final ts = '${(at ?? DateTime.now()).millisecondsSinceEpoch}';
  return {
    'X-HTW-Timestamp': ts,
    'X-HTW-Nonce': nonce,
    'X-HTW-Signature': LanSyncService.computeSignature(
      pin: pin,
      method: method,
      path: path,
      timestamp: ts,
      nonce: nonce,
      body: body,
    ),
  };
}

void main() {
  group('Pairing PIN helpers', () {
    test('generated PINs are long, random and use the safe alphabet', () {
      final pins = List.generate(200, (_) => LanSyncService.generatePairingPin());
      for (final pin in pins) {
        expect(pin.length, LanSyncService.generatedPinLength);
        expect(RegExp(r'^[A-HJKMNP-Z2-9]+$').hasMatch(pin), isTrue, reason: pin);
        expect(LanSyncService.isUsablePin(pin), isTrue);
      }
      expect(pins.toSet().length, pins.length);
    });

    test('rejects empty, short and the old shared default PIN', () {
      expect(LanSyncService.isUsablePin(''), isFalse);
      expect(LanSyncService.isUsablePin('   '), isFalse);
      expect(LanSyncService.isUsablePin('12345'), isFalse);
      expect(LanSyncService.isUsablePin('847291'), isFalse);
      expect(LanSyncService.isUsablePin(' 918273 '), isTrue);
    });
  });

  group('AppController PIN migration', () {
    test('a fresh install gets its own random PIN', () async {
      final a = AppController();
      final b = AppController();
      await a.init(inMemory: true);
      await b.init(inMemory: true);
      expect(LanSyncService.isUsablePin(a.settings.lanSyncToken), isTrue);
      expect(a.settings.lanSyncToken, isNot(b.settings.lanSyncToken));
      a.dispose();
      b.dispose();
    });

    test('replaces the old shared default PIN on upgrade', () async {
      final c = AppController(
        db: _SeededDatabase(const AppSettings(lanSyncToken: '847291')),
      );
      await c.init(inMemory: true);
      expect(c.settings.lanSyncToken, isNot('847291'));
      expect(LanSyncService.isUsablePin(c.settings.lanSyncToken), isTrue);
      // Persisted, not just in memory.
      expect(c.db.loadSettings().lanSyncToken, c.settings.lanSyncToken);
      c.dispose();
    });

    test('keeps a custom PIN the user already chose', () async {
      final c = AppController(
        db: _SeededDatabase(const AppSettings(lanSyncToken: 'MYHOME42')),
      );
      await c.init(inMemory: true);
      expect(c.settings.lanSyncToken, 'MYHOME42');
      c.dispose();
    });

    test('never saves an empty or weak PIN', () async {
      final c = AppController();
      await c.init(inMemory: true);
      final before = c.settings.lanSyncToken;
      await c.updateSettings(c.settings.copyWith(lanSyncToken: ''));
      expect(c.settings.lanSyncToken, before);
      await c.updateSettings(c.settings.copyWith(lanSyncToken: '847291'));
      expect(c.settings.lanSyncToken, before);
      c.dispose();
    });
  });

  group('LanSyncService receiver hardening', () {
    const pin = 'K7M2QX9PRA';
    late LanSyncService server;
    late int port;
    var nextPort = 58941;
    final received = <CapturedMessage>[];

    setUp(() async {
      received.clear();
      server = LanSyncService()..onMessageReceived = (m) async => received.add(m);
      port = nextPort++;
      final (ok, _) = await server.startServer(port: port, token: pin);
      expect(ok, isTrue);
    });

    tearDown(() => server.stopServer());

    Uri url(String path) => Uri.parse('http://127.0.0.1:$port$path');

    test('refuses to start without a usable PIN', () async {
      final s = LanSyncService();
      final (okEmpty, _) = await s.startServer(port: 58990, token: '');
      final (okLegacy, _) = await s.startServer(port: 58990, token: '847291');
      expect(okEmpty, isFalse);
      expect(okLegacy, isFalse);
      expect(s.isServerRunning, isFalse);
    });

    test('push and ping work, and the PIN is case-insensitive', () async {
      final client = LanSyncService();
      final (pingOk, _) = await client.pingPeer(
        targetHost: '127.0.0.1',
        targetPort: port,
        token: pin.toLowerCase(),
      );
      expect(pingOk, isTrue);
      final pushed = await client.pushMessage(
        targetHost: '127.0.0.1',
        targetPort: port,
        token: pin,
        message: _message('m1'),
      );
      expect(pushed, isTrue);
      expect(received.single.id, 'm1');
    });

    test('rejects unsigned requests, and tells old clients to update', () async {
      final unsigned = await http.get(url('/api/ping'));
      expect(unsigned.statusCode, 401);

      final legacy = await http.get(
        url('/api/ping'),
        headers: {'X-HTW-Token': pin},
      );
      expect(legacy.statusCode, 426);
      expect(jsonDecode(legacy.body)['error'], 'update_required');
    });

    test('rejects a replayed request', () async {
      final body = utf8.encode(jsonEncode(_message('m2').toSyncJson()));
      final headers = {
        'Content-Type': 'application/json',
        ..._signed(pin, 'POST', '/api/message', body),
      };
      final first = await http.post(url('/api/message'), headers: headers, body: body);
      final replay = await http.post(url('/api/message'), headers: headers, body: body);
      expect(first.statusCode, 200);
      expect(replay.statusCode, 401);
      expect(received.length, 1);
    });

    test('rejects a body that was changed after signing', () async {
      final signedBody = utf8.encode(jsonEncode(_message('m3').toSyncJson()));
      final otherBody = utf8.encode(jsonEncode(_message('evil').toSyncJson()));
      final resp = await http.post(
        url('/api/message'),
        headers: _signed(pin, 'POST', '/api/message', signedBody),
        body: otherBody,
      );
      expect(resp.statusCode, 401);
      expect(received, isEmpty);
    });

    test('rejects requests whose clock is more than 5 minutes off', () async {
      final skewed = LanSyncService(
        clock: () => DateTime.now().add(const Duration(minutes: 10)),
      );
      final (ok, msg) = await skewed.pingPeer(
        targetHost: '127.0.0.1',
        targetPort: port,
        token: pin,
      );
      expect(ok, isFalse);
      expect(msg, contains('clock'));
    });

    test('rejects oversized bodies with 413', () async {
      final big = List<int>.filled(LanSyncService.maxBodyBytes + 1, 0x41);
      final resp = await http.post(
        url('/api/message'),
        headers: _signed(pin, 'POST', '/api/message', big),
        body: big,
      );
      expect(resp.statusCode, 413);
    });

    test('bad JSON gets a generic error without internal details', () async {
      final body = utf8.encode('{not json');
      final resp = await http.post(
        url('/api/message'),
        headers: _signed(pin, 'POST', '/api/message', body),
        body: body,
      );
      expect(resp.statusCode, 400);
      expect(resp.body, isNot(contains('FormatException')));
    });

    test('locks out an address after too many wrong PINs', () async {
      final attacker = LanSyncService();
      for (var i = 0; i < LanSyncService.maxAuthFailures; i++) {
        final (ok, _) = await attacker.pingPeer(
          targetHost: '127.0.0.1',
          targetPort: port,
          token: 'WRONG$i-PIN',
        );
        expect(ok, isFalse);
      }
      // Even the right PIN is refused from that address for now.
      final resp = await http.get(
        url('/api/ping'),
        headers: _signed(pin, 'GET', '/api/ping', const []),
      );
      expect(resp.statusCode, 429);
    });
  });
}
