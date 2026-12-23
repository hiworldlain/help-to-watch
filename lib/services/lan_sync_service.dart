import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../models/captured_message.dart';

/// Local Wi-Fi (LAN) Sync Bridge allowing Android to forward WeChat, QQ,
/// WhatsApp, Instagram, Facebook, and Email messages directly to the Windows PC
/// over the local network with a shared Pairing PIN (zero cloud cost, 100% private).
///
/// Security model (protocol v1):
/// * The pairing PIN is never sent over the network. Every request carries an
///   HMAC-SHA256 signature keyed with the PIN over the method, path, a
///   timestamp, a random nonce and the SHA-256 of the body.
/// * Requests older or newer than [maxClockSkew] and repeated nonces are
///   rejected, so a captured request cannot be replayed.
/// * Request bodies are capped at [maxBodyBytes].
/// * After [maxAuthFailures] failed signatures from one address within
///   [authFailureWindow], that address is locked out until the window ends.
/// * Error responses never include internal exception text.
///
/// The transport is still plain HTTP, so message contents are readable by
/// anyone sniffing the same network, and a sniffer who captures one signed
/// request could try to guess the PIN offline. Long random PINs (see
/// [generatePairingPin]) make that guessing expensive.
class LanSyncService {
  LanSyncService({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  /// The PIN that v1.1.0 and earlier shipped as the default on every install.
  /// It is public knowledge, so it is treated as "no PIN set".
  static const String legacyDefaultPin = '847291';

  /// Shortest PIN the app accepts.
  static const int minPinLength = 6;

  /// Length of PINs created by [generatePairingPin].
  static const int generatedPinLength = 10;

  /// Upper-case letters and digits without look-alikes (0/O, 1/I/L).
  static const String _pinAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  static const int maxBodyBytes = 64 * 1024;
  static const Duration maxClockSkew = Duration(minutes: 5);
  static const int maxAuthFailures = 10;
  static const Duration authFailureWindow = Duration(minutes: 10);
  static const int _maxNonceCacheSize = 5000;

  static const String _headerTimestamp = 'x-htw-timestamp';
  static const String _headerNonce = 'x-htw-nonce';
  static const String _headerSignature = 'x-htw-signature';
  static const String _legacyHeaderToken = 'x-htw-token';

  final DateTime Function() _now;

  HttpServer? _server;
  String _activeKey = '';
  int _activePort = 58721;
  bool get isServerRunning => _server != null;
  int get activePort => _activePort;

  /// Nonces seen recently, mapped to the time they expire from the cache.
  final Map<String, DateTime> _seenNonces = {};

  /// Failed authentication attempts per remote address.
  final Map<String, List<DateTime>> _authFailures = {};

  /// Callback invoked whenever a remote device pushes a new message.
  Future<void> Function(CapturedMessage message)? onMessageReceived;

  // -------------------- PIN helpers --------------------

  /// Creates a random pairing PIN from a cryptographically secure source.
  static String generatePairingPin({int length = generatedPinLength}) {
    final rng = Random.secure();
    return List.generate(
      length,
      (_) => _pinAlphabet[rng.nextInt(_pinAlphabet.length)],
    ).join();
  }

  /// Whether [pin] is acceptable for pairing: long enough and not the
  /// publicly known legacy default.
  static bool isUsablePin(String pin) {
    final normalized = normalizePin(pin);
    return normalized.length >= minPinLength &&
        normalized != legacyDefaultPin;
  }

  /// PINs are compared without surrounding whitespace and case-insensitively,
  /// so a PIN typed on a phone keyboard in lower case still matches.
  static String normalizePin(String pin) => pin.trim().toUpperCase();

  // -------------------- Request signing --------------------

  /// Signature over one request. Both sides compute it the same way.
  static String computeSignature({
    required String pin,
    required String method,
    required String path,
    required String timestamp,
    required String nonce,
    required List<int> body,
  }) {
    final bodyHash = sha256.convert(body).toString();
    final canonical =
        ['htw-v1', method.toUpperCase(), path, timestamp, nonce, bodyHash]
            .join('\n');
    final hmac = Hmac(sha256, utf8.encode(normalizePin(pin)));
    return hmac.convert(utf8.encode(canonical)).toString();
  }

  Map<String, String> _signedHeaders({
    required String pin,
    required String method,
    required String path,
    required List<int> body,
  }) {
    final timestamp = '${_now().millisecondsSinceEpoch}';
    final rng = Random.secure();
    final nonce = List.generate(16, (_) => rng.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return {
      'X-HTW-Timestamp': timestamp,
      'X-HTW-Nonce': nonce,
      'X-HTW-Signature': computeSignature(
        pin: pin,
        method: method,
        path: path,
        timestamp: timestamp,
        nonce: nonce,
        body: body,
      ),
    };
  }

  // -------------------- Server --------------------

  /// Starts the local HTTP receiver server on `0.0.0.0:[port]`.
  ///
  /// Refuses to start without a usable PIN, so the receiver is never open
  /// to everyone on the network.
  Future<(bool ok, String message)> startServer({
    required int port,
    required String token,
    bool zh = false,
  }) async {
    await stopServer();
    if (!isUsablePin(token)) {
      return (
        false,
        zh
            ? '配对 PIN 码至少需要 $minPinLength 位，请先设置 PIN'
            : 'Set a pairing PIN of at least $minPinLength characters first',
      );
    }
    _activeKey = normalizePin(token);
    _activePort = port;
    _seenNonces.clear();
    _authFailures.clear();
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
      _server!.listen(_handleRequest);
      return (
        true,
        zh ? '局域网接收服务已启动（端口 $port）' : 'LAN Sync receiver running on port $port',
      );
    } catch (e) {
      _server = null;
      return (
        false,
        zh ? '无法启动端口 $port：$e' : 'Failed to bind port $port: $e',
      );
    }
  }

  Future<void> stopServer() async {
    try {
      await _server?.close(force: true);
    } catch (_) {}
    _server = null;
  }

  Future<void> _reply(
    HttpRequest request,
    int status,
    Map<String, Object?> body,
  ) async {
    try {
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
      await request.response.close();
    } catch (_) {}
  }

  String _remoteKey(HttpRequest request) =>
      request.connectionInfo?.remoteAddress.address ?? 'unknown';

  bool _isLockedOut(String remote, DateTime now) {
    final failures = _authFailures[remote];
    if (failures == null) return false;
    failures.removeWhere((t) => now.difference(t) > authFailureWindow);
    if (failures.isEmpty) {
      _authFailures.remove(remote);
      return false;
    }
    return failures.length >= maxAuthFailures;
  }

  void _recordAuthFailure(String remote, DateTime now) {
    // Bound memory if many addresses fail.
    if (_authFailures.length > 1000 && !_authFailures.containsKey(remote)) {
      _authFailures.remove(_authFailures.keys.first);
    }
    (_authFailures[remote] ??= []).add(now);
  }

  /// Returns true if the nonce has not been seen within the replay window,
  /// and remembers it.
  bool _acceptNonce(String nonce, DateTime now) {
    _seenNonces.removeWhere((_, expiry) => expiry.isBefore(now));
    if (_seenNonces.containsKey(nonce)) return false;
    if (_seenNonces.length >= _maxNonceCacheSize) {
      _seenNonces.remove(_seenNonces.keys.first);
    }
    _seenNonces[nonce] = now.add(maxClockSkew * 2);
    return true;
  }

  /// Reads the body, or returns null if it is larger than [maxBodyBytes].
  Future<Uint8List?> _readBody(HttpRequest request) async {
    if (request.contentLength > maxBodyBytes) return null;
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request) {
      builder.add(chunk);
      if (builder.length > maxBodyBytes) return null;
    }
    return builder.takeBytes();
  }

  /// Checks the request signature. Returns null if valid, or an error code.
  String? _verify(HttpRequest request, List<int> body, DateTime now) {
    final timestamp = request.headers.value(_headerTimestamp)?.trim() ?? '';
    final nonce = request.headers.value(_headerNonce)?.trim() ?? '';
    final signature =
        request.headers.value(_headerSignature)?.trim().toLowerCase() ?? '';
    if (timestamp.isEmpty || nonce.isEmpty || signature.isEmpty) {
      return 'missing_signature';
    }
    if (nonce.length < 16 || nonce.length > 128) return 'bad_signature';

    final ts = int.tryParse(timestamp);
    if (ts == null) return 'bad_signature';
    final skew = now.difference(DateTime.fromMillisecondsSinceEpoch(ts)).abs();
    if (skew > maxClockSkew) return 'clock_skew';

    final expected = computeSignature(
      pin: _activeKey,
      method: request.method,
      path: request.uri.path,
      timestamp: timestamp,
      nonce: nonce,
      body: body,
    );
    if (!_constantTimeEquals(expected, signature)) return 'bad_signature';
    if (!_acceptNonce(nonce, now)) return 'replay';
    return null;
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final now = _now();
      final remote = _remoteKey(request);

      if (_isLockedOut(remote, now)) {
        await _reply(request, HttpStatus.tooManyRequests, {
          'ok': false,
          'error': 'too_many_attempts',
        });
        return;
      }

      final body = await _readBody(request);
      if (body == null) {
        await _reply(request, HttpStatus.requestEntityTooLarge, {
          'ok': false,
          'error': 'body_too_large',
        });
        return;
      }

      final authError = _verify(request, body, now);
      if (authError != null) {
        if (authError == 'missing_signature' &&
            request.headers.value(_legacyHeaderToken) != null) {
          // A v1.1.0-or-older device that still sends the PIN in clear text.
          await _reply(request, HttpStatus.upgradeRequired, {
            'ok': false,
            'error': 'update_required',
          });
          return;
        }
        if (authError != 'clock_skew') _recordAuthFailure(remote, now);
        await _reply(request, HttpStatus.unauthorized, {
          'ok': false,
          'error': authError == 'clock_skew' ? 'clock_skew' : 'unauthorized',
        });
        return;
      }

      if (request.method == 'GET' && request.uri.path == '/api/ping') {
        await _reply(request, HttpStatus.ok, {
          'ok': true,
          'app': 'help_to_watch',
          'protocol': 1,
          'platform': Platform.operatingSystem,
          'timestamp': now.millisecondsSinceEpoch,
        });
        return;
      }

      if (request.method == 'POST' && request.uri.path == '/api/message') {
        final CapturedMessage msg;
        try {
          final map = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
          msg = CapturedMessage.fromSyncJson(map);
        } catch (_) {
          await _reply(request, HttpStatus.badRequest, {
            'ok': false,
            'error': 'bad_request',
          });
          return;
        }
        if (onMessageReceived != null) {
          await onMessageReceived!(msg);
        }
        await _reply(request, HttpStatus.ok, {'ok': true, 'received': msg.id});
        return;
      }

      await _reply(request, HttpStatus.notFound, {
        'ok': false,
        'error': 'not_found',
      });
    } catch (_) {
      await _reply(request, HttpStatus.internalServerError, {
        'ok': false,
        'error': 'internal_error',
      });
    }
  }

  // -------------------- Client --------------------

  /// Pushes a captured message from Android (or another peer) to the target PC over LAN.
  Future<bool> pushMessage({
    required String targetHost,
    required int targetPort,
    required String token,
    required CapturedMessage message,
  }) async {
    final host = targetHost.trim();
    if (host.isEmpty || !isUsablePin(token)) return false;
    try {
      const path = '/api/message';
      final uri = Uri.parse('http://$host:$targetPort$path');
      final body = utf8.encode(jsonEncode(message.toSyncJson()));
      final resp = await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              ..._signedHeaders(
                pin: token,
                method: 'POST',
                path: path,
                body: body,
              ),
            },
            body: body,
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
      return (false, zh ? '请输入电脑的局域网 IP 地址' : 'Please enter the PC LAN IP address');
    }
    if (!isUsablePin(token)) {
      return (
        false,
        zh
            ? '配对 PIN 码至少需要 $minPinLength 位'
            : 'The pairing PIN must be at least $minPinLength characters',
      );
    }
    try {
      const path = '/api/ping';
      final uri = Uri.parse('http://$host:$targetPort$path');
      final resp = await http
          .get(
            uri,
            headers: _signedHeaders(
              pin: token,
              method: 'GET',
              path: path,
              body: const [],
            ),
          )
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final plat = data['platform'] ?? 'peer';
        return (
          true,
          zh ? '局域网连接成功！目标设备：$plat' : 'LAN Sync connected! Peer platform: $plat',
        );
      }
      String? error;
      try {
        error = (jsonDecode(resp.body) as Map<String, dynamic>)['error']
            as String?;
      } catch (_) {}
      if (resp.statusCode == 401 && error == 'clock_skew') {
        return (
          false,
          zh
              ? '两台设备的时间相差超过 5 分钟，请校准系统时间'
              : 'Device clocks differ by more than 5 minutes. Fix the time on both devices.',
        );
      }
      if (resp.statusCode == 401) {
        return (false, zh ? '配对 PIN 码不匹配' : 'Pairing PIN mismatch (401)');
      }
      if (resp.statusCode == 429) {
        return (
          false,
          zh
              ? '错误尝试次数过多，请 10 分钟后再试'
              : 'Too many wrong PIN attempts. Try again in 10 minutes.',
        );
      }
      return (false, 'HTTP ${resp.statusCode}');
    } catch (e) {
      return (
        false,
        zh ? '无法连接到 $host:$targetPort（请确保在同一 Wi-Fi 且防火墙允许）' : 'Cannot reach $host:$targetPort ($e)',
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
