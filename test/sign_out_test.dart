import 'package:ferrule/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Opens the Sign out dialog on Settings, inside a shell like the real app.
Future<GoRouter> _openDialog(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: '/settings',
    routes: [
      ShellRoute(
        builder: (_, _, child) => child,
        routes: [
          GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
          GoRoute(path: '/other', builder: (_, _) => const Text('Other page')),
        ],
      ),
      GoRoute(path: '/setup', builder: (_, _) => const Text('Setup page')),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(child: MaterialApp.router(routerConfig: router)),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Sign out'));
  await tester.pumpAndSettle();
  expect(find.text('Sign out?'), findsOneWidget);
  return router;
}

Finder _button(String label) => find.descendant(
    of: find.byType(AlertDialog), matching: find.text(label));

Future<String?> _savedKey() => const FlutterSecureStorage().read(key: 'api_key');

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'instance_url': 'https://itflow.example.com',
      'api_key': 'test-key',
    });
  });

  testWidgets('Sign out removes the login and opens setup', (tester) async {
    await _openDialog(tester);
    await tester.tap(_button('Sign out'));
    await tester.pumpAndSettle();
    expect(await _savedKey(), isNull);
    expect(find.text('Setup page'), findsOneWidget);
  });

  testWidgets('Sign out still works if Settings closed behind the dialog',
      (tester) async {
    final router = await _openDialog(tester);
    router.go('/other');
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen, skipOffstage: false), findsNothing);

    await tester.tap(_button('Sign out'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(await _savedKey(), isNull);
    expect(find.text('Setup page'), findsOneWidget);
  });

  testWidgets('Cancel keeps the login', (tester) async {
    await _openDialog(tester);
    await tester.tap(_button('Cancel'));
    await tester.pumpAndSettle();
    expect(await _savedKey(), 'test-key');
    expect(find.byType(SettingsScreen), findsOneWidget);
  });
}
