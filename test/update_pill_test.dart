import 'package:ferrule/features/update/update_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _play = MethodChannel('de.ffuf.in_app_update/methods');
const _links = MethodChannel('plugins.flutter.io/url_launcher');

void main() {
  late List<String> calls;
  late int availability;
  late int build;
  late bool immediate;
  late bool offline;

  setUp(() {
    calls = [];
    availability = 2; // update available
    build = 30;
    immediate = true;
    offline = false;
    SharedPreferences.setMockInitialValues({'ui.tourDone': true});
    FlutterSecureStorage.setMockInitialValues({
      'instance_url': 'https://itflow.example.com',
      'api_key': 'test-key',
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_links, (call) async {
      calls.add(call.method);
      return true;
    });
    messenger.setMockMethodCallHandler(_play, (call) async {
      calls.add(call.method);
      if (call.method != 'checkForUpdate') return null;
      if (offline) throw PlatformException(code: 'TASK_FAILURE');
      return <String, dynamic>{
        'updateAvailability': availability,
        'immediateAllowed': immediate,
        'immediateAllowedPreconditions': <int>[],
        'flexibleAllowed': true,
        'flexibleAllowedPreconditions': <int>[],
        'availableVersionCode': build,
        'installStatus': 0,
        'packageName': 'test',
        'clientVersionStalenessDays': null,
        'updatePriority': 0,
      };
    });
  });

  // A new key each time drops the old provider scope, like restarting the app.
  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      child: MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            title: const Text('A company with quite a long name'),
            actions: const [UpdatePill()],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  final pill = find.descendant(
      of: find.byType(AppBar), matching: find.text('Update'));
  Finder inPopup(String label) => find.descendant(
      of: find.byType(AlertDialog), matching: find.text(label));

  testWidgets('no pill or popup when up to date', (tester) async {
    availability = 1;
    await open(tester);
    expect(calls, ['checkForUpdate']);
    expect(pill, findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('no pill or popup when Play cannot answer', (tester) async {
    offline = true;
    await open(tester);
    expect(calls, ['checkForUpdate']);
    expect(pill, findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('popup shows once per version, the pill stays', (tester) async {
    await open(tester);
    expect(find.text('Update available'), findsOneWidget);
    await tester.tap(inPopup('Later'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(pill, findsOneWidget);

    await open(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(pill, findsOneWidget);

    build = 31;
    await open(tester);
    expect(find.text('Update available'), findsOneWidget);
    expect(calls, isNot(contains('performImmediateUpdate')));
  });

  testWidgets('popup waits until the welcome tour is done', (tester) async {
    SharedPreferences.setMockInitialValues({'ui.tourDone': false});
    await open(tester);
    expect(pill, findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('popup waits while the app is locked', (tester) async {
    SharedPreferences.setMockInitialValues(
        {'ui.tourDone': true, 'pref.requireDeviceUnlock': true});
    await open(tester);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Update in the popup starts the Play updater', (tester) async {
    await open(tester);
    await tester.tap(inPopup('Update'));
    await tester.pumpAndSettle();
    expect(calls.last, 'performImmediateUpdate');
  });

  testWidgets('tapping the pill starts the Play updater', (tester) async {
    await open(tester);
    await tester.tap(inPopup('Later'));
    await tester.pumpAndSettle();
    await tester.tap(pill);
    await tester.pumpAndSettle();
    expect(calls.last, 'performImmediateUpdate');
  });

  testWidgets('opens the Play listing if the updater is not allowed',
      (tester) async {
    immediate = false;
    await open(tester);
    await tester.tap(inPopup('Update'));
    await tester.pumpAndSettle();
    expect(calls, isNot(contains('performImmediateUpdate')));
    expect(calls.last, 'launch');
  });

  testWidgets('coming back to the app does not ask Play every time',
      (tester) async {
    await open(tester);
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
    expect(calls, ['checkForUpdate']);
  });
}
