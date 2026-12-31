import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Somewhere to reach a client: who or what it is, and the number or address.
typedef ContactPoint = ({String label, String value});

/// Call and Email. With more than one to choose from, asks which.
class ContactButtons extends StatelessWidget {
  final List<ContactPoint> phones;
  final List<ContactPoint> emails;

  const ContactButtons(
      {super.key, required this.phones, required this.emails});

  @override
  Widget build(BuildContext context) {
    if (phones.isEmpty && emails.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          if (phones.isNotEmpty)
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => _go(context, 'tel', phones),
                icon: const Icon(Icons.phone_outlined),
                label: const Text('Call'),
              ),
            ),
          if (phones.isNotEmpty && emails.isNotEmpty) const SizedBox(width: 12),
          if (emails.isNotEmpty)
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => _go(context, 'mailto', emails),
                icon: const Icon(Icons.mail_outline),
                label: const Text('Email'),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _go(
      BuildContext context, String scheme, List<ContactPoint> points) async {
    final value = points.length == 1
        ? points.first.value
        : await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            builder: (sheet) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in points)
                    ListTile(
                      leading: Icon(scheme == 'tel'
                          ? Icons.phone_outlined
                          : Icons.mail_outline),
                      title: Text(p.label),
                      subtitle: Text(p.value),
                      onTap: () => Navigator.pop(sheet, p.value),
                    ),
                ],
              ),
            ),
          );
    if (value == null) return;
    final path =
        scheme == 'tel' ? value.replaceAll(RegExp(r'[^0-9+*#,;]'), '') : value;
    var ok = false;
    try {
      ok = await launchUrl(Uri(scheme: scheme, path: path));
    } catch (_) {
      // Tablets often have nothing that makes calls.
    }
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(scheme == 'tel'
              ? 'This device can\'t make calls. The number is $value'
              : 'No email app is set up. The address is $value')));
    }
  }
}
