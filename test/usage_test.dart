import 'package:dio/dio.dart';
import 'package:ferrule/core/usage/usage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Net extends Interceptor {
  final sent = <(String, Map)>[];
  bool offline = false;

  @override
  void onRequest(RequestOptions o, RequestInterceptorHandler h) {
    if (offline) return h.reject(DioException(requestOptions: o));
    sent.add((o.path, o.data as Map));
    h.resolve(Response(requestOptions: o, statusCode: 204));
  }
}

void main() {
  late _Net net;
  late DateTime now;
  Usage make() => Usage(
      url: 'https://u.example',
      version: '1.2.14',
      dio: Dio()..interceptors.add(net),
      now: () => now);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    net = _Net();
    now = DateTime.utc(2026, 12, 30, 9);
    Usage.settings = null;
  });
  tearDown(() => Usage.setConsent(false));

  test('counts and sends nothing until opted in', () async {
    Usage.action(UsageAction.ticketCreate);
    Usage.screen('/tickets');
    await Usage.flush();
    expect(net.sent, isEmpty);
    expect(await Usage.readConsent(), UsageConsent.unset);
  });

  test('sends counts, marks the first of the day, and only known fields',
      () async {
    Usage.settings = () => {'theme': 'dark'};
    await Usage.setConsent(true, usage: make());
    Usage.screen('/tickets/:id');
    Usage.screen('/tickets/:id');
    await Usage.flush();
    Usage.screen('/tickets/:id');
    await Usage.flush();

    final first = net.sent[0].$2, second = net.sent[1].$2;
    expect(first.keys, {'id', 'version', 'platform', 'items'});
    expect(first['items'], {
      'action:appOpen': [1, 1],
      'screen:/tickets/:id': [2, 1],
      'setting:theme:dark': [1, 1],
    });
    expect(second['items'], {'screen:/tickets/:id': [1, 0]});
    expect(second['id'], first['id']);
  });

  test('the ID changes with the month', () async {
    await Usage.setConsent(true, usage: make());
    await Usage.flush();
    now = DateTime.utc(2027, 1, 1);
    Usage.action(UsageAction.appOpen);
    await Usage.flush();
    expect(net.sent[0].$2['id'], matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(net.sent[1].$2['id'], isNot(net.sent[0].$2['id']));
    expect(net.sent[1].$2['items'], {'action:appOpen': [1, 1]});
  });

  test('keeps counts while offline', () async {
    await Usage.setConsent(true, usage: make());
    net.offline = true;
    Usage.action(UsageAction.tripSave);
    await Usage.flush();
    net.offline = false;
    Usage.action(UsageAction.tripSave);
    await Usage.flush();
    expect(net.sent.single.$2['items']['action:tripSave'], [2, 1]);
  });

  test('turning it off asks the server to forget and clears the phone',
      () async {
    await Usage.setConsent(true, usage: make());
    await Usage.flush();
    final id = net.sent.single.$2['id'];
    await Usage.setConsent(false);
    expect(net.sent.last.$1, 'https://u.example/v1/forget');
    expect(net.sent.last.$2, {'id': id});
    final p = await SharedPreferences.getInstance();
    expect(p.getKeys(), {'pref.usageConsent'});
    Usage.action(UsageAction.appOpen);
    await Usage.flush();
    expect(net.sent, hasLength(2));
  });

  testWidgets('screens are patterns, never record numbers', (t) async {
    final seen = <String>[];
    final router = GoRouter(routes: [
      ShellRoute(builder: (_, __, c) => c, routes: [
        GoRoute(path: '/', builder: (_, __) => const Text('home')),
        GoRoute(
            path: '/tickets',
            builder: (_, __) => const Text('list'),
            routes: [
              GoRoute(path: ':id', builder: (_, __) => const Text('one')),
            ]),
      ]),
    ]);
    router.routerDelegate.addListener(() =>
        seen.add(routePattern(router.routerDelegate.currentConfiguration)));
    await t.pumpWidget(MaterialApp.router(routerConfig: router));
    router.go('/tickets/41?client=9');
    await t.pumpAndSettle();
    router.go('/');
    await t.pumpAndSettle();
    router.push('/tickets/42');
    await t.pumpAndSettle();
    expect(seen.toSet(), {'/', '/tickets/:id'});
    expect(seen.last, '/tickets/:id');
  });
}
