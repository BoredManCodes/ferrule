import 'dart:io';

import 'package:ferrule/core/api/itflow_web_client.dart';
import 'package:ferrule/core/api/providers.dart';
import 'package:ferrule/features/onboarding/tour_pages.dart';
import 'package:ferrule/features/onboarding/welcome_tour_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _open(WidgetTester tester, Size size,
    {double text = 1, bool login = true}) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      itflowWebClientProvider.overrideWithValue(login
          ? ItflowWebClient(
              baseUrl: 'https://itflow.example.com',
              email: 'sam@example.com',
              password: 'x')
          : null),
    ],
    child: const MaterialApp(home: WelcomeTourScreen()),
  ));
  await tester.pumpAndSettle();
}

/// The default test font makes every letter a full square, so nothing fits.
Future<void> _loadRoboto() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  final font = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final file = File(
        '$root/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf');
    font.addFont(file.readAsBytes().then(ByteData.sublistView));
  }
  await font.load();
}

void main() {
  setUpAll(_loadRoboto);

  test('every card has a light and a dark picture', () {
    for (final login in [true, false]) {
      for (final p in tourPagesFor(hasLogin: login)) {
        for (final theme in ['light', 'dark']) {
          final file = File('assets/tour/${p.image}_$theme.webp');
          expect(file.existsSync(), isTrue, reason: file.path);
        }
      }
    }
  });

  test('without an ITFlow login the cards that need one are left out', () {
    final pages = tourPagesFor(hasLogin: false);
    expect(pages.any((p) => p.needsLogin), isFalse);
    expect(pages.map((p) => p.image),
        ['tickets', 'ticket', 'reply', 'timer', 'nav']);
  });

  for (final (name, size, text) in [
    ('phone', const Size(411, 890), 1.0),
    ('small phone', const Size(360, 640), 1.0),
    ('phone, large text', const Size(411, 890), 2.0),
    ('phone on its side', const Size(850, 390), 1.0),
    ('tablet', const Size(1280, 800), 1.0),
  ]) {
    testWidgets('$name: every note shows and none overlap', (tester) async {
      await _open(tester, size, text: text);
      final pages = tourPagesFor(hasLogin: true);
      for (final p in pages) {
        expect(find.text(p.title), findsOneWidget);
        final rects = [
          for (final n in p.notes) tester.getRect(find.text(n.text)).inflate(4),
        ];
        for (var a = 0; a < rects.length; a++) {
          for (var b = a + 1; b < rects.length; b++) {
            expect(rects[a].overlaps(rects[b]), isFalse,
                reason: '${p.image}: ${p.notes[a].text} / ${p.notes[b].text}');
          }
        }
        if (p != pages.last) {
          await tester.tap(find.text('Next'));
          await tester.pumpAndSettle();
        }
      }
      expect(find.text('Get started'), findsOneWidget);
    });
  }
}
