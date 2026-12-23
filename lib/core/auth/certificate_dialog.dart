import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../api/server_trust.dart';

/// Shows a server certificate the device can't verify. True means trust it.
Future<bool> showCertificateDialog(
    BuildContext context, UntrustedCertificate cert) async {
  final yes = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final server =
          cert.port == 443 ? cert.host : '${cert.host}:${cert.port}';
      return AlertDialog(
        icon: Icon(
          cert.changed ? Icons.gpp_bad_outlined : Icons.gpp_maybe_outlined,
          color: theme.colorScheme.error,
        ),
        title: Text(cert.changed
            ? 'Certificate has changed'
            : 'Certificate not trusted'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(cert.changed
                  ? '$server is using a different certificate from the one you '
                      'trusted. If nobody renewed it, someone may be '
                      'intercepting your connection and could read your '
                      'passwords. Check the fingerprint before you continue.'
                  : 'This device can\'t verify the certificate for $server. '
                      'Only trust it if this is your server and the '
                      'fingerprint matches. If it isn\'t yours, someone could '
                      'read your passwords.'),
              const SizedBox(height: 16),
              Text('SHA-256 fingerprint', style: theme.textTheme.labelMedium),
              SelectableText(
                formatFingerprint(cert.fingerprint),
                style: theme.textTheme.bodySmall
                    ?.copyWith(fontFamily: 'monospace'),
              ),
              const SizedBox(height: 12),
              Text('Issued by', style: theme.textTheme.labelMedium),
              Text(cert.issuer, style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              Text('Expires', style: theme.textTheme.labelMedium),
              Text(DateFormat.yMMMd().format(cert.expires.toLocal()),
                  style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Trust this certificate'),
          ),
        ],
      );
    },
  );
  return yes ?? false;
}

/// Asks before signing in to [server] without encryption. True means go on.
Future<bool> showHttpWarningDialog(BuildContext context, String server) async {
  final yes = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      icon: Icon(Icons.no_encryption_outlined,
          color: Theme.of(dialogContext).colorScheme.error),
      title: const Text('Connection isn\'t encrypted'),
      content: Text('$server didn\'t answer over https. Over http, anyone on '
          'the network could read your password.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Use http anyway'),
        ),
      ],
    ),
  );
  return yes ?? false;
}

/// `4fa2...` as `4F:A2:...`, the way browsers and openssl show it.
String formatFingerprint(String hex) => RegExp('..')
    .allMatches(hex.toUpperCase())
    .map((m) => m.group(0))
    .join(':');
