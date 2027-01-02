import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../files/file_actions.dart';
import '../tickets/ticket_history.dart';
import '../tickets/ticket_model.dart';
import '../tickets/ticket_repository.dart';
import 'ai_repository.dart';
import 'ai_sheets.dart';

/// The ticket's AI tools. Nothing when the server offers none.
class TicketAiButton extends ConsumerStatefulWidget {
  final Ticket ticket;
  const TicketAiButton({super.key, required this.ticket});

  @override
  ConsumerState<TicketAiButton> createState() => _TicketAiButtonState();
}

class _TicketAiButtonState extends ConsumerState<TicketAiButton> {
  bool _busy = false;

  int get _id => widget.ticket.id;

  Future<TicketAi> _offeredNow() {
    ref.invalidate(ticketPageProvider(_id));
    return ref.read(ticketAiProvider(_id).future);
  }

  Future<void> _triage(AiRepository ai) async {
    setState(() => _busy = true);
    try {
      await ai.triage(_id);
      final after = await _offeredNow();
      if (!mounted) return;
      showMessage(
          context,
          after.suggestion == null
              ? 'AI agrees with the category and priority it has'
              : 'AI has a suggestion, at the top of the ticket');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final offered = ref.watch(ticketAiProvider(_id)).value;
    final ai = ref.watch(aiRepositoryProvider);
    if (ai == null || offered == null || !offered.any) {
      return const SizedBox.shrink();
    }
    return MenuAnchor(
      menuChildren: [
        if (offered.summary)
          MenuItemButton(
            leadingIcon: const Icon(Icons.short_text),
            onPressed: () => showTicketSummary(context, ai, _id,
                canSave: !widget.ticket.isClosed),
            child: const Text('Summarize'),
          ),
        if (offered.triage)
          MenuItemButton(
            leadingIcon: const Icon(Icons.low_priority),
            onPressed: () => _triage(ai),
            child: const Text('Suggest category and priority'),
          ),
        if (offered.document)
          MenuItemButton(
            leadingIcon: const Icon(Icons.description_outlined),
            onPressed: () => context.push('/tickets/$_id/document'),
            child: const Text('Write up as a document'),
          ),
        if (offered.kbArticle)
          MenuItemButton(
            leadingIcon: const Icon(Icons.menu_book_outlined),
            onPressed: () => context.push('/kb/new?ticket=$_id'),
            child: const Text('Write up for the Knowledge Base'),
          ),
      ],
      builder: (_, menu, _) => OutlinedButton.icon(
        onPressed:
            _busy ? null : () => menu.isOpen ? menu.close() : menu.open(),
        icon: _busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.auto_awesome),
        label: const Text('AI tools'),
      ),
    );
  }
}

/// What AI triage suggests, until someone applies or dismisses it.
class TriageCard extends ConsumerStatefulWidget {
  final int ticketId;
  const TriageCard({super.key, required this.ticketId});

  @override
  ConsumerState<TriageCard> createState() => _TriageCardState();
}

class _TriageCardState extends ConsumerState<TriageCard> {
  final _off = <String>{};
  bool _busy = false;

  Future<void> _run(Future<void> Function(AiRepository) what) async {
    final ai = ref.read(aiRepositoryProvider);
    if (ai == null) return;
    setState(() => _busy = true);
    try {
      await what(ai);
      ref.invalidate(ticketProvider(widget.ticketId));
      ref.invalidate(ticketsProvider);
      ref.invalidate(ticketPageProvider(widget.ticketId));
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(ticketAiProvider(widget.ticketId)).value?.suggestion;
    if (s == null) return const SizedBox.shrink();
    final picked = [
      for (final c in s.changes)
        if (!_off.contains(c.field)) c.field,
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              const Icon(Icons.auto_awesome, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text('AI suggests',
                    style: Theme.of(context).textTheme.titleSmall),
              ),
            ]),
            for (final c in s.changes)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: !_off.contains(c.field),
                onChanged: _busy || !s.canApply
                    ? null
                    : (on) => setState(() => on == true
                        ? _off.remove(c.field)
                        : _off.add(c.field)),
                title: Text(
                    '${c.field == 'priority' ? 'Priority' : 'Category'}: ${c.to}'),
                subtitle: Text(c.now == null ? 'None now' : 'Now ${c.now}'),
              ),
            if (s.why != null)
              Text(s.why!, style: Theme.of(context).textTheme.bodySmall),
            if (s.canApply)
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run((ai) => ai.dismissTriage(widget.ticketId)),
                    child: const Text('Dismiss'),
                  ),
                  FilledButton.tonal(
                    onPressed: _busy || picked.isEmpty
                        ? null
                        : () => _run(
                            (ai) => ai.applyTriage(widget.ticketId, picked)),
                    child: const Text('Apply'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
