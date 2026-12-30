import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Everything Ferrule counts, and everything it sends, is in this file. The
/// server that receives it is in server/usage.
///
/// Nothing is counted or sent unless the user turned it on. What goes out is
/// a list of names and how often each came up, for example
/// `screen:/tickets/:id` 4 times. Screens are the route's pattern, never the
/// record's number, and actions come from [UsageAction], so nothing typed
/// into the app or read from ITFlow can end up in it.

const usageUrl = String.fromEnvironment('USAGE_URL');
const usageCodeUrl =
    'https://github.com/BoredManCodes/ferrule/blob/main/lib/core/usage/usage.dart';
const usageServerCodeUrl =
    'https://github.com/BoredManCodes/ferrule/tree/main/server/usage';

bool get usageConfigured => usageUrl.isNotEmpty;

/// The only actions that are counted.
enum UsageAction {
  appOpen,
  signIn,
  ticketCreate,
  ticketEdit,
  ticketResolve,
  ticketReply,
  timerStart,
  timerStop,
  tripStart,
  tripSave,
  assetCreate,
  assetEdit,
  assetDelete,
  assetScan,
  vaultCreate,
  vaultEdit,
  expenseCreate,
  paymentCreate,
  quickPay,
  fileUpload,
  fileDownload,
  bannerSave,
  aiReword,
}

enum UsageConsent { unset, optedIn, optedOut }

class Usage {
  Usage({required this.url, required this.version, Dio? dio, DateTime Function()? now})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 8),
            )),
        _now = now ?? DateTime.now;

  static const _kConsent = 'pref.usageConsent';
  static const _kId = 'usage.id';
  static const _kMonth = 'usage.month';
  static const _kDay = 'usage.day';
  static const _kSeen = 'usage.seen';
  static const _kPending = 'usage.pending';

  /// Null until the user has opted in, so every call below is a no-op.
  static Usage? _active;

  /// Which options are in use, counted once a day: theme, app lock and so on.
  static Map<String, String> Function()? settings;

  final String url;
  final String version;
  final Dio _dio;
  final DateTime Function() _now;

  late SharedPreferences _prefs;

  /// Name to [times, 1 if it's the first time today on this phone].
  Map<String, List<int>> _pending = {};
  Set<String> _seenToday = {};
  Future<void>? _sending;
  bool _stopped = false;

  static Future<UsageConsent> readConsent() async {
    final p = await SharedPreferences.getInstance();
    return switch (p.getString(_kConsent)) {
      'in' => UsageConsent.optedIn,
      'out' => UsageConsent.optedOut,
      _ => UsageConsent.unset,
    };
  }

  static Future<void> start({Usage? usage}) async {
    if (_active != null) return;
    if (usage == null) {
      if (!usageConfigured) return;
      usage = Usage(
          url: usageUrl, version: (await PackageInfo.fromPlatform()).version);
    }
    await usage._load();
    _active = usage;
    action(UsageAction.appOpen);
  }

  static Future<void> setConsent(bool on, {Usage? usage}) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kConsent, on ? 'in' : 'out');
    if (on) return start(usage: usage);
    final u = _active;
    _active = null;
    await u?._forget();
    for (final k in [_kId, _kMonth, _kDay, _kSeen, _kPending]) {
      await p.remove(k);
    }
  }

  static void action(UsageAction a) => _active?._count('action:${a.name}');

  /// [pattern] is the route as written in router.dart, like `/tickets/:id`.
  static void screen(String pattern) => _active?._count('screen:$pattern');

  static Future<void> flush() async => _active?._flush();

  String get _today => _now().toUtc().toIso8601String().substring(0, 10);

  Future<void> _load() async {
    _prefs = await SharedPreferences.getInstance();
    try {
      final m = jsonDecode(_prefs.getString(_kPending) ?? '{}') as Map;
      _pending = m.map((k, v) => MapEntry('$k', List<int>.from(v as List)));
    } catch (_) {
      _pending = {};
    }
    if (_prefs.getString(_kDay) == _today) {
      _seenToday = (_prefs.getStringList(_kSeen) ?? const []).toSet();
    }
  }

  void _count(String name) {
    if (_prefs.getString(_kDay) != _today) {
      _prefs.setString(_kDay, _today);
      _seenToday = {};
    }
    final e = _pending.putIfAbsent(name, () => [0, 0]);
    e[0]++;
    if (_seenToday.add(name)) e[1] = 1;
  }

  /// A random ID so one phone counts as one active user. It's replaced every
  /// calendar month, and the old one isn't kept or sent with the new one.
  Future<String> _id() async {
    final month = _today.substring(0, 7);
    final old = _prefs.getString(_kId);
    if (old != null && _prefs.getString(_kMonth) == month) return old;
    final r = Random.secure();
    final id = [
      for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')
    ].join();
    await _prefs.setString(_kId, id);
    await _prefs.setString(_kMonth, month);
    return id;
  }

  Future<void> _save() async {
    await _prefs.setStringList(_kSeen, _seenToday.toList());
    await _prefs.setString(_kPending, jsonEncode(_pending));
  }

  Future<void> _flush() => _sending ??= _send().whenComplete(() => _sending = null);

  Future<void> _send() async {
    if (_pending.isEmpty) return;
    settings?.call().forEach((k, v) {
      final name = 'setting:$k:$v';
      if (!_seenToday.contains(name)) _count(name);
    });
    final batch = _pending;
    _pending = {};
    var sent = false;
    try {
      await _dio.post('$url/v1/usage', data: {
        'id': await _id(),
        'version': version,
        'platform': Platform.operatingSystem,
        'items': batch,
      });
      sent = true;
    } catch (_) {
      // Offline. Goes with the next one.
    }
    if (_stopped) return;
    if (!sent) {
      batch.forEach((k, v) {
        final e = _pending.putIfAbsent(k, () => [0, 0]);
        e[0] += v[0];
        e[1] = max(e[1], v[1]);
      });
    }
    await _save();
  }

  /// Asks the server to drop this month's ID.
  Future<void> _forget() async {
    _stopped = true;
    await _sending;
    final id = _prefs.getString(_kId);
    if (id == null) return;
    try {
      await _dio.post('$url/v1/forget', data: {'id': id});
    } catch (_) {}
  }
}

/// The pattern of the route on top, such as `/tickets/:id`.
String routePattern(RouteMatchList list) {
  if (list.isEmpty) return '';
  final top = list.last;
  return top is ImperativeRouteMatch ? top.matches.fullPath : list.fullPath;
}

/// Counts a screen each time the route on top changes.
void trackScreens(GoRouter router) {
  String? last;
  router.routerDelegate.addListener(() {
    final p = routePattern(router.routerDelegate.currentConfiguration);
    if (p.isEmpty || p == last) return;
    last = p;
    Usage.screen(p);
  });
}

class UsageConsentNotifier extends AsyncNotifier<UsageConsent> {
  @override
  Future<UsageConsent> build() => Usage.readConsent();

  Future<void> set(bool on) async {
    await Usage.setConsent(on);
    state = AsyncValue.data(on ? UsageConsent.optedIn : UsageConsent.optedOut);
  }
}

final usageConsentProvider =
    AsyncNotifierProvider<UsageConsentNotifier, UsageConsent>(
        UsageConsentNotifier.new);
