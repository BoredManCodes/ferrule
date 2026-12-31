import 'package:ferrule/core/settings/ui_prefs.dart';
import 'package:ferrule/features/dashboard/dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<List<Rect>> _cards(WidgetTester tester, double width,
    {double text = 1}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 1000);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: ListView(children: [
        OverviewGrid(children: [
          for (final t in ['Open Tickets', 'Assets', 'Credentials', 'Clients'])
            StatCard(
                title: t,
                icon: Icons.abc,
                value: '108',
                onTap: () {},
                color: Colors.blue),
        ]),
      ]),
    ),
  ));
  return [
    for (final e in find.byType(StatCard).evaluate())
      tester.getRect(find.byWidget(e.widget)),
  ];
}

void main() {
  for (final width in [610.0, 912.0, 1254.0]) {
    for (final text in [1.0, 2.0]) {
      testWidgets('tablet $width wide, text x$text: one short row',
          (tester) async {
        final cards = await _cards(tester, width, text: text);
        expect(cards.map((r) => r.top).toSet(), hasLength(1));
        expect(cards.first.height, lessThan(220));
      });
    }
  }

  testWidgets('phone keeps two cards a row', (tester) async {
    final cards = await _cards(tester, 380);
    expect(cards.map((r) => r.top).toSet(), hasLength(2));
    expect(cards.first.width / cards.first.height, closeTo(1.4, 0.01));
  });

  test('no menu item shares an icon with another or with More', () {
    final icons = [...navCatalog.map((d) => d.icon), Icons.apps_outlined];
    expect(icons.toSet(), hasLength(icons.length));
  });
}
