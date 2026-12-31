import 'package:ferrule/core/api/providers.dart';
import 'package:ferrule/core/auth/app_lock.dart';
import 'package:ferrule/core/auth/vault_lock.dart';
import 'package:ferrule/core/settings/app_settings.dart';
import 'package:ferrule/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuth extends Fake implements LocalAuthentication {
  bool pass = true;
  int asked = 0;

  @override
  Future<bool> isDeviceSupported() async => true;

  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName != #authenticate) return super.noSuchMethod(i);
    asked++;
    return Future<bool>.value(pass);
  }
}

Future<(_FakeAuth, ProviderContainer)> _open(WidgetTester tester,
    {bool on = true, bool pass = true, Widget? home}) async {
  SharedPreferences.setMockInitialValues({'pref.requireVaultUnlock': on});
  FlutterSecureStorage.setMockInitialValues({});
  final auth = _FakeAuth()..pass = pass;
  final c = ProviderContainer(
      overrides: [localAuthProvider.overrideWithValue(auth)]);
  addTearDown(c.dispose);
  await c.read(appSettingsProvider.future);
  await c.read(credentialsProvider.future);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: MaterialApp(
      home: home ??
          Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const VaultGate(
                      child: Material(child: TextField())))),
              child: const Text('open'),
            ),
          ),
    ),
  ));
  await tester.pumpAndSettle();
  if (home == null) await _enter(tester);
  return (auth, c);
}

Future<void> _enter(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  tester.state<NavigatorState>(find.byType(Navigator)).pop();
  await tester.pumpAndSettle();
}

void _away(WidgetTester tester, ProviderContainer c, Duration time) {
  final lock = c.read(vaultLockProvider.notifier);
  final start = DateTime(2026);
  lock.now = () => start;
  for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  lock.now = () => start.add(time);
  for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

/// Closes everything at the end and lets the one minute countdown run out.
void _test(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 61));
    });

void main() {
  _test('off: opens without asking', (tester) async {
    final (auth, _) = await _open(tester, on: false);
    expect(auth.asked, 0);
    expect(find.byType(TextField), findsOneWidget);
  });

  _test('on: asks, then opens', (tester) async {
    final (auth, _) = await _open(tester);
    expect(auth.asked, 1);
    expect(find.byType(TextField), findsOneWidget);
  });

  _test('a failed unlock never builds the vault', (tester) async {
    final (auth, _) = await _open(tester, pass: false);
    expect(find.byType(TextField, skipOffstage: false), findsNothing);
    expect(find.text('Vault locked'), findsOneWidget);
    expect(auth.asked, 1);
    auth.pass = true;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });

  _test('going back in within a minute does not ask', (tester) async {
    final (auth, _) = await _open(tester);
    await _back(tester);
    await tester.pump(const Duration(seconds: 50));
    await _enter(tester);
    await tester.pump(const Duration(minutes: 5));
    expect(auth.asked, 1);
    expect(find.byType(TextField), findsOneWidget);
  });

  _test('asks again a minute after leaving', (tester) async {
    final (auth, _) = await _open(tester);
    await _back(tester);
    await tester.pump(const Duration(seconds: 61));
    await _enter(tester);
    expect(auth.asked, 2);
  });

  _test('a long spell in another app locks it and keeps the form',
      (tester) async {
    final (_, c) = await _open(tester);
    await tester.enterText(find.byType(TextField), 'half done');
    _away(tester, c, const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Vault locked'), findsNothing);
    _away(tester, c, const Duration(minutes: 2));
    await tester.pumpAndSettle();
    expect(find.text('Vault locked'), findsOneWidget);
    expect(find.text('half done'), findsNothing);
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('half done'), findsOneWidget);
  });

  _test('turning it off needs an unlock', (tester) async {
    final (auth, c) = await _open(tester,
        pass: false, home: const Scaffold(body: VaultUnlockTile()));
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(c.read(appSettingsProvider).value!.requireVaultUnlock, isTrue);
    auth.pass = true;
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(c.read(appSettingsProvider).value!.requireVaultUnlock, isFalse);
  });

  _test('turning off the launch lock needs an unlock', (tester) async {
    final (auth, c) =
        await _open(tester, home: const Scaffold(body: RequireUnlockTile()));
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(c.read(appSettingsProvider).value!.requireDeviceUnlock, isTrue);
    auth.pass = false;
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(c.read(appSettingsProvider).value!.requireDeviceUnlock, isTrue);
    auth.pass = true;
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(c.read(appSettingsProvider).value!.requireDeviceUnlock, isFalse);
  });
}
