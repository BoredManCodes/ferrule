import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/itflow_web_client.dart';
import '../api/providers.dart';
import 'app_settings.dart';

enum BrandingStatus { idle, detecting, failed }

/// Reads the company name and accent colour off the ITFlow site.
class BrandingNotifier extends Notifier<BrandingStatus> {
  static const retryDelay = Duration(seconds: 3);

  Future<void>? _running;

  @override
  BrandingStatus build() => BrandingStatus.idle;

  Future<void> detect() =>
      _running ??= _detect().whenComplete(() => _running = null);

  Future<void> _detect() async {
    // Called while the credentials are still changing, when the web client
    // provider hands back the old value. Wait for that to settle first.
    await Future<void>.delayed(Duration.zero);
    await ref.read(appSettingsProvider.future);
    if (!ref.mounted) return;
    state = BrandingStatus.detecting;
    var found = false;
    for (var attempt = 0; attempt < 3; attempt++) {
      if (attempt > 0) await Future<void>.delayed(retryDelay * attempt);
      if (!ref.mounted) return;
      final creds = ref.read(credentialsProvider).value;
      if (creds == null) break;
      // Without a web login the name is still on the public login page.
      final web = ref.read(itflowWebClientProvider);
      final client = web ??
          ItflowWebClient(baseUrl: creds.instanceUrl, email: '', password: '');
      final b = await client.fetchInstanceBranding();
      if (!ref.mounted) return;
      // Signed out or moved to another server while that ran.
      if (ref.read(credentialsProvider).value?.instanceUrl !=
          creds.instanceUrl) {
        break;
      }
      final settings = ref.read(appSettingsProvider.notifier);
      if (b.name != null) await settings.setCachedInstanceName(b.name!);
      if (b.accent != null) await settings.setCachedInstanceAccent(b.accent!);
      found = web == null ? b.name != null : b.accent != null;
      // Trying a refused login again risks a lockout or a second 2FA prompt.
      if (found || b.refused) break;
    }
    if (ref.mounted) {
      state = found ? BrandingStatus.idle : BrandingStatus.failed;
    }
  }
}

final brandingProvider =
    NotifierProvider<BrandingNotifier, BrandingStatus>(BrandingNotifier.new);
