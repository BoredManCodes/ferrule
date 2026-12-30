import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/sentry/sentry_config.dart';
import '../../core/settings/crash_consent.dart';
import '../../core/usage/usage.dart';

/// Asks about crash reports and usage counts, each with its own switch and
/// both off. Someone who answered about crash reports before usage counts
/// existed is only asked about the new one.
class ConsentScreen extends ConsumerStatefulWidget {
  const ConsentScreen({super.key});

  @override
  ConsumerState<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends ConsumerState<ConsentScreen> {
  late final bool _askCrash = sentryConfigured &&
      ref.read(crashConsentProvider).value == CrashConsent.unset;
  late final bool _askUsage = usageConfigured &&
      ref.read(usageConsentProvider).value == UsageConsent.unset;
  bool _crash = false;
  bool _usage = false;
  bool _busy = false;

  Future<void> _save({required bool crash, required bool usage}) async {
    if (_busy) return;
    setState(() => _busy = true);
    if (_askUsage) await ref.read(usageConsentProvider.notifier).set(usage);
    if (_askCrash) {
      final n = ref.read(crashConsentProvider.notifier);
      await (crash ? n.optIn() : n.optOut());
    }
    // The router moves on once both have an answer.
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final picked = _crash || _usage;
    final both = _askCrash && _askUsage;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Help improve Ferrule',
                      style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  Text(
                    both
                        ? 'Two things you can share. Both are off unless you '
                            'turn them on, and the app works the same either way.'
                        : 'This is off unless you turn it on, and the app '
                            'works the same either way.',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 20),
                  if (_askCrash)
                    _Choice(
                      icon: Icons.bug_report_outlined,
                      title: 'Crash reports',
                      text: 'When something breaks, sends the error, app and '
                          'Android version and phone model to Sentry, plus '
                          'timings from about 1 in 10 sessions.',
                      value: _crash,
                      onChanged:
                          _busy ? null : (v) => setState(() => _crash = v),
                    ),
                  if (_askUsage)
                    _Choice(
                      icon: Icons.bar_chart,
                      title: 'Anonymous usage counts',
                      text: 'Which screens, features and options get used and '
                          'how often, with the app version. A random ID that '
                          'changes every month counts active users. Goes to '
                          "the developer's own server, not an ad or analytics "
                          'company.',
                      value: _usage,
                      onChanged:
                          _busy ? null : (v) => setState(() => _usage = v),
                    ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.shield_outlined,
                          size: 18, color: scheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Ferrule never adds your name, email, server '
                          'address, passwords, or anything from your tickets, '
                          'clients or vault.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () => context.push('/privacy'),
                        child: const Text('Privacy policy'),
                      ),
                      if (_askUsage)
                        TextButton(
                          onPressed: () => launchUrl(Uri.parse(usageCodeUrl),
                              mode: LaunchMode.externalApplication),
                          child: const Text('See the code that counts'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => picked
                            ? _save(crash: _crash, usage: _usage)
                            : _save(crash: true, usage: true),
                    child: Text(picked
                        ? 'Continue'
                        : both
                            ? 'Share both'
                            : 'Turn on'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed:
                        _busy ? null : () => _save(crash: false, usage: false),
                    child: const Text('No thanks'),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Change this any time in Settings, Privacy.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _Choice({
    required this.icon,
    required this.title,
    required this.text,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        clipBehavior: Clip.antiAlias,
        child: SwitchListTile(
          contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          secondary: Icon(icon),
          title: Text(title),
          subtitle: Text(text),
          value: value,
          onChanged: onChanged,
        ),
      );
}
