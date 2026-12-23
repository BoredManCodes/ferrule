// Certificate trust against real TLS servers on this machine.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:ferrule/core/api/itflow_client.dart';
import 'package:ferrule/core/api/server_address.dart';
import 'package:ferrule/core/api/server_trust.dart';
import 'package:ferrule/core/auth/certificate_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemStorage extends FlutterSecureStorage {
  final Map<String, String> data = {};
  _MemStorage();
  @override
  Future<String?> read(
          {required String key,
          AppleOptions? iOptions,
          AndroidOptions? aOptions,
          LinuxOptions? lOptions,
          WebOptions? webOptions,
          AppleOptions? mOptions,
          WindowsOptions? wOptions}) async =>
      data[key];
  @override
  Future<void> write(
          {required String key,
          required String? value,
          AppleOptions? iOptions,
          AndroidOptions? aOptions,
          LinuxOptions? lOptions,
          WebOptions? webOptions,
          AppleOptions? mOptions,
          WindowsOptions? wOptions}) async =>
      data[key] = value!;
  @override
  Future<void> delete(
          {required String key,
          AppleOptions? iOptions,
          AndroidOptions? aOptions,
          LinuxOptions? lOptions,
          WebOptions? webOptions,
          AppleOptions? mOptions,
          WindowsOptions? wOptions}) async =>
      data.remove(key);
}

class _Server {
  final HttpServer http;
  final List<String> bodies = [];
  _Server(this.http) {
    http.listen((r) async {
      bodies.add(await utf8.decodeStream(r));
      r.response.headers.contentType = ContentType.json;
      r.response.write('{"success":"True","data":[]}');
      await r.response.close();
    });
  }
  static Future<_Server> start(String cert, {int port = 0}) async =>
      _Server(await HttpServer.bindSecure(
          '127.0.0.1',
          port,
          SecurityContext()
            ..useCertificateChain('test/certs/$cert.pem')
            ..usePrivateKey('test/certs/$cert.key.pem')));
  String get url => 'https://127.0.0.1:${http.port}';
}

/// SHA-256 of the first certificate in the file (the server's own).
String _fingerprint(String cert) {
  final pem = File('test/certs/$cert.pem').readAsStringSync();
  final b64 = pem
      .split('-----BEGIN CERTIFICATE-----')[1]
      .split('-----END CERTIFICATE-----')[0]
      .replaceAll(RegExp(r'\s'), '');
  return sha256.convert(base64.decode(b64)).toString();
}

final _refused = throwsA(isA<DioException>()
    .having((e) => e.type, 'type', DioExceptionType.badCertificate)
    .having((e) => e.error, 'error', isA<UntrustedCertificate>()));

void main() {
  group('connections', () {
    late _MemStorage storage;
    late List<UntrustedCertificate> asked;
    late bool answer;
    final servers = <_Server>[];

    Future<_Server> start(String cert, {int port = 0}) async {
      final s = await _Server.start(cert, port: port);
      servers.add(s);
      return s;
    }

    setUp(() {
      HttpOverrides.global = null; // flutter_test fakes HTTP otherwise
      storage = _MemStorage();
      ServerTrust.debugUseStorage(storage);
      asked = [];
      answer = true;
      ServerTrust.prompt = (c) async {
        asked.add(c);
        return answer;
      };
    });
    tearDown(() async {
      ServerTrust.prompt = null;
      for (final s in servers) {
        await s.http.close(force: true);
      }
      servers.clear();
    });

    for (final cert in ['self', 'chain']) {
      test('$cert: asks once, then remembers across restarts', () async {
        final s = await start(cert);
        await ServerTrust.dio().get('${s.url}/');
        expect(asked.single.fingerprint, _fingerprint(cert));
        expect(asked.single.changed, isFalse);

        ServerTrust.debugUseStorage(storage);
        await ServerTrust.dio().get('${s.url}/');
        expect(asked.length, 1);
        expect(s.bodies.length, 2);
      });
    }

    test('cancel sends nothing, and only Connect asks again', () async {
      final s = await start('self');
      answer = false;
      final dio = ServerTrust.dio();
      await expectLater(dio.post('${s.url}/', data: 'secret'), _refused);
      await expectLater(dio.post('${s.url}/', data: 'secret'), _refused);
      expect(asked.length, 1);
      ServerTrust.askAgain();
      await expectLater(dio.post('${s.url}/', data: 'secret'), _refused);
      expect(asked.length, 2);
      expect(s.bodies, isEmpty);
    });

    test('no UI refuses', () async {
      final s = await start('self');
      ServerTrust.prompt = null;
      await expectLater(ServerTrust.dio().get('${s.url}/'), _refused);
      expect(s.bodies, isEmpty);
    });

    test('a changed certificate is blocked and flagged', () async {
      final first = await start('self');
      final port = first.http.port;
      await ServerTrust.dio().get('${first.url}/');
      await first.http.close(force: true);

      final second = await start('other', port: port);
      answer = false;
      await expectLater(ServerTrust.dio().get('${second.url}/'), _refused);
      expect(asked.last.changed, isTrue);
      expect(second.bodies, isEmpty);
      expect(await ServerTrust.fingerprintFor(second.url), _fingerprint('self'));
    });

    test('requests at the same time share one question', () async {
      final s = await start('self');
      final dio = ServerTrust.dio();
      await Future.wait([for (var i = 0; i < 4; i++) dio.get('${s.url}/$i')]);
      expect(asked.length, 1);
      expect(s.bodies.length, 4);
    });

    test('a form post goes out whole after approval', () async {
      final s = await start('self');
      await ServerTrust.dio().post('${s.url}/',
          data: FormData.fromMap({'email': 'tech@example.com'}));
      expect(s.bodies.single, contains('tech@example.com'));
    });

    test('trust covers one port only, and sign out forgets it', () async {
      final a = await start('self');
      final b = await start('self');
      await ServerTrust.dio().get('${a.url}/');
      await ServerTrust.dio().get('${b.url}/');
      expect(asked.length, 2);
      await ServerTrust.clearAll();
      expect(storage.data, isEmpty);
      await ServerTrust.dio().get('${a.url}/');
      expect(asked.length, 3);
      expect(asked.last.changed, isFalse);
    });

    test('a setup code fingerprint skips the question', () async {
      final s = await start('chain');
      await ServerTrust.trust(s.url, _fingerprint('chain'));
      await ServerTrust.dio().get('${s.url}/');
      expect(asked, isEmpty);
    });

    test('plain http still works', () async {
      final h = await HttpServer.bind('127.0.0.1', 0);
      h.listen((r) => r.response
        ..write('ok')
        ..close());
      final r = await ServerTrust.dio().get('http://127.0.0.1:${h.port}/');
      expect(r.data, 'ok');
      await h.close(force: true);
    });

    group('address typed without a scheme', () {
      late List<String> httpAsked;
      late bool allowHttp;
      Future<String?> resolve(String typed) =>
          resolveServerAddress(typed, confirmHttp: (s) async {
            httpAsked.add(s);
            return allowHttp;
          });
      setUp(() {
        httpAsked = [];
        allowHttp = false;
      });

      test('uses https when the server answers it', () async {
        final s = await start('self');
        expect(await resolve('127.0.0.1:${s.http.port}/'), s.url);
        expect(asked.length, 1);
        expect(httpAsked, isEmpty);
      });

      test('a refused certificate never leads to http', () async {
        final s = await start('self');
        answer = false;
        await expectLater(resolve('127.0.0.1:${s.http.port}'), _refused);
        expect(httpAsked, isEmpty);
        expect(s.bodies, isEmpty);
      });

      test('asks before http, and sends nothing until then', () async {
        var hits = 0;
        final h = await HttpServer.bind('127.0.0.1', 0);
        h.listen((r) {
          hits++;
          r.response.close();
        });
        final typed = '127.0.0.1:${h.port}';
        expect(await resolve(typed), isNull);
        allowHttp = true;
        expect(await resolve(typed), 'http://$typed');
        expect(httpAsked, [typed, typed]);
        expect(hits, 0);
        await h.close(force: true);
      });

      test('asks when nothing is listening on https', () async {
        final s = await HttpServer.bind('127.0.0.1', 0);
        final typed = '127.0.0.1:${s.port}';
        await s.close(force: true);
        expect(await resolve(typed), isNull);
        expect(httpAsked, [typed]);
      });

      test('a typed scheme is kept', () async {
        expect(await resolve(' http://10.0.0.5/ '), 'http://10.0.0.5');
        expect(await resolve('https://itflow.lan/x/'), 'https://itflow.lan/x');
        expect(httpAsked, isEmpty);
      });
    });

    test('the API client says why it stopped', () async {
      final s = await start('self');
      answer = false;
      await expectLater(
          ItflowClient(baseUrl: s.url, apiKey: 'k').get('clients', 'read'),
          throwsA(predicate((e) => '$e'.contains('isn\'t trusted'))));
      expect(s.bodies, isEmpty);
    });
  });

  group('dialog', () {
    Future<bool?> run(WidgetTester tester,
        {required bool changed, required String tap}) async {
      bool? result;
      final cert = UntrustedCertificate(
        host: 'itflow.lan',
        port: 8443,
        fingerprint: '4fa2${'0' * 60}',
        issuer: '/CN=itflow.lan',
        expires: DateTime.utc(2027, 3, 1, 12),
        changed: changed,
      );
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await showCertificateDialog(context, cert),
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.textContaining('itflow.lan:8443'), findsOneWidget);
      expect(find.textContaining('4F:A2:00'), findsOneWidget);
      expect(find.text('Certificate has changed'),
          changed ? findsOneWidget : findsNothing);
      await tester.tap(find.text(tap));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      return result;
    }

    for (final (tap, want) in [('Cancel', false), ('Use http anyway', true)]) {
      testWidgets('http warning: $tap', (tester) async {
        bool? result;
        await tester.pumpWidget(MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await showHttpWarningDialog(context, '10.0.0.5'),
              child: const Text('go'),
            ),
          ),
        ));
        await tester.tap(find.text('go'));
        await tester.pumpAndSettle();
        expect(find.textContaining('10.0.0.5'), findsOneWidget);
        await tester.tap(find.text(tap));
        await tester.pumpAndSettle();
        expect(result, want);
      });
    }

    testWidgets('trust', (t) async {
      expect(await run(t, changed: false, tap: 'Trust this certificate'), true);
    });
    testWidgets('cancel on a changed certificate', (t) async {
      expect(await run(t, changed: true, tap: 'Cancel'), false);
    });
  });
}
