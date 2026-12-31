import 'dart:ui' as ui;

import 'package:ferrule/core/settings/ui_prefs.dart';
import 'package:ferrule/features/feedback/feedback.dart';
import 'package:ferrule/features/feedback/screenshot_editor.dart';
import 'package:ferrule/features/shell/app_shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

FeedbackItem? sent;
String? failure;

Future<void> _app(WidgetTester t,
    {Size size = const Size(400, 850),
    String at = '/',
    String url = 'http://x'}) async {
  sent = null;
  failure = null;
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  t.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(t.view.reset);
  final router = GoRouter(initialLocation: at, routes: [
    ShellRoute(
      builder: (_, _, child) => AppShell(child: child),
      routes: [
        for (final path in [...navCatalog.map((d) => d.path), '/more'])
          GoRoute(
            path: path,
            builder: (_, _) => Scaffold(body: Text('at $path')),
            routes: [
              GoRoute(path: ':id', builder: (_, _) => const Text('record')),
            ],
          ),
      ],
    ),
  ]);
  addTearDown(router.dispose);
  await t.pumpWidget(ProviderScope(
    overrides: [
      feedbackUrlProvider.overrideWithValue(url),
      feedbackSenderProvider.overrideWithValue((i) async {
        sent = i;
        return failure;
      }),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await t.pumpAndSettle();
}

/// Pictures are made outside the test's fake time.
Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.runAsync(() async {
    await t.tap(f);
    for (var i = 0; i < 3; i++) {
      await t.pump();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  });
  await t.pumpAndSettle();
}

Future<void> _open(WidgetTester t) => _tap(t, find.text('Feedback'));

Future<void> _write(WidgetTester t) async {
  await _tap(t, find.text('Something is broken'));
  await t.enterText(
      find.widgetWithText(TextFormField, 'Your feedback'), ' It broke ');
}

Finder get _send => find.widgetWithText(FilledButton, 'Send');

void main() {
  for (final (name, size) in const [
    ('phone', Size(400, 850)),
    ('small phone', Size(320, 568)),
    ('tablet', Size(1024, 1366)),
  ]) {
    testWidgets('$name has Feedback on every page', (t) async {
      await _app(t, size: size, at: '/tickets/7');
      expect(find.text('Feedback'), findsOneWidget);
      expect(find.text('More'), findsOneWidget);
      await _open(t);
      expect(find.text('Send feedback'), findsOneWidget);
      expect(find.textContaining('/tickets/:id'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('the form fills a tall phone', (t) async {
    await _app(t, size: const Size(428, 1200));
    await _open(t);
    expect(t.getRect(_send).bottom, closeTo(1200 - 16, 1));
    expect(t.getRect(find.text('What is it about?')).top, lessThan(90));
  });

  for (final (platform, height) in const [
    (TargetPlatform.iOS, 78.0),
    (TargetPlatform.android, 114.0),
  ]) {
    testWidgets('bottom bar height on ${platform.name}', (t) async {
      debugDefaultTargetPlatformOverride = platform;
      t.view.padding = const FakeViewPadding(top: 47, bottom: 34);
      await _app(t, size: const Size(428, 926));
      expect(t.getSize(find.byType(NavigationBar)).height, height);
      expect(t.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('no button without a server', (t) async {
    await _app(t, url: '');
    expect(find.text('Feedback'), findsNothing);
  });

  testWidgets('needs a kind and some words', (t) async {
    await _app(t);
    await _open(t);
    await _tap(t, _send);
    expect(find.text('Pick what it\'s about'), findsOneWidget);
    expect(find.text('Write what you want to say'), findsOneWidget);
    expect(sent, isNull);
  });

  testWidgets('sends words alone', (t) async {
    await _app(t);
    await _open(t);
    await _write(t);
    await _tap(t, _send);
    expect(sent!.message, 'It broke');
    expect(sent!.kind, FeedbackKind.bug);
    expect(sent!.page, '/');
    expect(sent!.screenshot, isNull);
    expect(sent!.contactKind, FeedbackContact.none);
    expect(find.text('at /'), findsOneWidget);
  });

  testWidgets('warns about the screenshot and asks before sending it',
      (t) async {
    await _app(t);
    await _open(t);
    await _write(t);
    expect(find.textContaining('sensitive information'), findsNothing);
    await _tap(t, find.text('Attach this page'));
    expect(find.textContaining('sensitive information'), findsOneWidget);
    await _tap(t, _send);
    expect(find.text('Checked the screenshot?'), findsOneWidget);
    await _tap(t, find.text('Go back'));
    expect(sent, isNull);
    await _tap(t, _send);
    await _tap(t, find.text('Send it'));
    expect(sent!.screenshot!.sublist(1, 4), 'PNG'.codeUnits);
  });

  testWidgets('drawing shows up and can be undone', (t) async {
    await _app(t);
    await _open(t);
    await _tap(t, find.text('Attach this page'));
    await _tap(t, find.text('Draw'));
    await _tap(t, find.text('Cover'));
    await t.drag(find.byKey(const Key('draw-area')), const Offset(60, 0));
    await t.pumpAndSettle();
    await t.drag(find.byKey(const Key('draw-area')), const Offset(0, 60));
    await t.pumpAndSettle();
    await _tap(t, find.byTooltip('Undo'));
    await _tap(t, find.text('Done'));
    final marked = t.widget<MarkedScreenshot>(find.byType(MarkedScreenshot));
    expect(marked.strokes, hasLength(1));
    expect(marked.strokes.single.points.length, greaterThan(1));
    expect(marked.strokes.single.color, Colors.black);
  });

  testWidgets('the vault is never offered as a screenshot', (t) async {
    await _app(t, at: '/credentials/3');
    await _open(t);
    expect(find.text('Attach this page'), findsNothing);
    expect(find.text('Choose a picture'), findsOneWidget);
  });

  testWidgets('contact has to be usable', (t) async {
    await _app(t);
    await _open(t);
    await _write(t);
    await _tap(t, find.text('Email'));
    await t.enterText(
        find.widgetWithText(TextFormField, 'Email address'), 'nope');
    await _tap(t, _send);
    expect(find.text('Not an email address'), findsOneWidget);
    await _tap(t, find.text('ITFlow forum'));
    await t.enterText(
        find.widgetWithText(TextFormField, 'Forum username'), 'sam');
    await _tap(t, _send);
    expect((sent!.contactKind, sent!.contact), (FeedbackContact.forum, 'sam'));
  });

  testWidgets('a failed send keeps what was written', (t) async {
    await _app(t);
    await _open(t);
    failure = 'No connection';
    await _write(t);
    await _tap(t, _send);
    expect(find.text('No connection'), findsOneWidget);
    expect(find.text(' It broke '), findsOneWidget);
  });

  testWidgets('leaving asks once something is written', (t) async {
    await _app(t);
    await _open(t);
    await _write(t);
    await _tap(t, find.byType(CloseButton));
    expect(find.text('Discard this feedback?'), findsOneWidget);
    await _tap(t, find.text('Discard'));
    expect(find.text('at /'), findsOneWidget);
  });

  testWidgets('what is covered is gone from the picture', (t) async {
    await t.runAsync(() async {
      final r = ui.PictureRecorder();
      Canvas(r).drawRect(
          const Rect.fromLTWH(0, 0, 200, 100), Paint()..color = Colors.white);
      final image = await r.endRecording().toImage(200, 100);
      final png = await flatten(image, [
        Stroke(Colors.black, 0.1, [const Offset(0, 0.5), const Offset(1, 0.5)]),
      ]);
      final codec = await ui.instantiateImageCodec(png!);
      final out = (await codec.getNextFrame()).image;
      final px = (await out.toByteData())!;
      int red(int x, int y) => px.getUint8((y * out.width + x) * 4);
      expect((out.width, out.height), (200, 100));
      expect(red(100, 50), 0);
      expect(red(100, 5), 255);
    });
  });
}
