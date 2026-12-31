import 'dart:convert';

import 'package:html/parser.dart' as html_parser;

/// One entry in ITFlow's notification list.
class Notice {
  final int id;
  final String type;
  final String text;

  /// The page it's about, as a path on the ITFlow site.
  final String? url;
  final String? client;
  final bool unread;
  final DateTime? time;

  const Notice({
    required this.id,
    required this.type,
    required this.text,
    this.url,
    this.client,
    this.unread = true,
    this.time,
  });

  Notice copyWith({bool? unread}) => Notice(
        id: id,
        type: type,
        text: text,
        url: url,
        client: client,
        unread: unread ?? this.unread,
        time: time,
      );

  int? get ticketId => int.tryParse(
      Uri.tryParse(url ?? '')?.queryParameters['ticket_id'] ?? '');

  /// Whether this was meant for the person signed in. ITFlow doesn't record
  /// that, so it's read from the wording. Unknown wording counts as theirs,
  /// so a new kind of message is shown instead of buried.
  bool get forYou {
    if (!const {'Ticket', 'Recurring Ticket', 'Project'}.contains(type)) {
      return false;
    }
    if (_down.hasMatch(text)) return true;
    return !_toEveryone.any((p) => p.hasMatch(text));
  }

  static final _down = RegExp(r'^New ticket: .+ is down$');
  static final _toEveryone = [
    RegExp(r'^New ticket\b'),
    RegExp(r'^Email parser:'),
    RegExp(r'^Ticket \S+ was reopened from its guest link'),
  ];
}

/// A row in the inbox: one notice, or several unread ones about one ticket.
class NoticeRow {
  /// Newest first, never empty.
  final List<Notice> items;
  const NoticeRow(this.items);

  Notice get latest => items.first;
  List<int> get ids => [for (final n in items) n.id];
}

/// Reads the reply of ITFlow's bell feed, or null when it's something else,
/// as on a server from before it had one.
({int unreadCount, List<Notice> items})? parseNoticeFeed(Object? body) {
  var data = body;
  if (data is String) {
    try {
      data = jsonDecode(data);
    } on FormatException {
      return null;
    }
  }
  if (data is! Map) return null;
  final count = data['unread_count'];
  final items = data['items'];
  if (count is! int || items is! List) return null;
  return (
    unreadCount: count,
    items: [
      for (final i in items)
        if (i is Map && i['id'] is int)
          Notice(
            id: i['id'] as int,
            type: '${i['type'] ?? ''}',
            text: '${i['text'] ?? ''}',
            url: i['url'] as String?,
            client: i['client'] as String?,
            unread: i['unread'] == true,
            time: DateTime.tryParse('${i['time'] ?? ''}'),
          ),
    ],
  );
}

/// Reads the rows of the website's own notifications page.
List<Notice> parseNoticePage(String html) {
  final notices = <Notice>[];
  for (final row
      in html_parser.parse(html).querySelectorAll('.itflow-notify-item')) {
    final id = int.tryParse(row.attributes['data-id'] ?? '');
    if (id == null) continue;
    String? text(String selector) {
      final t = row.querySelector(selector)?.text.trim();
      return t == null || t.isEmpty ? null : t;
    }

    final link = row.querySelector('.itflow-notify-link');
    final linked =
        link != null && !link.attributes.containsKey('data-no-link');
    notices.add(Notice(
      id: id,
      type: text('.itflow-notify-type') ?? '',
      text: text('.itflow-notify-text') ?? '',
      url: linked ? link.attributes['href'] : null,
      client: text('.itflow-notify-client'),
      unread: row.classes.contains('is-unread'),
      time: DateTime.tryParse(
          row.querySelector('time')?.attributes['datetime'] ?? ''),
    ));
  }
  return notices;
}

/// Rows for the inbox, newest first. Unread notices about the same ticket
/// share one, as long as they're in the same group.
List<NoticeRow> foldNotices(Iterable<Notice> items) {
  final sorted = [...items]..sort((a, b) => b.id.compareTo(a.id));
  final rows = <Object, List<Notice>>{};
  for (final n in sorted) {
    final ticket = n.unread ? n.ticketId : null;
    final key = ticket == null ? n.id : (n.forYou, ticket);
    (rows[key] ??= []).add(n);
  }
  return [for (final r in rows.values) NoticeRow(r)];
}
