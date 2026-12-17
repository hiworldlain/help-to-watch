import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../models/captured_message.dart';

/// Local Wi-Fi (LAN) Sync Bridge allowing Android to forward WeChat, QQ,
/// WhatsApp, Instagram, Facebook, and Email messages directly to the Windows PC
/// over the local network with a shared Pairing PIN (zero cloud cost, 100% private).
class LanSyncService {
  /// The PIN every install shipped with up to v1.1.0. It is public, so it is
  /// never accepted by the receiver and is replaced on first launch.
  static const String legacyDefaultToken = '847291';
  static const int minTokenLength = 6;

  /// Wrong PINs allowed from one address before it is locked out.
  static const int maxFailedAttempts = 5;
  static const Duration lockoutDuration = Duration(minutes: 10);

  /// A fresh random 6-digit pairing PIN.
  static String generateToken() {
    final rnd = Random.secure();
    return List.generate(6, (_) => rnd.nextInt(10)).join();
  }

  /// Whether [token] is strong enough to protect the receiver.
  static bool isUsableToken(String token) {
    final t = token.trim();
    return t.length >= minTokenLength && t != legacyDefaultToken;
  }

  final Map<String, int> _failedAttempts = {};
  final Map<String, DateTime> _lockedUntil = {};

  HttpServer? _server;
  String _activeToken = '';
  int _activePort = 58721;
  bool get isServerRunning => _server != null;
  int get activePort => _activePort;

  /// Callback invoked whenever a remote device pushes a new message.
  Future<void> Function(CapturedMessage message)? onMessageReceived;

  /// Starts the local HTTP receiver server on `0.0.0.0:[port]`.
  Future<(bool ok, String message)> startServer({
    required int port,
    required String token,
    bool zh = false,
  }) async {
    await stopServer();
    if (!isUsableToken(token)) {
      return (
        false,
        zh
            ? '配对 PIN 至少需要 $minTokenLength 位，且不能使用旧的默认 PIN'
            : 'The pairing PIN must be at least $minTokenLength characters and not the old default PIN',
      );
    }
    _activeToken = token.trim();
    _activePort = port;
    _failedAttempts.clear();
    _lockedUntil.clear();
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
      _server!.listen(_handleRequest);
      return (
        true,
        zh ? '局域网接收服务已启动（端口 $port）' : 'LAN Sync receiver running on port $port',
      );
    } catch (e) {
      _server = null;
      return (false, zh ? '无法启动端口 $port：$e' : 'Failed to bind port $port: $e');
    }
  }

  Future<void> stopServer() async {
    try {
      await _server?.close(force: true);
    } catch (_) {}
    _server = null;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      // Authenticate every endpoint using the shared pairing PIN, and lock out
      // an address that keeps guessing.
      final remote = request.connectionInfo?.remoteAddress.address ?? 'unknown';
      final lockedUntil = _lockedUntil[remote];
      if (lockedUntil != null && DateTime.now().isBefore(lockedUntil)) {
        request.response
          ..statusCode = HttpStatus.tooManyRequests
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'ok': false,
              'error': 'Too many wrong PINs, try again later',
            }),
          );
        await request.response.close();
        return;
      }
      final headerToken = request.headers.value('x-htw-token')?.trim() ?? '';
      if (!tokensMatch(headerToken, _activeToken)) {
        final fails = (_failedAttempts[remote] ?? 0) + 1;
        _failedAttempts[remote] = fails;
        if (fails >= maxFailedAttempts) {
          _lockedUntil[remote] = DateTime.now().add(lockoutDuration);
          _failedAttempts.remove(remote);
        }
        request.response
          ..statusCode = HttpStatus.unauthorized
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'ok': false, 'error': 'Invalid pairing PIN'}));
        await request.response.close();
        return;
      }
      _failedAttempts.remove(remote);

      if (request.method == 'GET' && request.uri.path == '/api/ping') {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'ok': true,
              'app': 'help_to_watch',
              'platform': Platform.operatingSystem,
              'timestamp': DateTime.now().millisecondsSinceEpoch,
            }),
          );
        await request.response.close();
        return;
      }

      if (request.method == 'POST' && request.uri.path == '/api/message') {
        final rawBody = await utf8.decoder.bind(request).join();
        final map = jsonDecode(rawBody) as Map<String, dynamic>;
        final msg = CapturedMessage.fromSyncJson(map);
        if (onMessageReceived != null) {
          await onMessageReceived!(msg);
        }
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'ok': true, 'received': msg.id}));
        await request.response.close();
        return;
      }

      request.response
        ..statusCode = HttpStatus.notFound
        ..write('Not Found');
      await request.response.close();
    } catch (e) {
      try {
        request.response
          ..statusCode = HttpStatus.internalServerError
          ..write(jsonEncode({'ok': false, 'error': '$e'}));
        await request.response.close();
      } catch (_) {}
    }
  }

  /// Constant-time PIN comparison. An empty expected PIN never matches.
  static bool tokensMatch(String given, String expected) {
    if (expected.isEmpty || given.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < expected.length; i++) {
      diff |= given.codeUnitAt(i) ^ expected.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// Pushes a captured message from Android (or another peer) to the target PC over LAN.
  Future<bool> pushMessage({
    required String targetHost,
    required int targetPort,
    required String token,
    required CapturedMessage message,
  }) async {
    final host = targetHost.trim();
    if (host.isEmpty) return false;
    try {
      final uri = Uri.parse('http://$host:$targetPort/api/message');
      final resp = await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'X-HTW-Token': token.trim(),
            },
            body: jsonEncode(message.toSyncJson()),
          )
          .timeout(const Duration(seconds: 4));
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Tests connectivity and PIN pairing against a remote LAN Sync receiver.
  Future<(bool ok, String message)> pingPeer({
    required String targetHost,
    required int targetPort,
    required String token,
    bool zh = false,
  }) async {
    final host = targetHost.trim();
    if (host.isEmpty) {
      return (
        false,
        zh ? '请输入电脑的局域网 IP 地址' : 'Please enter the PC LAN IP address',
      );
    }
    try {
      final uri = Uri.parse('http://$host:$targetPort/api/ping');
      final resp = await http
          .get(uri, headers: {'X-HTW-Token': token.trim()})
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final plat = data['platform'] ?? 'peer';
        return (
          true,
          zh
              ? '局域网连接成功！目标设备：$plat'
              : 'LAN Sync connected! Peer platform: $plat',
        );
      }
      if (resp.statusCode == 401) {
        return (false, zh ? '配对 PIN 码不匹配' : 'Pairing PIN mismatch (401)');
      }
      if (resp.statusCode == 429) {
        return (
          false,
          zh
              ? 'PIN 错误次数过多，请 10 分钟后再试'
              : 'Too many wrong PINs. Try again in 10 minutes.',
        );
      }
      return (false, 'HTTP ${resp.statusCode}');
    } catch (e) {
      return (
        false,
        zh
            ? '无法连接到 $host:$targetPort（请确保在同一 Wi-Fi 且防火墙允许）'
            : 'Cannot reach $host:$targetPort ($e)',
      );
    }
  }

  /// Discovers non-loopback local IPv4 addresses to display on the PC pairing screen.
  static Future<List<String>> getLocalIpv4Addresses() async {
    final addresses = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !addr.address.startsWith('169.254.')) {
            addresses.add(addr.address);
          }
        }
      }
    } catch (_) {}
    return addresses;
  }
}
