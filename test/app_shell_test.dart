import 'package:ferrule/core/settings/ui_prefs.dart';
import 'package:ferrule/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _open(WidgetTester tester, Size size, {double text = 1}) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final router = GoRouter(routes: [
    ShellRoute(
      builder: (_, _, child) => AppShell(child: child),
      routes: [
        for (final path in [...navCatalog.map((d) => d.path), '/more'])
          GoRoute(path: path, builder: (_, _) => Text('at $path')),
      ],
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)));
  await tester.pumpAndSettle();
}

NavigationRail _rail(WidgetTester tester) =>
    tester.widget<NavigationRail>(find.byType(NavigationRail));

double _scroll(WidgetTester tester) => tester
    .state<ScrollableState>(find
        .ancestor(
            of: find.byType(NavigationRail), matching: find.byType(Scrollable))
        .first)
    .position
    .maxScrollExtent;

void main() {
  for (final (name, size, least) in [
    ('iPad 12.9 upright', const Size(1024, 1366), 20),
    ('iPad 12.9 sideways', const Size(1366, 1024), 15),
    ('iPad 12.9 sideways, More Space', const Size(1590, 1192), 18),
    ('small tablet upright', const Size(800, 1280), 19),
    ('small tablet sideways', const Size(1280, 800), 12),
  ]) {
    testWidgets('$name fills the side bar without scrolling', (tester) async {
      await _open(tester, size);
      expect(_rail(tester).destinations.length, greaterThanOrEqualTo(least));
      expect(_scroll(tester), 0);
      expect(find.text('More'), findsOneWidget);
    });
  }

  testWidgets('items from More open and highlight', (tester) async {
    await _open(tester, const Size(1024, 1366));
    await tester.tap(find.text('Clients'));
    await tester.pumpAndSettle();
    expect(find.text('at /clients'), findsOneWidget);
    final rail = _rail(tester);
    expect((rail.destinations[rail.selectedIndex!].label as Text).data,
        'Clients');
  });

  testWidgets('the side bar line stays out of the status bar', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 24);
    await _open(tester, const Size(1024, 1366));
    expect(tester.getRect(find.byType(VerticalDivider)).top, 24);
  });

  testWidgets('large text still fits', (tester) async {
    await _open(tester, const Size(1024, 1366), text: 2);
    expect(_scroll(tester), 0);
  });

  testWidgets('a phone on its side keeps the bar items and scrolls',
      (tester) async {
    await _open(tester, const Size(850, 300));
    expect(_rail(tester).destinations.length, maxBarItems + 1);
    expect(_scroll(tester), greaterThan(0));
  });

  testWidgets('a phone keeps the bottom bar', (tester) async {
    await _open(tester, const Size(400, 850));
    expect(find.byType(NavigationRail), findsNothing);
    expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).destinations
            .length,
        maxBarItems + 1);
  });
}
