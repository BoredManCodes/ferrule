import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/list_filters.dart';
import '../../core/widgets.dart';
import '../invoices/invoice_status.dart';
import 'client_model.dart';
import 'client_repository.dart';

class ClientsScreen extends ConsumerStatefulWidget {
  const ClientsScreen({super.key});

  @override
  ConsumerState<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends ConsumerState<ClientsScreen> {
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
    final async = ref.watch(clientsProvider);
    final overdue = ref.watch(overdueClientIdsProvider).value ?? const {};
    final filters = [
      ListFilter<Client>(
          'Invoices',
          (c) => [overdue.contains(c.id) ? 'Overdue' : 'Nothing overdue'],
          order: const ['Overdue', 'Nothing overdue']),
      ListFilter<Client>('Kind', (c) => [
            c.lead ? 'Lead' : 'Client',
            if (c.favorite) 'Favourite',
          ]),
      ListFilter<Client>('Type', (c) => [c.type]),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Clients'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () {
              ref.invalidate(clientsProvider);
              ref.invalidate(overdueClientIdsProvider);
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          SearchFilterBar<Client>(
            hint: 'Search clients…',
            onSearch: (v) => setState(() => _search = v),
            filters: filters,
            rows: async.value ?? const [],
            picks: _picks,
            onPicks: (v) => setState(() => _picks = v),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                if (_showArchived ||
                    (async.value?.any((c) => c.archived) ?? false))
                  ShowArchivedChip(
                  selected: _showArchived,
                  onSelected: (v) => setState(() => _showArchived = v),
                ),
              ],
            ),
          ),
          Expanded(
            child: async.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorView(
                error: e,
                onRetry: () => ref.invalidate(clientsProvider),
              ),
              data: (clients) {
                final filtered = clients.where((c) {
                  if (!_showArchived && c.archived) return false;
                  if (!passesFilters(c, filters, _picks)) return false;
                  if (_search.isEmpty) return true;
                  final hay =
                      '${c.name ?? ''} ${c.type ?? ''} ${c.email ?? ''}'
                          .toLowerCase();
                  return hay.contains(_search);
                }).toList();
                if (filtered.isEmpty) {
                  return const EmptyView(
                      icon: Icons.business_outlined, title: 'No clients');
                }
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(clientsProvider),
                  child: ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final c = filtered[i];
                      return ListTile(
                        onTap: () => context.push('/clients/${c.id}'),
                        leading: CircleAvatar(
                          backgroundColor: Theme.of(context)
                              .colorScheme
                              .tertiaryContainer,
                          child: Text(
                            (c.name ?? '?').characters.first.toUpperCase(),
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onTertiaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        title: Text(c.name ?? '(unnamed)'),
                        subtitle: Text([
                          if (c.type != null) c.type!,
                          if (c.email != null) c.email!,
                        ].join(' • ')),
                        trailing: c.archived
                            ? const ArchivedBadge()
                            : const Icon(Icons.chevron_right),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
