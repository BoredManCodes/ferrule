// The bell feed against a fake ITFlow: sign-in, the feed, and marking.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:ferrule/core/api/api_response.dart';
import 'package:ferrule/core/api/itflow_web_client.dart';
import 'package:ferrule/core/auth/mfa_bridge.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _Server implements HttpClientAdapter {
  bool mfa = false;
  bool expired = false;
  int logins = 0;
  int csrf = 0;
  int refuseMarks = 0;
  final gets = <Uri>[];
  final marks = <String>[];
  Object feed = {'unread_count': 0, 'items': []};

  ResponseBody _html(String b) => ResponseBody.fromString(b, 200, headers: {
        Headers.contentTypeHeader: ['text/html'],
      });
  ResponseBody _json(Object b) =>
      ResponseBody.fromString(jsonEncode(b), 200, headers: {
        Headers.contentTypeHeader: ['application/json'],
      });
  ResponseBody _to(String l) => ResponseBody.fromString('', 302, headers: {
        'location': [l],
      });

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s,
      Future<void>? cancel) async {
    final body = s == null
        ? ''
        : utf8.decode(await s.expand((b) => b).toList(), allowMalformed: true);
    final path = o.uri.path;
    if (path == '/login.php') {
      logins++;
      if (mfa && !body.contains('mfa_login')) {
        return _html('<input name="pending_mfa_token" value="p">');
      }
      expired = false;
      return _to('agent/dashboard.php');
    }
    if (o.method == 'POST') {
      marks.add(body);
      if (refuseMarks > 0) {
        refuseMarks--;
        return _html('Invalid CSRF token');
      }
      return _json({'unread_count': 0});
    }
    gets.add(o.uri);
    if (path == '/agent/ajax.php') {
      if (expired) return _to('/login.php');
      return feed is String ? _html(feed as String) : _json(feed);
    }
    return _html('<input type="hidden" name="csrf_token" value="c${csrf++}">');
  }

  @override
  void close({bool force = false}) {}
}

List<String> _values(String body, String name) => [
      for (final m in RegExp(
              'name="${RegExp.escape(name)}"\\r\\n\\r\\n(.*?)\\r\\n')
          .allMatches(body))
        m.group(1)!,
    ];

void main() {
  late _Server server;
  late ItflowWebClient web;
  late int prompts;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    MfaBridge.debugUseStorage(const FlutterSecureStorage());
    server = _Server();
    web = ItflowWebClient(
        baseUrl: 'https://itflow.test',
        email: 'a@example.com',
        password: 'pw',
        dio: Dio()..httpClientAdapter = server);
    prompts = 0;
    MfaBridge.prompt = ({required String email, String? error}) async {
      prompts++;
      return '123456';
    };
  });

  test('reads the feed, unread or all', () async {
    expect(web.signedIn, isFalse);
    expect(await web.fetchNoticeFeed(), isNotNull);
    expect(web.signedIn, isTrue);
    await web.fetchNoticeFeed(all: true);
    expect(server.gets.map((u) => u.path).toSet(), {'/agent/ajax.php'});
    expect(server.gets[0].queryParameters, {'notifications_feed': '1'});
    expect(server.gets[1].queryParameters,
        {'notifications_feed': '1', 'view': 'all'});
  });

  test('no feed on the server is null', () async {
    for (final body in ['', '<html>old</html>']) {
      server.feed = body;
      expect(await web.fetchNoticeFeed(), isNull);
    }
  });

  test('an expired session signs in once and tries again', () async {
    await web.login();
    server.expired = true;
    expect(await web.fetchNoticeFeed(), isNotNull);
    expect(server.logins, 2);
  });

  test('never signs in when told not to', () async {
    await expectLater(web.fetchNoticeFeed(allowSignIn: false),
        throwsA(isA<ApiException>()));
    expect(server.logins, 0);
    await web.login();
    server.expired = true;
    await expectLater(web.fetchNoticeFeed(allowSignIn: false),
        throwsA(isA<ApiException>()));
    expect(server.logins, 1);
    expect(web.signedIn, isFalse);
  });

  test('two loads at once ask for one 2FA code', () async {
    server.mfa = true;
    await Future.wait([
      web.fetchNoticeFeed(),
      web.fetchAgentHtml('agent/dashboard.php'),
    ]);
    expect(prompts, 1);
  });

  test('marks read, unread and all', () async {
    await web.markNotices([3, 4], read: true);
    await web.markNotices([3], read: false);
    await web.markAllNoticesRead();
    final [a, b, c] = server.marks;
    expect(_values(a, 'notifications_mark'), ['1']);
    expect(_values(a, 'state'), ['read']);
    expect(_values(a, 'ids[]'), ['3', '4']);
    expect(_values(a, 'csrf_token'), ['c0']);
    expect(_values(b, 'state'), ['unread']);
    expect(_values(c, 'all'), ['1']);
    expect(_values(c, 'ids[]'), isEmpty);
  });

  test('a refused mark gets a new token and one more try', () async {
    server.refuseMarks = 1;
    await web.markNotices([3], read: true);
    expect(server.marks.length, 2);
    expect(_values(server.marks[1], 'csrf_token'), ['c1']);

    server.refuseMarks = 2;
    await expectLater(
        web.markNotices([3], read: true), throwsA(isA<ApiException>()));
    expect(server.marks.length, 4);
  });

  test('marking nothing sends nothing', () async {
    await web.markNotices([], read: true);
    expect(server.marks, isEmpty);
    expect(server.logins, 0);
  });
}
