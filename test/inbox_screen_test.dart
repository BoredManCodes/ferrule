import 'package:ferrule/core/api/providers.dart';
import 'package:ferrule/core/storage/secure_store.dart';
import 'package:ferrule/features/notifications/inbox_bell.dart';
import 'package:ferrule/features/notifications/inbox_controller.dart';
import 'package:ferrule/features/notifications/inbox_screen.dart';
import 'package:ferrule/features/notifications/notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Store extends SecureStore {
  @override
  Future<Credentials?> read() async =>
      const Credentials(instanceUrl: 'https://itflow.test', apiKey: 'k');
}

class _Fake extends InboxController {
  _Fake(this.start, {this.error});
  final Inbox? start;
  Object? error;
  Object? markError;
  final calls = <String>[];

  @override
  Future<Inbox?> build() async {
    calls.add('build');
    if (error != null) throw error!;
    return start;
  }

  @override
  Future<void> refresh({bool allowSignIn = true}) async => calls.add('refresh');
  @override
  Future<void> onHomeOpened() async => calls.add('home');
  @override
  Future<void> markSeen() async => calls.add('seen');
  @override
  Future<void> showAll(bool all) async => calls.add('all $all');
  @override
  Future<void> markAllRead() async => calls.add('markAll');
  @override
  Future<void> mark(List<int> ids, {required bool read}) async {
    calls.add('mark $ids $read');
    final before = state.value!;
    if (read) {
      state = AsyncData(before.copyWith(items: [
        for (final n in before.items)
          if (!ids.contains(n.id)) n
      ]));
    }
    if (markError != null) {
      state = AsyncData(before);
      throw markError!;
    }
  }
}

Notice _n(int id, String text,
        {String type = 'Ticket',
        String? url,
        String? client,
        Duration ago = const Duration(minutes: 10)}) =>
    Notice(
        id: id,
        type: type,
        text: text,
        url: url,
        client: client,
        time: DateTime.now().subtract(ago));

const _t7 = '/agent/ticket.php?ticket_id=7';

Inbox _inbox({int? unread, bool all = false}) {
  final items = [
    _n(9, 'Sam replied to Ticket 7', url: _t7, client: 'Acme'),
    _n(8, 'Pat replied to Ticket 7', url: _t7, ago: const Duration(hours: 1)),
    _n(7, 'Assigned to you', url: _t7, ago: const Duration(days: 3)),
    _n(6, 'You now manage Office move',
        type: 'Project',
        url: '/agent/project.php?project_id=1',
        ago: const Duration(hours: 1)),
    _n(5, 'You are on call', ago: const Duration(days: 3)),
    _n(4, 'Backup done', type: 'Backup'),
  ];
  return Inbox(items: items, unreadCount: unread ?? 17, all: all);
}

void main() {
  late List<String> opened;

  setUp(() {
    opened = [];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // Both launchers' channels: Pigeon on Android, plain in the default one.
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'), (c) async {
      opened.add('${(c.arguments as Map)['url']}');
      return true;
    });
  });

  Future<_Fake> show(WidgetTester t, _Fake fake, {Widget? home}) async {
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => home ?? const InboxScreen()),
      GoRoute(
          path: '/notifications', builder: (_, _) => const Text('inbox page')),
      GoRoute(
          path: '/tickets/:id',
          builder: (_, s) =>
              Scaffold(body: Text('ticket ${s.pathParameters['id']}'))),
    ]);
    addTearDown(router.dispose);
    await t.pumpWidget(ProviderScope(
      overrides: [
        secureStoreProvider.overrideWithValue(_Store()),
        inboxProvider.overrideWith(() => fake),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await t.pumpAndSettle();
    return fake;
  }

  Widget bar() => Scaffold(appBar: AppBar(actions: const [InboxBell()]));

  group('bell', () {
    testWidgets('not there without a feed', (t) async {
      await show(t, _Fake(null), home: bar());
      expect(find.byType(IconButton), findsNothing);
    });

    testWidgets('dot, tooltip, and opens the inbox', (t) async {
      final fake = await show(t, _Fake(_inbox()), home: bar());
      expect(fake.calls, contains('home'));
      final badge = t.widget<Badge>(find.byType(Badge));
      expect(badge.isLabelVisible, isTrue);
      expect(badge.label, isNull);
      await t.tap(find.byTooltip('Notifications, new for you'));
      await t.pumpAndSettle();
      expect(find.text('inbox page'), findsOneWidget);
    });

    testWidgets('no dot when nothing is new, or it failed to load', (t) async {
      for (final fake in [
        _Fake(const Inbox(items: [], unreadCount: 0)),
        _Fake(null, error: Exception('offline')),
      ]) {
        await t.pumpWidget(const SizedBox());
        await show(t, fake, home: bar());
        expect(find.byTooltip('Notifications'), findsOneWidget);
        expect(t.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
      }
    });
  });

  testWidgets('two groups, the second closed at first', (t) async {
    final fake = await show(t, _Fake(_inbox()));
    expect(fake.calls, contains('seen'));
    expect(find.text('For you'), findsOneWidget);
    expect(find.text('Everything else (13)'), findsNothing);
    expect(find.text('Everything else (12)'), findsOneWidget);
    expect(find.text('Backup done'), findsNothing);
    await t.tap(find.text('Everything else (12)'));
    await t.pumpAndSettle();
    expect(find.text('Backup done'), findsOneWidget);
  });

  testWidgets('a folded row', (t) async {
    await show(t, _Fake(_inbox()));
    expect(find.text('Sam replied to Ticket 7'), findsOneWidget);
    expect(find.text('Pat replied to Ticket 7'), findsNothing);
    expect(find.textContaining('3 updates'), findsOneWidget);
    expect(find.textContaining('Acme'), findsOneWidget);
    for (final ago in ['10m', '1h', '3d']) {
      expect(find.text(ago), findsOneWidget);
    }
  });

  testWidgets('tapping a ticket marks it all and opens it', (t) async {
    final fake = await show(t, _Fake(_inbox()));
    await t.tap(find.text('Sam replied to Ticket 7'));
    await t.pumpAndSettle();
    expect(fake.calls, contains('mark [9, 8, 7] true'));
    expect(find.text('ticket 7'), findsOneWidget);
  });

  testWidgets('tapping others opens the website, or only marks', (t) async {
    final fake = await show(t, _Fake(_inbox()));
    await t.tap(find.text('You now manage Office move'));
    await t.pumpAndSettle();
    expect(fake.calls, contains('mark [6] true'));
    expect(opened, ['https://itflow.test/agent/project.php?project_id=1']);
    await t.tap(find.text('You are on call'));
    await t.pumpAndSettle();
    expect(fake.calls, contains('mark [5] true'));
    expect(opened.length, 1);
    expect(find.text('Notifications'), findsOneWidget);
  });

  testWidgets('swiping marks read, with Undo', (t) async {
    final fake = await show(t, _Fake(_inbox()));
    await t.drag(find.text('Sam replied to Ticket 7'), const Offset(-600, 0));
    await t.pumpAndSettle();
    expect(find.text('Sam replied to Ticket 7'), findsNothing);
    expect(find.text('Marked as read'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(fake.calls,
        containsAllInOrder(['mark [9, 8, 7] true', 'mark [9, 8, 7] false']));
  });

  testWidgets('a failed mark puts it back and says so', (t) async {
    final fake = await show(t, _Fake(_inbox()));
    fake.markError = Exception('offline');
    await t.drag(find.text('Sam replied to Ticket 7'), const Offset(-600, 0));
    await t.pumpAndSettle();
    expect(find.text('Sam replied to Ticket 7'), findsOneWidget);
    expect(find.text("Couldn't update ITFlow"), findsOneWidget);
  });

  testWidgets('screen readers can mark a row', (t) async {
    final fake = await show(t, _Fake(_inbox()));
    final node = t.getSemantics(find.text('Sam replied to Ticket 7'));
    final id = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Mark as read'));
    expect(node.getSemanticsData().customSemanticsActionIds, contains(id));
    node.owner!.performAction(node.id, SemanticsAction.customAction, id);
    await t.pumpAndSettle();
    expect(fake.calls, contains('mark [9, 8, 7] true'));
  });

  testWidgets('menu', (t) async {
    final fake = await show(t, _Fake(_inbox()));
    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Show all'));
    await t.pumpAndSettle();
    expect(fake.calls, contains('all true'));
    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Mark all as read'));
    await t.pumpAndSettle();
    expect(fake.calls, contains('markAll'));

    await t.pumpWidget(const SizedBox());
    final all = await show(t, _Fake(_inbox(all: true)));
    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Show unread only'));
    await t.pumpAndSettle();
    expect(all.calls, contains('all false'));
  });

  testWidgets('empty, and a failed first load', (t) async {
    await show(t, _Fake(const Inbox(items: [], unreadCount: 0)));
    expect(find.text("You're all caught up"), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    final fake = await show(t, _Fake(_inbox(), error: Exception('offline')));
    expect(find.textContaining('offline'), findsOneWidget);
    fake.error = null;
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.text('For you'), findsOneWidget);
  });

  testWidgets('links to the rest on the website', (t) async {
    await show(t, _Fake(_inbox(unread: 6)));
    expect(find.text('See all on the website'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await show(t, _Fake(_inbox()));
    await t.scrollUntilVisible(find.text('See all on the website'), 200);
    await t.tap(find.text('See all on the website'));
    await t.pumpAndSettle();
    expect(opened, ['https://itflow.test/agent/notifications.php']);
  });

  testWidgets('pull to refresh', (t) async {
    final fake = await show(t, _Fake(_inbox()));
    await t.fling(find.text('For you'), const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(fake.calls, contains('refresh'));
  });

  testWidgets('large text fits a small phone', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await show(t, _Fake(_inbox()));
    expect(t.takeException(), isNull);
  });

  test('only opens pages on the same site', () {
    Uri? to(String url) => noticeWebUri('https://a.test', url);
    expect(to('/agent/project.php?project_id=1').toString(),
        'https://a.test/agent/project.php?project_id=1');
    for (final bad in ['https://evil.test/x', '//evil.test/x', 'javascript:x']) {
      expect(to(bad), isNull, reason: bad);
    }
  });
}
