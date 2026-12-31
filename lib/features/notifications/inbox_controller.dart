import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/itflow_web_client.dart';
import '../../core/api/providers.dart';
import 'notice.dart';

class Inbox {
  final List<Notice> items;

  /// Everything unread on the server, which can be more than [items] holds.
  final int unreadCount;

  /// The newest notice there was when the inbox was last opened.
  final int seenId;

  /// Showing read ones too.
  final bool all;

  const Inbox({
    required this.items,
    required this.unreadCount,
    this.seenId = 0,
    this.all = false,
  });

  Inbox copyWith({List<Notice>? items, int? unreadCount, int? seenId}) =>
      Inbox(
        items: items ?? this.items,
        unreadCount: unreadCount ?? this.unreadCount,
        seenId: seenId ?? this.seenId,
        all: all,
      );

  List<NoticeRow> get forYou => foldNotices(items.where((n) => n.forYou));
  List<NoticeRow> get everythingElse =>
      foldNotices(items.where((n) => !n.forYou));

  int get elseCount => all
      ? items.where((n) => !n.forYou).length
      : max(0, unreadCount - items.where((n) => n.unread && n.forYou).length);

  bool get dot => items.any((n) => n.unread && n.forYou && n.id > seenId);

  /// Whether the website has more than is loaded here.
  bool get hasMore =>
      unreadCount > items.where((n) => n.unread).length ||
      (all && items.length >= 20);
}

/// ITFlow's notifications for the person signed in. Null when there's no web
/// login or the server has no feed, and then no bell shows.
class InboxController extends AsyncNotifier<Inbox?> {
  static const _kSeen = 'inbox.seenId';
  static const _stale = Duration(minutes: 5);

  /// When the last load started.
  DateTime? loadedAt;

  bool _all = false;
  int _loads = 0;
  int _marks = 0;

  /// Marked read and gone from the unread view, kept for Undo.
  final _gone = <int, Notice>{};

  static Future<void> forgetSeen() async =>
      (await SharedPreferences.getInstance()).remove(_kSeen);

  @override
  Future<Inbox?> build() async {
    _all = false;
    _gone.clear();
    final lifecycle = AppLifecycleListener(onResume: onResume);
    ref.onDispose(lifecycle.dispose);
    await ref.watch(credentialsProvider.future);
    final web = ref.watch(itflowWebClientProvider);
    if (web == null) return null;
    _loads++;
    return _fetch(web, all: false, allowSignIn: true);
  }

  Future<Inbox?> _fetch(ItflowWebClient web,
      {required bool all, required bool allowSignIn}) async {
    loadedAt = DateTime.now();
    final feed = parseNoticeFeed(
        await web.fetchNoticeFeed(all: all, allowSignIn: allowSignIn));
    if (feed == null) return null;
    final items = {for (final n in feed.items) n.id: n};
    if (feed.unreadCount > feed.items.where((n) => n.unread).length) {
      // The feed stops at 20, so newer notices can hide a ticket of yours.
      try {
        for (final n in parseNoticePage(await web.fetchTicketNoticePage())) {
          items.putIfAbsent(n.id, () => n);
        }
      } catch (_) {
        // The feed alone still beats nothing.
      }
    }
    final prefs = await SharedPreferences.getInstance();
    return Inbox(
      items: items.values.toList()..sort((a, b) => b.id.compareTo(a.id)),
      unreadCount: feed.unreadCount,
      seenId: prefs.getInt(_kSeen) ?? 0,
      all: all,
    );
  }

  Future<void> _reload({required bool all, required bool allowSignIn}) async {
    final web = ref.read(itflowWebClientProvider);
    if (web == null) return;
    final load = ++_loads;
    while (true) {
      final marks = _marks;
      final inbox = await _fetch(web, all: all, allowSignIn: allowSignIn);
      if (!ref.mounted || load != _loads) return;
      // Something was marked meanwhile, so this may be from before it.
      if (marks != _marks) continue;
      // Not the feed this time: keep what's up.
      if (inbox == null && state.value != null) return;
      _all = all;
      state = AsyncData(inbox);
      return;
    }
  }

  /// Loads again. If that fails, the last list stays up.
  Future<void> refresh({bool allowSignIn = true}) async {
    if (state.isLoading) {
      try {
        await future;
      } catch (_) {}
      return;
    }
    try {
      await _reload(all: _all, allowSignIn: allowSignIn);
    } catch (e, s) {
      if (ref.mounted && state.value == null) state = AsyncError(e, s);
    }
  }

  bool _isStale(DateTime now) =>
      loadedAt != null && now.difference(loadedAt!) >= _stale;

  /// Never signs in: that could put up a 2FA prompt out of nowhere.
  Future<void> onResume({DateTime? now}) async {
    if (_isStale(now ?? DateTime.now())) await refresh(allowSignIn: false);
  }

  Future<void> onHomeOpened() async {
    if (_isStale(DateTime.now())) await refresh();
  }

  /// Switches between unread and all. Throws if it can't load.
  Future<void> showAll(bool all) => _reload(all: all, allowSignIn: true);

  Future<void> markSeen() async {
    final inbox = state.value;
    if (inbox == null || inbox.items.isEmpty) return;
    final newest = inbox.items.map((n) => n.id).reduce(max);
    if (newest <= inbox.seenId) return;
    state = AsyncData(inbox.copyWith(seenId: newest));
    await (await SharedPreferences.getInstance()).setInt(_kSeen, newest);
  }

  Future<void> mark(List<int> ids, {required bool read}) async {
    final web = ref.read(itflowWebClientProvider);
    if (web == null || ids.isEmpty) return;
    final changed = _apply(ids, read: read);
    await _send(() => web.markNotices(ids, read: read),
        undo: () => _apply(changed, read: !read));
  }

  Future<void> markAllRead() async {
    final web = ref.read(itflowWebClientProvider);
    final inbox = state.value;
    if (web == null || inbox == null) return;
    final changed = _apply(
        [for (final n in inbox.items) if (n.unread) n.id],
        read: true);
    // Unread ones that aren't loaded.
    final rest = state.value!.unreadCount;
    state = AsyncData(state.value!.copyWith(unreadCount: 0));
    await _send(web.markAllNoticesRead, undo: () {
      _apply(changed, read: false);
      final now = state.value;
      if (now != null) {
        state = AsyncData(now.copyWith(unreadCount: now.unreadCount + rest));
      }
    });
  }

  Future<void> _send(Future<void> Function() send,
      {required void Function() undo}) async {
    _marks++;
    try {
      await send();
    } catch (_) {
      if (ref.mounted) undo();
      rethrow;
    } finally {
      _marks++;
    }
  }

  /// Changes the list on screen. Returns the ids that weren't already so.
  List<int> _apply(List<int> ids, {required bool read}) {
    final inbox = state.value;
    if (inbox == null) return const [];
    final changed = <int>[];
    final items = <Notice>[];
    for (final n in inbox.items) {
      if (n.unread != read || !ids.contains(n.id)) {
        items.add(n);
        continue;
      }
      changed.add(n.id);
      if (read && !inbox.all) {
        _gone[n.id] = n;
      } else {
        items.add(n.copyWith(unread: !read));
      }
    }
    if (!read) {
      for (final id in ids) {
        final n = _gone.remove(id);
        if (n == null || items.any((i) => i.id == id)) continue;
        changed.add(id);
        items.add(n);
      }
      items.sort((a, b) => b.id.compareTo(a.id));
    }
    state = AsyncData(inbox.copyWith(
      items: items,
      unreadCount:
          max(0, inbox.unreadCount + (read ? -changed.length : changed.length)),
    ));
    return changed;
  }
}

/// No automatic retry: it would bring a cancelled 2FA prompt back.
final inboxProvider = AsyncNotifierProvider<InboxController, Inbox?>(
    InboxController.new,
    retry: (_, _) => null);
