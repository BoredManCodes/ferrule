import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/list_filters.dart';
import '../../core/widgets.dart';
import '../clients/client_model.dart';
import '../clients/client_repository.dart';
import 'ticket_model.dart';
import 'ticket_repository.dart';
import '../onboarding/tips.dart';

class TicketsScreen extends ConsumerStatefulWidget {
  const TicketsScreen({super.key});

  @override
  ConsumerState<TicketsScreen> createState() => _TicketsScreenState();
}

class _TicketsScreenState extends ConsumerState<TicketsScreen> {
  String _filter = 'open';
  String _search = '';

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
    final async = ref.watch(ticketsProvider);
    final clients = {
      for (final c in ref.watch(clientsProvider).value ?? const <Client>[])
        c.id: c.name
    };
    final filters = [
      ListFilter<Ticket>('Priority', (t) => [t.priority],
          order: const ['Urgent', 'Critical', 'High', 'Medium', 'Low']),
      ListFilter<Ticket>('Status', (t) => [t.statusName]),
      ListFilter<Ticket>('Assigned', (t) => [
            (t.assignedTo ?? 0) == 0 ? 'Unassigned' : 'Assigned',
          ]),
      ListFilter<Ticket>('Client', (t) => [clients[t.clientId]]),
    ];
    final loadProgress = ref.watch(ticketLoadProgressProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tickets'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(ticketsProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/tickets/new'),
        icon: const Icon(Icons.add),
        label: const Text('New Ticket'),
      ),
      body: Column(
        children: [
          const FirstVisitTip(
            id: 'tickets.list',
            text:
                'Search by subject, number or client, and switch between open and resolved below. Tap + to raise a ticket for a client.',
          ),
          SearchFilterBar<Ticket>(
            hint: 'Search tickets…',
            onSearch: (v) => setState(() => _search = v),
            filters: filters,
            rows: async.value ?? const [],
            picks: _picks,
            onPicks: (v) => setState(() => _picks = v),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                for (final f in const ['open', 'resolved', 'all'])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(f[0].toUpperCase() + f.substring(1)),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: async.when(
              loading: () => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 12),
                    Text(
                      loadProgress > 0
                          ? 'Loaded $loadProgress tickets…'
                          : 'Loading tickets…',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              error: (e, _) => ErrorView(
                error: e,
                onRetry: () => ref.invalidate(ticketsProvider),
              ),
              data: (tickets) {
                final filtered = tickets.where((t) {
                  if (_filter == 'open' && t.isResolved) return false;
                  if (_filter == 'resolved' && !t.isResolved) return false;
                  if (!passesFilters(t, filters, _picks)) return false;
                  if (_search.isEmpty) return true;
                  final hay =
                      '${t.subject ?? ''} ${t.displayNumber} ${t.details ?? ''} ${clients[t.clientId] ?? ''}'
                          .toLowerCase();
                  return hay.contains(_search);
                }).toList()
                  ..sort((a, b) => b.id.compareTo(a.id));
                if (filtered.isEmpty) {
                  return EmptyView(
                    icon: Icons.confirmation_number_outlined,
                    title: 'No tickets',
                    message: _filter == 'open'
                        ? 'No open tickets — nice work.'
                        : 'Nothing matches.',
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(ticketsProvider),
                  child: ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) => _TicketTile(
                        ticket: filtered[i],
                        client: clients[filtered[i].clientId]),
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

class _TicketTile extends StatelessWidget {
  final Ticket ticket;
  final String? client;
  const _TicketTile({required this.ticket, this.client});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final priorityColor = switch (ticket.priority?.toLowerCase()) {
      'critical' => Colors.red,
      'high' => Colors.orange,
      'medium' => Colors.amber,
      'low' => Colors.green,
      _ => scheme.onSurfaceVariant,
    };
    return ListTile(
      onTap: () => context.push('/tickets/${ticket.id}'),
      leading: CircleAvatar(
        backgroundColor: priorityColor.withValues(alpha: 0.15),
        child: Icon(
          ticket.isResolved
              ? Icons.check_circle_outline
              : Icons.confirmation_number_outlined,
          color: ticket.isResolved ? Colors.green : priorityColor,
        ),
      ),
      title: Text(
        ticket.subject ?? '(no subject)',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (client != null)
            Text(client!, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: '${ticket.displayNumber} • '),
              TextSpan(
                  text: ticket.priority ?? 'Medium',
                  style: TextStyle(color: priorityColor)),
              if (ticket.createdAt != null)
                TextSpan(
                    text: ' • ${DateFormat.MMMd().format(ticket.createdAt!)}'),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
    );
  }
}
