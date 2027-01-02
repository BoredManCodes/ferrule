// What was changed on a ticket and when: closed, reassigned, priority and so
// on. ITFlow's API doesn't have it, so it's read off the website's ticket page.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:intl/intl.dart';

import '../../core/api/providers.dart';
import 'reply_model.dart';

class TicketChange {
  final String text;
  final DateTime at;
  const TicketChange(this.text, this.at);
}

class TicketHistory {
  /// Newest first.
  final List<TicketChange> changes;

  /// When each reply on the page was made, by reply id.
  final Map<int, DateTime> replyTimes;
  const TicketHistory({this.changes = const [], this.replyTimes = const {}});
}

DateTime? _time(String? seconds) {
  final s = int.tryParse(seconds ?? '');
  return s == null ? null : DateTime.fromMillisecondsSinceEpoch(s * 1000);
}

/// Empty from servers older than December 2026. Those write the same things as
/// notes among the replies.
TicketHistory parseTicketHistory(String page) {
  if (!page.contains('ticket-event-text')) return const TicketHistory();
  final doc = html_parser.parse(page);
  final changes = <TicketChange>[];
  for (final e in doc.querySelectorAll('.ticket-thread .ticket-event')) {
    final text = (e.querySelector('.ticket-event-text')?.text ?? '').trim();
    final at = _time(
        e.querySelector('[data-time-ago]')?.attributes['data-time-ago']);
    if (text.isNotEmpty && at != null) changes.add(TicketChange(text, at));
  }
  // An agent can have the page oldest first. Turned round rather than sorted,
  // so changes made in the same second stay in order.
  if (changes.length > 1 && changes.first.at.isBefore(changes.last.at)) {
    changes.setAll(0, changes.reversed.toList());
  }
  final times = <int, DateTime>{};
  for (final e in doc.querySelectorAll('.ticket-thread [id^="reply-"]')) {
    final id = int.tryParse(e.id.substring('reply-'.length));
    final at = _time(e.attributes['data-at']);
    if (id != null && at != null) times[id] = at;
  }
  return TicketHistory(changes: changes, replyTimes: times);
}

/// [replies] with the changes between them, newest first. Each item is a
/// [TicketReply] or a run of changes, a `List<TicketChange>`.
List<Object> ticketThread(List<TicketReply> replies, TicketHistory history) {
  final times = history.replyTimes;
  final newestKnown =
      times.keys.fold<int>(0, (newest, id) => id > newest ? id : newest);
  final out = <Object>[];
  var next = 0;
  for (final r in replies) {
    final at = times[r.id];
    final run = <TicketChange>[];
    // One the page doesn't have is either newer than the page, and goes first,
    // or older than it reaches, and goes last.
    while (next < history.changes.length &&
        (at == null
            ? r.id < newestKnown
            : !history.changes[next].at.isBefore(at))) {
      run.add(history.changes[next++]);
    }
    if (run.isNotEmpty) out.add(run);
    out.add(r);
  }
  if (next < history.changes.length) out.add(history.changes.sublist(next));
  return out;
}

/// The website's page for a ticket. Null without an ITFlow login.
final ticketPageProvider =
    FutureProvider.autoDispose.family<String?, int>((ref, id) async {
  final web = ref.watch(itflowWebClientProvider);
  // Long tickets hold back older replies, and the changes among them.
  return web?.fetchAgentHtml('agent/ticket.php',
      query: {'ticket_id': id, 'replies': 'all'});
});

final ticketHistoryProvider =
    FutureProvider.autoDispose.family<TicketHistory, int>((ref, id) async {
  final page = await ref.watch(ticketPageProvider(id).future);
  return page == null ? const TicketHistory() : parseTicketHistory(page);
});

/// The website's own pick of words, in its order: a task's name could hold any
/// of the others.
const _icons = {
  'the task ': Icons.task_alt,
  'all tasks ': Icons.task_alt,
  'took the ticket': Icons.person_outline,
  'pinned': Icons.push_pin_outlined,
  'merged': Icons.merge,
  'reopen': Icons.replay,
  'resolved': Icons.check_circle_outline,
  'closed': Icons.lock_outline,
  'status': Icons.swap_horiz,
  'assign': Icons.person_outline,
  'agent': Icons.people_outline,
  'priority': Icons.flag_outlined,
  'schedul': Icons.event_available_outlined,
  'book': Icons.event_available_outlined,
  'created': Icons.add_circle_outline,
  'opened': Icons.add_circle_outline,
};

/// A run of changes. More than three show the first two and fold the rest.
class TicketChanges extends StatefulWidget {
  final List<TicketChange> changes;
  const TicketChanges(this.changes, {super.key});

  @override
  State<TicketChanges> createState() => _TicketChangesState();
}

class _TicketChangesState extends State<TicketChanges> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final all = widget.changes;
    final shown = _open || all.length <= 3 ? all : all.take(2).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final c in shown) _line(context, c),
          if (shown.length < all.length)
            TextButton(
              onPressed: () => setState(() => _open = true),
              child: Text('${all.length - shown.length} more changes'),
            ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, TicketChange c) {
    final theme = Theme.of(context);
    final grey = theme.colorScheme.onSurfaceVariant;
    final text = ' ${c.text}'.toLowerCase();
    final icon = _icons.entries
        .where((e) => text.contains(e.key))
        .map((e) => e.value)
        .firstOrNull;
    final day = c.at.year == DateTime.now().year
        ? DateFormat.MMMd()
        : DateFormat.yMMMd();
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon ?? Icons.edit_outlined, size: 16, color: grey),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(text: c.text, children: [
                  TextSpan(
                    text: '  ${day.add_jm().format(c.at)}',
                    style: TextStyle(color: theme.colorScheme.outline),
                  ),
                ]),
                style: theme.textTheme.bodySmall?.copyWith(color: grey),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
