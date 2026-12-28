import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:url_launcher/url_launcher.dart';

final _listing = Uri.parse(
    'https://play.google.com/store/apps/details?id=com.bordertechsolutions.ferrule');

/// The newer build Google Play has for this phone, or null. Play rolls out to
/// phones at different times, so only Play knows what this one can install.
class AppUpdateNotifier extends Notifier<int?> {
  // The plugin adds another listener on every check, so don't ask on each resume.
  static const _hold = Duration(hours: 1);
  DateTime? _checkedAt;

  @override
  int? build() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    final lifecycle = AppLifecycleListener(onResume: _check);
    ref.onDispose(lifecycle.dispose);
    Future.microtask(_check);
    return null;
  }

  Future<void> _check() async {
    final last = _checkedAt;
    if (last != null && DateTime.now().difference(last) < _hold) return;
    _checkedAt = DateTime.now();
    try {
      final info = await InAppUpdate.checkForUpdate();
      if (!ref.mounted) return;
      state = _available(info) ? info.availableVersionCode : null;
    } catch (_) {
      // Offline, or not installed from Play. Keep the last answer.
    }
  }
}

final appUpdateProvider =
    NotifierProvider<AppUpdateNotifier, int?>(AppUpdateNotifier.new);

bool _available(AppUpdateInfo info) =>
    info.updateAvailability == UpdateAvailability.updateAvailable ||
    info.updateAvailability ==
        UpdateAvailability.developerTriggeredUpdateInProgress;

/// Opens Play's own update screen, which restarts the app when it's done.
/// Falls back to the store listing if Play won't start it from here.
Future<void> startAppUpdate() async {
  try {
    // One check can only start one update, so always check again.
    final info = await InAppUpdate.checkForUpdate()
        .timeout(const Duration(seconds: 8));
    if (_available(info) && info.immediateUpdateAllowed) {
      final result = await InAppUpdate.performImmediateUpdate();
      if (result != AppUpdateResult.inAppUpdateFailed) return;
    }
  } catch (_) {}
  try {
    await launchUrl(_listing, mode: LaunchMode.externalApplication);
  } catch (_) {}
}
