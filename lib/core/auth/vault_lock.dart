import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/providers.dart';
import '../settings/app_settings.dart';
import 'app_lock.dart';

/// True once the user has unlocked the vault. Locks again a minute after
/// they leave the vault or the app, so copying a password into another app
/// and coming back doesn't ask twice.
class VaultLockNotifier extends Notifier<bool> {
  static const grace = Duration(minutes: 1);

  int _open = 0;
  Timer? _timer;
  DateTime? _hiddenAt;

  @override
  bool build() {
    ref.listen(credentialsProvider, (_, next) {
      if (next.value == null) lock();
    });
    final lifecycle = AppLifecycleListener(
      onHide: () => _hiddenAt = now(),
      onShow: () {
        final at = _hiddenAt;
        _hiddenAt = null;
        if (at != null && now().difference(at) >= grace) lock();
      },
    );
    ref.onDispose(() {
      lifecycle.dispose();
      _timer?.cancel();
    });
    return false;
  }

  @visibleForTesting
  DateTime Function() now = DateTime.now;

  void unlock() => state = true;
  void lock() => state = false;

  /// A vault screen opened.
  void enter() {
    _open++;
    _timer?.cancel();
  }

  /// A vault screen closed. The countdown starts with the last one.
  void leave() {
    if (--_open > 0) return;
    _timer?.cancel();
    _timer = Timer(grace, lock);
  }
}

final vaultLockProvider =
    NotifierProvider<VaultLockNotifier, bool>(VaultLockNotifier.new);

/// The vault lock is on and the user hasn't unlocked it.
final vaultLockedProvider = Provider<bool>((ref) {
  final on = ref.watch(appSettingsProvider).value?.requireVaultUnlock ?? false;
  return on && !ref.watch(vaultLockProvider);
});

/// Keeps a vault screen out of sight until the user unlocks the vault.
class VaultGate extends ConsumerStatefulWidget {
  final Widget child;

  const VaultGate({super.key, required this.child});

  @override
  ConsumerState<VaultGate> createState() => _VaultGateState();
}

class _VaultGateState extends ConsumerState<VaultGate> {
  late final VaultLockNotifier _lock;
  bool _shown = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _lock = ref.read(vaultLockProvider.notifier)..enter();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(vaultLockedProvider)) _prompt();
    });
  }

  @override
  void dispose() {
    _lock.leave();
    super.dispose();
  }

  Future<void> _prompt() async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await promptDeviceUnlock(ref.read(localAuthProvider),
        reason: 'Unlock the vault');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) _lock.unlock();
  }

  @override
  Widget build(BuildContext context) {
    final locked = ref.watch(vaultLockedProvider);
    if (!locked) _shown = true;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Stays alive while locked so a half-filled form isn't lost.
        if (_shown)
          Offstage(
            offstage: locked,
            child: ExcludeFocus(excluding: locked, child: widget.child),
          ),
        if (locked)
          Scaffold(
            appBar: AppBar(title: const Text('Vault')),
            body: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lock_outline,
                        size: 48, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 16),
                    Text('Vault locked',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: _busy ? null : _prompt,
                      icon: const Icon(Icons.fingerprint),
                      label: const Text('Unlock'),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
