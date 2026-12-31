import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/list_filters.dart';
import '../../core/util.dart';
import '../../core/widgets.dart';
import '../clients/client_model.dart';
import '../clients/client_repository.dart';
import 'contact_model.dart';
import 'contact_repository.dart';

class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({super.key});

  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  String _search = '';
  bool _showArchived = false;

  FilterPicks _picks = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_fromRoute) return;
    _fromRoute = true;
    _picks = filterPicksFromRoute(context);
  }

  bool _fromRoute = false;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(contactsProvider);
    final clients = {
      for (final c in ref.watch(clientsProvider).value ?? const <Client>[])
        c.id: c.name
    };
    final filters = [
      ListFilter<Contact>('Role', (c) => [
            if (c.primary) 'Primary',
            for (final (field, name) in const [
              ('contact_important', 'Important'),
              ('contact_billing', 'Billing'),
              ('contact_technical', 'Technical'),
            ])
              if (toBool(c.raw[field])) name,
          ]),
      ListFilter<Contact>('Client', (c) => [clients[c.clientId]]),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Contacts')),
      body: Column(
        children: [
          SearchFilterBar<Contact>(
            hint: 'Search contacts…',
            onSearch: (v) => setState(() => _search = v),
            filters: filters,
            rows: async.value ?? const [],
            picks: _picks,
            onPicks: (v) => setState(() => _picks = v),
          ),
          if (_showArchived || (async.value?.any((c) => c.archived) ?? false))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ShowArchivedChip(
                  selected: _showArchived,
                  onSelected: (v) => setState(() => _showArchived = v),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: async.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorView(
                  error: e, onRetry: () => ref.invalidate(contactsProvider)),
              data: (list) {
                final filtered = list.where((c) {
                  if (!_showArchived && c.archived) return false;
                  if (!passesFilters(c, filters, _picks)) return false;
                  if (_search.isEmpty) return true;
                  final hay =
                      '${c.name ?? ''} ${c.email ?? ''} ${c.title ?? ''}'
                          .toLowerCase();
                  return hay.contains(_search);
                }).toList();
                if (filtered.isEmpty) {
                  return const EmptyView(
                      icon: Icons.contacts_outlined, title: 'No contacts');
                }
                return ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final c = filtered[i];
                    return ListTile(
                      onTap: () => context.push('/contacts/${c.id}'),
                      leading: CircleAvatar(
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .primaryContainer,
                        child: Text(
                          (c.name ?? '?').characters.first.toUpperCase(),
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onPrimaryContainer),
                        ),
                      ),
                      title: Text(c.name ?? '(unnamed)'),
                      subtitle: Text([
                        if (c.title != null) c.title!,
                        if (c.email != null) c.email!,
                      ].join(' • ')),
                      trailing: c.archived
                          ? const ArchivedBadge()
                          : c.primary
                          ? const Icon(Icons.star, size: 18)
                          : const Icon(Icons.chevron_right),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
