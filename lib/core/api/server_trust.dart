import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A server whose certificate the device can't verify and nobody approved.
class UntrustedCertificate implements IOException {
  final String host;
  final int port;

  /// SHA-256 of the server's own certificate, lowercase hex.
  final String fingerprint;
  final String issuer;
  final DateTime expires;

  /// True when another certificate was approved for this server before.
  final bool changed;

  const UntrustedCertificate({
    required this.host,
    required this.port,
    required this.fingerprint,
    required this.issuer,
    required this.expires,
    required this.changed,
  });

  String get message => changed
      ? 'The certificate for $host has changed and hasn\'t been trusted. '
          'Nothing was sent. Try again in a minute to review it.'
      : 'The certificate for $host isn\'t trusted, so nothing was sent.';

  @override
  String toString() => message;
}

/// Asks the person whether to trust [cert]. True means yes.
typedef TrustPrompt = Future<bool> Function(UntrustedCertificate cert);

/// Certificates people approved for their own ITFlow server (self-signed or
/// from a private CA). One exact certificate per host and port; anything
/// that verifies normally never gets here.
class ServerTrust {
  ServerTrust._();

  static const _storageKey = 'trusted_certificates';
  static const _muteFor = Duration(minutes: 1);

  /// Set by the app once a navigator is up. Null means no UI, so an
  /// unknown certificate is refused.
  static TrustPrompt? prompt;

  static FlutterSecureStorage _storage = const FlutterSecureStorage();
  static Future<Map<String, String>>? _pins;
  static final Map<String, Future<bool>> _asking = {};
  static final Map<String, DateTime> _declined = {};

  static void debugUseStorage(FlutterSecureStorage storage) {
    _storage = storage;
    _pins = null;
    _asking.clear();
    _declined.clear();
  }

  static String _key(String host, int port) => '${host.toLowerCase()}:$port';

  static Future<Map<String, String>> _load() => _pins ??= () async {
        try {
          final raw = await _storage.read(key: _storageKey);
          if (raw != null) {
            return (jsonDecode(raw) as Map).cast<String, String>();
          }
        } catch (_) {}
        return <String, String>{};
      }();

  static Future<void> _pin(String key, String fingerprint) async {
    final pins = await _load();
    pins[key] = fingerprint;
    try {
      await _storage.write(key: _storageKey, value: jsonEncode(pins));
    } catch (_) {}
  }

  /// The approved fingerprint for [url]'s server, if there is one.
  static Future<String?> fingerprintFor(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.isScheme('https')) return null;
    return (await _load())[_key(uri.host, uri.port)];
  }

  /// Trusts [fingerprint] for [url]'s server without asking (setup codes).
  static Future<void> trust(String url, String fingerprint) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.isScheme('https')) return;
    await _pin(_key(uri.host, uri.port), fingerprint);
  }

  /// Lets a certificate that was just turned down be asked about again.
  static void askAgain() => _declined.clear();

  /// Forgets every approved certificate (sign out).
  static Future<void> clearAll() async {
    _pins = Future.value(<String, String>{});
    _declined.clear();
    try {
      await _storage.delete(key: _storageKey);
    } catch (_) {}
  }

  static Dio dio() => Dio()..httpClientAdapter = _TrustAdapter();

  /// Requests that hit the same certificate together share one question.
  static Future<bool> _ask(UntrustedCertificate cert) {
    final key = _key(cert.host, cert.port);
    final id = '$key ${cert.fingerprint}';
    return _asking[id] ??= () async {
      final ask = prompt;
      if (ask == null) return false;
      final declined = _declined[id];
      if (declined != null && DateTime.now().difference(declined) < _muteFor) {
        return false;
      }
      final yes = await ask(cert);
      if (yes) {
        await _pin(key, cert.fingerprint);
      } else {
        _declined[id] = DateTime.now();
      }
      return yes;
    }()
        .whenComplete(() {
      _asking.remove(id);
    });
  }

  static Future<ConnectionTask<Socket>> _connect(
      Uri uri, String? proxyHost, int? proxyPort) async {
    if (proxyHost != null) return Socket.startConnect(proxyHost, proxyPort!);
    if (!uri.isScheme('https')) return Socket.startConnect(uri.host, uri.port);

    // Let the handshake finish so the server's own certificate can be read
    // (the callback may only be given its CA), then check it before the
    // socket is handed over. No request has been written at that point.
    var verified = true;
    final task = await SecureSocket.startConnect(
      uri.host,
      uri.port,
      onBadCertificate: (_) {
        verified = false;
        return true;
      },
    );
    Future<Socket> checked() async {
      final socket = await task.socket;
      if (verified) return socket;
      try {
        final cert = socket.peerCertificate!;
        final fingerprint = sha256.convert(cert.der).toString();
        final pinned = (await _load())[_key(uri.host, uri.port)];
        if (pinned == fingerprint) return socket;
        throw UntrustedCertificate(
          host: uri.host,
          port: uri.port,
          fingerprint: fingerprint,
          issuer: cert.issuer,
          expires: cert.endValidity,
          changed: pinned != null,
        );
      } catch (_) {
        socket.destroy();
        rethrow;
      }
    }

    return ConnectionTask.fromSocket(checked(), task.cancel);
  }
}

class _TrustAdapter implements HttpClientAdapter {
  final _inner = IOHttpClientAdapter(
    createHttpClient: () => HttpClient()
      ..idleTimeout = const Duration(seconds: 3)
      ..connectionFactory = ServerTrust._connect,
  );

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    try {
      return await _inner.fetch(options, requestStream, cancelFuture);
    } on UntrustedCertificate catch (e) {
      if (!await ServerTrust._ask(e)) throw _refused(options, e);
    }
    // The connection was dropped before the body was read, so the same
    // stream can go out now.
    try {
      return await _inner.fetch(options, requestStream, cancelFuture);
    } on UntrustedCertificate catch (e) {
      throw _refused(options, e);
    }
  }

  DioException _refused(RequestOptions options, UntrustedCertificate e) =>
      DioException(
        requestOptions: options,
        type: DioExceptionType.badCertificate,
        error: e,
        message: e.message,
      );

  @override
  void close({bool force = false}) => _inner.close(force: force);
}
