import 'dart:async';

import 'package:ferrule/core/api/itflow_web_client.dart';
import 'package:ferrule/core/api/providers.dart';
import 'package:ferrule/core/storage/secure_store.dart';
import 'package:ferrule/features/notifications/inbox_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Store extends SecureStore {
  @override
  Future<Credentials?> read() async => null;
  @override
  Future<void> clear() async {}
}

class FakeWeb implements ItflowWebClient {
  Object? feed;
  Object? feedError;
  Object? markError;
  String? page;
  Completer<void>? feedGate, markGate;
  final feeds = <({bool all, bool allowSignIn})>[];
  final marks = <(List<int>, bool)>[];
  int pages = 0, markAlls = 0;

  @override
  Future<Object?> fetchNoticeFeed(
      {bool all = false, bool allowSignIn = true}) async {
    feeds.add((all: all, allowSignIn: allowSignIn));
    final reply = feed;
    final error = feedError;
    await feedGate?.future;
    if (error != null) throw error;
    return reply;
  }

  @override
  Future<String> fetchTicketNoticePage() async {
    pages++;
    return page ?? (throw Exception('page'));
  }

  @override
  Future<void> markNotices(List<int> ids, {required bool read}) async {
    marks.add((ids, read));
    await markGate?.future;
    if (markError != null) throw markError!;
  }

  @override
  Future<void> markAllNoticesRead() async {
    markAlls++;
    if (markError != null) throw markError!;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Map<String, Object?> _item(int id,
        {String type = 'Backup',
        String text = 'Backup done',
        int? ticket,
        bool unread = true}) =>
    {
      'id': id,
      'type': type,
      'text': text,
      'url': ticket == null ? null : '/agent/ticket.php?ticket_id=$ticket',
      'client': null,
      'unread': unread,
      'time': '2026-12-31T10:00:00+11:00',
    };

Map<String, Object?> _mine(int id, {int? ticket, bool unread = true}) =>
    _item(id,
        type: 'Ticket',
        text: 'Ticket has been assigned to you',
        ticket: ticket,
        unread: unread);

Map<String, Object?> _feed(List<Object?> items, [int? count]) =>
    {'unread_count': count ?? items.length, 'items': items};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeWeb web;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    web = FakeWeb()..feed = _feed([_item(5), _mine(4, ticket: 7)]);
  });

  ProviderContainer open({bool signedIn = true}) {
    final c = ProviderContainer(overrides: [
      secureStoreProvider.overrideWithValue(_Store()),
      itflowWebClientProvider.overrideWithValue(signedIn ? web : null),
    ]);
    addTearDown(c.dispose);
    c.listen(inboxProvider, (_, _) {});
    return c;
  }

  Inbox now(ProviderContainer c) => c.read(inboxProvider).value!;
  List<int> ids(List rows) => [for (final r in rows) ...r.ids as List<int>];

  test('no web login, or no feed: nothing to show', () async {
    expect(await open(signedIn: false).read(inboxProvider.future), isNull);
    web.feed = null;
    expect(await open().read(inboxProvider.future), isNull);
  });

  test('an assignment behind 20 newer notices still shows', () async {
    web.feed = _feed([for (var i = 40; i > 20; i--) _item(i)], 23);
    String row(int id, String text) =>
        '<div class="itflow-notify-item is-unread" data-id="$id">'
        '<a class="itflow-notify-link" href="/agent/ticket.php?ticket_id=7">'
        '<span class="itflow-notify-type">Ticket</span>'
        '<span class="itflow-notify-text">$text</span></a></div>';
    web.page = row(9, 'Ticket has been assigned to you') + row(40, 'twice');
    final c = open();
    final inbox = (await c.read(inboxProvider.future))!;
    expect(ids(inbox.forYou), [9]);
    expect(inbox.dot, isTrue);
    expect(inbox.items.length, 21);
    expect(inbox.elseCount, 22);
  });

  test('the ticket page is only read when needed, and may fail', () async {
    await open().read(inboxProvider.future);
    expect(web.pages, 0);
    web.feed = _feed([_item(5)], 9);
    final inbox = await open().read(inboxProvider.future);
    expect(web.pages, 1);
    expect(inbox!.items.length, 1);
  });

  test('opening the inbox clears the dot until something new is for you',
      () async {
    final c = open();
    await c.read(inboxProvider.future);
    expect(now(c).dot, isTrue);
    await c.read(inboxProvider.notifier).markSeen();
    expect(now(c).dot, isFalse);

    final d = open();
    expect((await d.read(inboxProvider.future))!.dot, isFalse);
    web.feed = _feed([_item(8), _item(5), _mine(4)]);
    await d.read(inboxProvider.notifier).refresh();
    expect(now(d).dot, isFalse);
    web.feed = _feed([_mine(9), _item(8)]);
    await d.read(inboxProvider.notifier).refresh();
    expect(now(d).dot, isTrue);
  });

  test('coming back refreshes after 5 minutes, without signing in', () async {
    final c = open();
    await c.read(inboxProvider.future);
    final n = c.read(inboxProvider.notifier);
    final loaded = n.loadedAt!;
    await n.onResume(now: loaded.add(const Duration(minutes: 4, seconds: 59)));
    expect(web.feeds.length, 1);
    await n.onResume(now: loaded.add(const Duration(minutes: 5)));
    expect(web.feeds.map((f) => f.allowSignIn), [true, false]);
  });

  test('a failed refresh keeps the list; a failed first load is an error',
      () async {
    final c = open();
    await c.read(inboxProvider.future);
    web.feedError = Exception('offline');
    await c.read(inboxProvider.notifier).refresh();
    expect(now(c).items.length, 2);
    web
      ..feedError = null
      ..feed = null;
    await c.read(inboxProvider.notifier).refresh();
    expect(now(c).items.length, 2);

    web.feedError = Exception('offline');
    final d = open();
    await expectLater(d.read(inboxProvider.future), throwsException);
    expect(d.read(inboxProvider).hasError, isTrue);
    web
      ..feedError = null
      ..feed = _feed([_item(1)]);
    await d.read(inboxProvider.notifier).refresh();
    expect(now(d).items.length, 1);
  });

  test('marking shows at once and comes back when it fails', () async {
    final c = open();
    await c.read(inboxProvider.future);
    final n = c.read(inboxProvider.notifier);
    web
      ..markGate = Completer()
      ..markError = Exception('offline');
    final done = n.mark([4], read: true);
    expect(ids(now(c).forYou), isEmpty);
    expect(now(c).unreadCount, 1);
    web.markGate!.complete();
    await expectLater(done, throwsException);
    expect(ids(now(c).forYou), [4]);
    expect(now(c).unreadCount, 2);
    expect(now(c).elseCount, 1);
  });

  test('one failed mark leaves another one alone', () async {
    final c = open();
    await c.read(inboxProvider.future);
    final n = c.read(inboxProvider.notifier);
    web
      ..markGate = Completer()
      ..markError = Exception('offline');
    final failing = n.mark([4], read: true);
    final gate = web.markGate!;
    web.markGate = null;
    web.markError = null;
    await n.mark([5], read: true);
    web.markError = Exception('offline');
    gate.complete();
    await expectLater(failing, throwsException);
    expect(ids(now(c).forYou), [4]);
    expect(ids(now(c).everythingElse), isEmpty);
  });

  test('undo brings a marked row back', () async {
    final c = open();
    await c.read(inboxProvider.future);
    final n = c.read(inboxProvider.notifier);
    await n.mark([4], read: true);
    await n.mark([4], read: false);
    expect(ids(now(c).forYou), [4]);
    expect(now(c).unreadCount, 2);
    expect(web.marks.map((m) => m.$2), [true, false]);

    // Also after a refresh that no longer has it.
    await n.mark([4], read: true);
    web.feed = _feed([_item(5)]);
    await n.refresh();
    await n.mark([4], read: false);
    expect(ids(now(c).forYou), [4]);
  });

  test('all view keeps marked items, as read', () async {
    final c = open();
    await c.read(inboxProvider.future);
    final n = c.read(inboxProvider.notifier);
    await n.showAll(true);
    expect(web.feeds.last.all, isTrue);
    expect(now(c).all, isTrue);
    await n.mark([4], read: true);
    expect(ids(now(c).forYou), [4]);
    expect(now(c).items.firstWhere((i) => i.id == 4).unread, isFalse);
    expect(now(c).dot, isFalse);
    expect(now(c).elseCount, 1);
  });

  test('mark all read, and back when it fails', () async {
    web.feed = _feed([_item(5), _mine(4)], 2);
    final c = open();
    await c.read(inboxProvider.future);
    final n = c.read(inboxProvider.notifier);
    web.markError = Exception('offline');
    await expectLater(n.markAllRead(), throwsException);
    expect(now(c).items.length, 2);
    expect(now(c).unreadCount, 2);
    web.markError = null;
    await n.markAllRead();
    expect(now(c).items, isEmpty);
    expect(now(c).unreadCount, 0);
  });

  test('a reply from before a mark is thrown away', () async {
    final c = open();
    await c.read(inboxProvider.future);
    final n = c.read(inboxProvider.notifier);
    web.feedGate = Completer();
    final refresh = n.refresh();
    await pumpEventQueue();
    final gate = web.feedGate!;
    web.feedGate = null;
    await n.mark([4], read: true);
    web.feed = _feed([_item(5)]);
    gate.complete();
    await refresh;
    expect(ids(now(c).forYou), isEmpty);
    expect(web.feeds.length, 3, reason: 'asks again');
  });

  test('an older refresh does not replace a newer one', () async {
    final c = open();
    await c.read(inboxProvider.future);
    final n = c.read(inboxProvider.notifier);
    web.feedGate = Completer();
    final gate = web.feedGate!;
    final old = n.refresh();
    await pumpEventQueue();
    web
      ..feedGate = null
      ..feed = _feed([_item(9)]);
    await n.refresh();
    gate.complete();
    await old;
    expect(now(c).items.single.id, 9);
  });

  test('signing out forgets what was seen', () async {
    SharedPreferences.setMockInitialValues({'inbox.seenId': 900});
    final c = open();
    await c.read(credentialsProvider.future);
    await c.read(credentialsProvider.notifier).logout();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('inbox.seenId'), isFalse);
  });
}
