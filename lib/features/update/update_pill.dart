import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/providers.dart';
import '../../core/auth/app_lock.dart';
import '../../core/settings/app_settings.dart';
import '../../core/settings/ui_prefs.dart';
import 'play_update.dart';

/// Shows in the Home bar while Google Play has a newer version. Also explains
/// it in a popup, once per version. Never blocks the app.
class UpdatePill extends ConsumerStatefulWidget {
  const UpdatePill({super.key});

  @override
  ConsumerState<UpdatePill> createState() => _UpdatePillState();
}

class _UpdatePillState extends ConsumerState<UpdatePill> {
  static const _kPrompted = 'update.promptedBuild';
  int? _asked;

  Future<void> _popupOnce(int build) async {
    if (!mounted || _asked == build) return;
    _asked = build;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getInt(_kPrompted) == build || !mounted) return;
    unawaited(prefs.setInt(_kPrompted, build));
    final update = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Update available'),
        content: const Text(
            'A new version of Ferrule is on Google Play.\n\n'
            'Running behind is not recommended. You miss fixes, and an old '
            'version can stop working when your ITFlow server updates.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Update'),
          ),
        ],
      ),
    );
    if (update == true) await startAppUpdate();
  }

  @override
  Widget build(BuildContext context) {
    final build = ref.watch(appUpdateProvider);
    // Hold the popup until Home is really in front: signed in, unlocked, tour
    // done, and no other page on top.
    final ready = ref.watch(credentialsProvider).value != null &&
        ref.watch(appSettingsProvider).hasValue &&
        !ref.watch(lockRequiredProvider) &&
        (ref.watch(uiPrefsProvider).value?.tourDone ?? false) &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (build == null) return const SizedBox.shrink();
    if (ready && _asked != build) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _popupOnce(build));
    }
    return Tooltip(
      message: 'Update Ferrule from Google Play',
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          minimumSize: const Size(0, 32),
          shape: const StadiumBorder(),
          textStyle: Theme.of(context).textTheme.labelLarge,
        ),
        onPressed: startAppUpdate,
        icon: const Icon(Icons.system_update, size: 18),
        label: const Text('Update'),
      ),
    );
  }
}
