import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/util.dart';
import '../../core/widgets.dart';
import 'client_model.dart';
import 'client_repository.dart';

class ClientFormScreen extends ConsumerWidget {
  final int id;
  const ClientFormScreen({super.key, required this.id});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(clientProvider(id));
    return Scaffold(
      appBar: AppBar(title: const Text('Edit Client')),
      body: client.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(
            error: e, onRetry: () => ref.invalidate(clientProvider(id))),
        data: (c) => c == null
            ? const EmptyView(icon: Icons.search_off, title: 'Not found')
            : _ClientForm(client: c),
      ),
    );
  }
}

class _ClientForm extends ConsumerStatefulWidget {
  final Client client;
  const _ClientForm({required this.client});

  @override
  ConsumerState<_ClientForm> createState() => _ClientFormState();
}

class _ClientFormState extends ConsumerState<_ClientForm> {
  final _formKey = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _text;
  late bool _lead = widget.client.lead;
  bool _busy = false;

  /// Newer ITFlow keeps the rate and net terms on a contract instead.
  bool get _hasTerms => widget.client.raw.containsKey('client_rate');

  @override
  void initState() {
    super.initState();
    _text = {
      for (final f in const [
        'client_name',
        'client_type',
        'client_abbreviation',
        'client_website',
        'client_referral',
        'client_currency_code',
        'client_tax_id_number',
        'client_notes',
        'client_rate',
        'client_net_terms',
      ])
        f: TextEditingController(text: str(widget.client.raw[f]) ?? ''),
    };
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    // Only what changed, so nothing else on the client is touched.
    final changes = <String, dynamic>{
      for (final e in _text.entries)
        if (e.value.text.trim() != (str(widget.client.raw[e.key]) ?? '').trim())
          e.key: e.value.text.trim(),
      // ITFlow has used both names for this.
      if (_lead != widget.client.lead) ...{
        'client_is_lead': _lead ? 1 : 0,
        'client_lead': _lead ? 1 : 0,
      },
    };
    if (changes.isEmpty) {
      context.pop();
      return;
    }
    setState(() => _busy = true);
    String? error;
    try {
      error = await ref
          .read(clientRepositoryProvider)
          .update(widget.client.id, changes);
    } catch (e) {
      error = e.toString();
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error ?? 'Client updated')));
    if (error != null) return;
    ref.invalidate(clientsProvider);
    ref.invalidate(clientProvider(widget.client.id));
    context.pop();
  }

  String? _number(String? v) =>
      v == null || v.trim().isEmpty || double.tryParse(v.trim()) != null
          ? null
          : 'Enter a number';

  Widget _field(
    String key,
    String label, {
    IconData? icon,
    int lines = 1,
    int? maxLength,
    TextInputType? keyboard,
    TextCapitalization caps = TextCapitalization.none,
    String? Function(String?)? validator,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: _text[key],
          maxLines: lines,
          maxLength: maxLength,
          keyboardType: keyboard,
          textCapitalization: caps,
          validator: validator,
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: icon == null ? null : Icon(icon),
            alignLabelWithHint: lines > 1,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _field('client_name', 'Name',
              icon: Icons.business_outlined,
              caps: TextCapitalization.words,
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Required' : null),
          _field('client_type', 'Type', icon: Icons.category_outlined),
          _field('client_abbreviation', 'Abbreviation', maxLength: 6),
          _field('client_website', 'Website',
              icon: Icons.public, keyboard: TextInputType.url),
          _field('client_referral', 'Referral'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lead'),
            subtitle: const Text('Not a paying client yet'),
            value: _lead,
            onChanged: (v) => setState(() => _lead = v),
          ),
          const SizedBox(height: 12),
          Text('Billing', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          if (_hasTerms) ...[
            _field('client_rate', 'Hourly rate',
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                validator: _number),
            _field('client_net_terms', 'Net terms (days)',
                keyboard: TextInputType.number, validator: _number),
          ],
          _field('client_currency_code', 'Currency',
              maxLength: 3,
              caps: TextCapitalization.characters,
              validator: (v) =>
                  RegExp(r'^([A-Za-z]{3})?$').hasMatch((v ?? '').trim())
                      ? null
                      : 'Three letters, such as AUD'),
          _field('client_tax_id_number', 'Tax ID'),
          _field('client_notes', 'Notes', lines: 5),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _save,
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.check),
            label: Text(_busy ? 'Saving…' : 'Save Changes'),
          ),
        ],
      ),
    );
  }
}
