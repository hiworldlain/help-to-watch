import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where passwords and API keys live, kept out of the plain SQLite database.
///
/// The real store uses Windows Credential Manager + DPAPI on Windows and the
/// Android Keystore on Android. Tests and in-memory runs use [MemorySecretStore].
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);

  static String emailPasswordKey(String accountId) =>
      'email_password_$accountId';
  static const String aiApiKey = 'ai_api_key';
  static const String ttsApiKey = 'tts_api_key';
}

class PlatformSecretStore implements SecretStore {
  final FlutterSecureStorage _storage;

  PlatformSecretStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class MemorySecretStore implements SecretStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}
