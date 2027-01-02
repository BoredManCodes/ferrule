// What was changed on a ticket, read off the website's page and placed between
// the replies.
import 'package:ferrule/features/tickets/reply_model.dart';
import 'package:ferrule/features/tickets/ticket_history.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String event(String text, int at) => '<div class="ticket-event">'
    '<span class="ticket-event-icon"></span>'
    '<span class="ticket-event-text">$text</span>'
    '<span class="ticket-event-when" data-time-ago="$at">1 day ago</span></div>';
String replyAt(int id, int at) =>
    '<article class="ticket-msg" id="reply-$id" data-at="$at"></article>';
String page(List<String> items) =>
    '<div class="ticket-thread">${items.join()}</div>';

TicketReply reply(int id) => TicketReply(
    id: id, authorName: 'Sam', type: ReplyType.internal, bodyHtml: '$id');

List<String> order(List<TicketReply> replies, TicketHistory h) => [
      for (final i in ticketThread(replies, h))
        if (i is TicketReply)
          '${i.id}'
        else
          (i as List<TicketChange>).map((c) => c.text).join('+'),
    ];

void main() {
  final newestFirst = [
    event('Sam closed it', 400),
    replyAt(2, 300),
    event('Sam &amp; Jo', 200),
    '<div class="ticket-event-more" hidden>${event('b', 200)}</div>',
    replyAt(1, 100),
    event('opened', 50),
  ];
  const expected = ['Sam closed it', '2', 'Sam & Jo+b', '1', 'opened'];

  test('changes go between the replies they came between', () {
    expect(order([reply(2), reply(1)], parseTicketHistory(page(newestFirst))),
        expected);
  });

  test('a page set to oldest first reads the same', () {
    final oldestFirst = [
      event('opened', 50),
      replyAt(1, 100),
      event('b', 200),
      event('Sam &amp; Jo', 200),
      replyAt(2, 300),
      event('Sam closed it', 400),
    ];
    expect(order([reply(2), reply(1)], parseTicketHistory(page(oldestFirst))),
        expected);
  });

  test('a reply newer than the page goes on top', () {
    expect(
        order([reply(3), reply(2), reply(1)],
            parseTicketHistory(page(newestFirst))),
        ['3', ...expected]);
  });

  test('no replies, and no history', () {
    final h = parseTicketHistory(page([event('opened', 50)]));
    expect(order([], h), ['opened']);
    final old = parseTicketHistory('<div class="ticket-thread"></div>');
    expect(order([reply(1)], old), ['1']);
  });

  testWidgets('a long run folds and opens', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TicketChanges([
          for (var i = 1; i <= 5; i++) TicketChange('change $i', DateTime(2027)),
        ]),
      ),
    ));
    expect(find.textContaining('change 2'), findsOneWidget);
    expect(find.textContaining('change 3'), findsNothing);
    await tester.tap(find.text('3 more changes'));
    await tester.pump();
    expect(find.textContaining('change 5'), findsOneWidget);
  });
}
