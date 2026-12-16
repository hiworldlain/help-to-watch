import 'package:flutter_test/flutter_test.dart';
import 'package:help_to_watch/models/app_settings.dart';
import 'package:help_to_watch/models/email_account.dart';
import 'package:help_to_watch/services/app_controller.dart';
import 'package:help_to_watch/services/database_service.dart';
import 'package:help_to_watch/services/lan_sync_service.dart';
import 'package:help_to_watch/services/secret_store.dart';

EmailAccount _account(String password) => EmailAccount(
      id: 'acc1',
      providerId: 'gmail',
      displayName: 'Work',
      email: 'me@example.com',
      password: password,
      imapHost: 'imap.gmail.com',
    );

void main() {
  group('LAN Sync PIN', () {
    test('generated PINs are 6 random digits', () {
      final pins = {for (var i = 0; i < 20; i++) LanSyncService.generateToken()};
      expect(pins.every((p) => RegExp(r'^\d{6}$').hasMatch(p)), isTrue);
      expect(pins.length, greaterThan(1));
    });

    test('the old shared default, empty and short PINs are refused', () async {
      final server = LanSyncService();
      for (final bad in ['', '1234', LanSyncService.legacyDefaultToken]) {
        final (ok, _) = await server.startServer(port: 58799, token: bad);
        expect(ok, isFalse, reason: 'PIN "$bad" should be refused');
      }
      expect(server.isServerRunning, isFalse);
    });

    test('an address is locked out after too many wrong PINs', () async {
      final server = LanSyncService();
      const port = 58798;
      final (started, _) = await server.startServer(port: port, token: '539204');
      expect(started, isTrue);
      try {
        for (var i = 0; i < LanSyncService.maxFailedAttempts; i++) {
          await server.pingPeer(targetHost: '127.0.0.1', targetPort: port, token: '000000');
        }
        // Even the right PIN is now refused from this address.
        final (ok, msg) = await server.pingPeer(
          targetHost: '127.0.0.1',
          targetPort: port,
          token: '539204',
        );
        expect(ok, isFalse);
        expect(msg, contains('Too many'));
      } finally {
        await server.stopServer();
      }
    });

    test('new installs get a random PIN instead of the shared default', () async {
      final c = AppController();
      await c.init(inMemory: true);
      expect(LanSyncService.isUsableToken(c.settings.lanSyncToken), isTrue);
      c.dispose();
    });
  });

  group('Secrets stay out of the database', () {
    test('existing plain-text password and API keys move to secure storage', () async {
      final db = DatabaseService()..openInMemory();
      db.saveSettings(const AppSettings(aiApiKey: 'sk-ai', ttsApiKey: 'sk-tts'));
      db.upsertEmailAccount(_account('app-password'));
      final store = MemorySecretStore();

      final c = AppController(db: db, secrets: store);
      await c.init(inMemory: true);

      // The app still sees them...
      expect(c.settings.aiApiKey, 'sk-ai');
      expect(c.settings.ttsApiKey, 'sk-tts');
      expect(c.emailAccounts.single.password, 'app-password');
      // ...but the database no longer holds them.
      expect(db.loadSettings().aiApiKey, isEmpty);
      expect(db.loadSettings().ttsApiKey, isEmpty);
      expect(db.getEmailAccounts().single.password, isEmpty);
      expect(store.values[SecretStore.aiApiKey], 'sk-ai');
      expect(store.values[SecretStore.emailPasswordKey('acc1')], 'app-password');
      c.dispose();
    });

    test('saving settings and accounts never writes secrets to the database', () async {
      final store = MemorySecretStore();
      final c = AppController(secrets: store);
      await c.init(inMemory: true);

      await c.updateSettings(c.settings.copyWith(aiApiKey: 'sk-new'));
      await c.saveEmailAccount(_account('pw-2'));

      expect(c.db.loadSettings().aiApiKey, isEmpty);
      expect(c.db.getEmailAccounts().single.password, isEmpty);
      expect(c.settings.aiApiKey, 'sk-new');
      expect(c.emailAccounts.single.password, 'pw-2');

      await c.deleteEmailAccount('acc1');
      expect(store.values.containsKey(SecretStore.emailPasswordKey('acc1')), isFalse);
      c.dispose();
    });
  });
}
