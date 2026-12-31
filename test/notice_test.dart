import 'dart:convert';

import 'package:ferrule/features/notifications/notice.dart';
import 'package:flutter_test/flutter_test.dart';

Notice _n(int id, String type, String text,
        {String? url, bool unread = true}) =>
    Notice(id: id, type: type, text: text, url: url, unread: unread);

void main() {
  final item = {
    'id': 5,
    'type': 'Ticket',
    'text': 'Ticket TCK-1 has been assigned to you',
    'url': '/agent/ticket.php?ticket_id=7&client_id=2',
    'client': 'Acme',
    'client_id': 2,
    'unread': true,
    'time': '2026-12-31T10:00:00+11:00',
    'time_full': 'Thu, Dec 31 2026 10:00 AM',
    'icon': 'life-ring',
    'tone': 'primary',
  };

  test('reads the feed as a map or as text', () {
    for (final body in [
      {'unread_count': 3, 'items': [item]},
      jsonEncode({'unread_count': 3, 'items': [item]}),
    ]) {
      final feed = parseNoticeFeed(body)!;
      expect(feed.unreadCount, 3);
      final n = feed.items.single;
      expect(n.id, 5);
      expect(n.type, 'Ticket');
      expect(n.client, 'Acme');
      expect(n.ticketId, 7);
      expect(n.unread, isTrue);
      expect(n.time, DateTime.utc(2026, 12, 30, 23));
    }
  });

  test('anything else is not the feed', () {
    for (final body in [
      null,
      '',
      '<html><body>Login</body></html>',
      {'items': []},
      {'unread_count': 1},
      [],
    ]) {
      expect(parseNoticeFeed(body), isNull, reason: '$body');
    }
  });

  group('for you', () {
    for (final (type, text, want) in [
      ('Ticket', 'Ticket TCK-1 - Subject: New ticket printer has been assigned to you by Sam', true),
      ('Ticket', 'Sam replied to Ticket TCK-1 - Subject: VPN that is assigned to you', true),
      ('Ticket', 'Sam needs your approval for ticket TCK-1 task Swap disk', true),
      ('Ticket', 'New ticket: web01 is down', true),
      ('Ticket', 'Some wording ITFlow adds later', true),
      ('Recurring Ticket', '2 recurring tickets have been assigned to you by Sam', true),
      ('Project', 'You now manage Office move', true),
      ('Ticket', 'New ticket from Example Co: Printer jam', false),
      ('Ticket', 'New ticket via email from Pat: Printer jam', false),
      ('Ticket', 'Email parser: a@example.com attempted to re-open ticket TCK-1', false),
      ('Ticket', 'Ticket TCK-1 was reopened from its guest link - VPN', false),
      ('Ticket SLA', 'anything', false),
      ('Pending Tickets', 'anything', false),
      ('Feedback', 'anything', false),
      ('Backup', 'anything', false),
      ('Invoice Paid', 'anything', false),
    ]) {
      test('$type: $text', () => expect(_n(1, type, text).forYou, want));
    }
  });

  test('folds unread items for one ticket, and nothing else', () {
    const t7 = '/agent/ticket.php?ticket_id=7';
    final rows = foldNotices([
      _n(1, 'Ticket', 'Assigned to you', url: t7),
      _n(9, 'Ticket', 'Sam replied', url: t7),
      _n(4, 'Ticket', 'Pat replied', url: t7),
      _n(3, 'Ticket', 'Old reply', url: t7, unread: false),
      _n(8, 'Ticket', 'New ticket from Acme: VPN', url: t7),
      _n(6, 'Project', 'You now manage A'),
      _n(5, 'Project', 'You now manage B'),
    ]);
    expect(rows.map((r) => r.ids), [
      [9, 4, 1],
      [8],
      [6],
      [5],
      [3],
    ]);
    expect(rows.first.latest.text, 'Sam replied');
  });

  test('reads the website page', () {
    final items = parseNoticePage('''
<div class="itflow-notify-item is-unread" role="listitem" data-id="12">
  <a class="itflow-notify-link" href="/agent/ticket.php?ticket_id=7&amp;client_id=2">
    <span class="itflow-notify-body"><span class="itflow-notify-top">
      <span class="itflow-notify-type">Ticket</span>
      <time class="itflow-notify-time" datetime="2026-12-31T10:00:00+11:00">10:00 AM</time></span>
      <span class="itflow-notify-text">A &lt;b&gt; reply</span>
      <span class="itflow-notify-client"><i class="fas"></i>Acme</span>
    </span></a></div>
<div class="itflow-notify-item " role="listitem" data-id="11">
  <a class="itflow-notify-link" href="#" data-no-link="1">
    <span class="itflow-notify-type">Ticket</span>
    <span class="itflow-notify-text">Older</span></a></div>''');
    expect(items.length, 2);
    final (a, b) = (items[0], items[1]);
    expect(
        (a.id, a.unread, a.type, a.text, a.client, a.url),
        (12, true, 'Ticket', 'A <b> reply', 'Acme',
            '/agent/ticket.php?ticket_id=7&client_id=2'));
    expect(a.time, DateTime.utc(2026, 12, 30, 23));
    expect((b.id, b.unread, b.url, b.client), (11, false, null, null));
    expect(parseNoticePage('<html><body>Nothing</body></html>'), isEmpty);
  });
}
