import 'dart:convert';
import 'dart:typed_data';

import 'package:ferrule/core/api/itflow_web_client.dart';
import 'package:ferrule/core/api/providers.dart';
import 'package:ferrule/features/files/file_actions.dart';
import 'package:ferrule/features/files/ticket_attachments.dart';
import 'package:ferrule/features/files/ticket_files.dart';
import 'package:ferrule/features/tickets/ticket_model.dart';
import 'package:ferrule/features/tickets/ticket_repository.dart';
import 'package:ferrule/features/timer/log_reply_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

/// ITFlow's develop ticket page: a picture and a PDF.
const _newPage = '''
<div class="ticket-msg-files">
<div class="mt-1 itflow-ticket-attachment" data-ticket-attachment="7">
 <a href="ticket_attachment.php?attachment_id=7&amp;action=view"><img src="ticket_attachment.php?attachment_id=7&amp;thumb=1"></a>
 <a href="ticket_attachment.php?attachment_id=7&amp;action=view" class="text-break text-reset">rack &amp; stack.JPG</a>
 <span class="small"><a href="ticket_attachment.php?attachment_id=7&amp;action=view">View</a><a class="ms-2" href="ticket_attachment.php?attachment_id=7">Download</a></span>
</div>
<div class="mt-1 itflow-ticket-attachment" data-ticket-attachment="8">
 <span class="align-middle"><span>PDF</span></span><span class="text-break">quote.pdf</span>
 <span class="small"><a href="ticket_attachment.php?attachment_id=8&amp;action=view">View</a><a class="ms-2" href="ticket_attachment.php?attachment_id=8">Download</a></span>
</div></div>
<p><img src="/agent/ticket_attachment.php?attachment_id=9&amp;action=view"></p>''';

/// The release before: the name is loose text between the icon and the links.
const _oldPage = '''
<div><span class="me-1 align-middle"><span>PDF</span></span>old report.pdf
<a class="ms-2 small" href="ticket_attachment.php?attachment_id=3&action=view">View</a>
<a class="ms-2 small" href="ticket_attachment.php?attachment_id=3">Download</a></div>
<div><i class="fas fa-paperclip"></i>photo.png
<a class="ml-2 small" href="ticket_attachment.php?attachment_id=4">Download</a></div>''';

class _FakeWeb extends ItflowWebClient {
  _FakeWeb() : super(baseUrl: 'https://itflow.example.com', email: 'a', password: 'b');
  List<PickedFile> sent = const [];
  int refused = 0;
  String? text;

  @override
  Future<int> addTicketReply({
    required int ticketId,
    required int clientId,
    required int statusId,
    required int hours,
    required int minutes,
    required int seconds,
    required String replyText,
    required int replyType,
    List<PickedFile> attachments = const [],
  }) async {
    sent = attachments;
    text = replyText;
    return refused;
  }
}

class _Repo extends TicketRepository {
  _Repo(super.ref);
  @override
  Future<Ticket?> get(int id) async => _ticket;
}

final _ticket = Ticket.fromRow({
  'ticket_id': 5,
  'ticket_client_id': 2,
  'ticket_status': 2,
  'ticket_subject': 'Printer',
});

const _photo = PickedFile(name: 'rack.jpg', path: '/tmp/rack.jpg', size: 2048);
const _exe = PickedFile(name: 'setup.exe', path: '/tmp/setup.exe', size: 10);

Future<void> _pump(WidgetTester tester, Widget child,
    {ItflowWebClient? web,
    List<PickedFile> picks = const [],
    List<TicketAttachment> files = const []}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      itflowWebClientProvider.overrideWithValue(web),
      ticketRepositoryProvider.overrideWith(_Repo.new),
      ticketReplyStatusesProvider.overrideWith((ref, id) async => const []),
      ticketAttachmentsProvider.overrideWith((ref, id) async => files),
      ticketPictureProvider.overrideWith((ref, key) async => _png),
      pickFilesProvider.overrideWithValue((_) async => picks),
    ],
    child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('reads attachments off the current ticket page', () {
    final list = parseTicketAttachments(_newPage);
    expect(list.map((a) => (a.id, a.name, a.isImage)), [
      (7, 'rack & stack.JPG', true),
      (8, 'quote.pdf', false),
    ]);
  });

  test('reads attachments off an older ticket page', () {
    final list = parseTicketAttachments(_oldPage);
    expect(list.map((a) => (a.id, a.name)),
        [(3, 'old report.pdf'), (4, 'photo.png')]);
  });

  test('finds the attachment behind a picture in the text', () {
    expect(ticketPictureId('/agent/ticket_attachment.php?attachment_id=9&action=view'), 9);
    expect(ticketPictureId('https://x.test/agent/ticket_attachment.php?action=view&attachment_id=12'), 12);
    expect(ticketPictureId('https://x.test/logo.png'), isNull);
    expect(ticketPictureId(null), isNull);
  });

  test('a file name cannot leave its folder', () {
    expect(safeFileName('../../etc/pass:wd'), '.._.._etc_pass_wd');
    expect(safeFileName('  '), 'file');
    expect(safeFileName('..'), 'file');
  });

  testWidgets('pictures in ticket text load through the session', (tester) async {
    await _pump(tester,
        Html(data: '<p>See <img src="/agent/ticket_attachment.php?attachment_id=9&amp;action=view"></p>',
            extensions: [ticketPictures()]),
        web: _FakeWeb());
    expect(find.byType(TicketPicture), findsOneWidget);
    expect(tester.widget<TicketPicture>(find.byType(TicketPicture)).id, 9);
  });

  testWidgets('a reply sends the files picked for it', (tester) async {
    final web = _FakeWeb();
    await _pump(tester,
        const LogReplySheet(ticketId: 5, duration: Duration.zero, replyOnly: true),
        web: web, picks: const [_photo, _exe]);
    await tester.tap(find.text('Attach'));
    await tester.pumpAndSettle();
    expect(find.textContaining('rack.jpg'), findsOneWidget);
    // ITFlow drops types it doesn't take without saying so.
    expect(find.textContaining("ITFlow doesn't take setup.exe"), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Fixed');
    await tester.ensureVisible(find.text('Post reply'));
    await tester.tap(find.text('Post reply'));
    await tester.pump(const Duration(seconds: 1));
    expect(web.sent.map((f) => f.name), ['rack.jpg']);
    expect(web.text, 'Fixed');
  });

  testWidgets('no attaching to a reply without the agent login', (tester) async {
    await _pump(tester,
        const LogReplySheet(ticketId: 5, duration: Duration.zero, replyOnly: true));
    expect(find.text('Attach'), findsNothing);
  });

  testWidgets('files with a timer entry are not dropped by Save Locally', (tester) async {
    await _pump(tester,
        const LogReplySheet(ticketId: 5, duration: Duration(minutes: 5)),
        web: _FakeWeb(), picks: const [_photo]);
    await tester.tap(find.text('Attach'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save Locally'));
    await tester.tap(find.text('Save Locally'));
    await tester.pumpAndSettle();
    expect(find.textContaining("Files can't be saved locally"), findsOneWidget);
  });

  testWidgets('the ticket lists its files and takes new ones', (tester) async {
    final web = _FakeWeb()..refused = 1;
    await _pump(tester, TicketFilesCard(ticket: _ticket), web: web, picks: const [_photo], files: const [
      TicketAttachment(id: 7, name: 'rack.jpg'),
      TicketAttachment(id: 8, name: 'quote.pdf'),
    ]);
    expect(find.text('quote.pdf'), findsOneWidget);
    expect(find.byType(TicketPicture), findsOneWidget);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(web.sent.single.name, 'rack.jpg');
    expect(web.text, '');
    expect(find.textContaining('refused 1'), findsOneWidget);
  });

  testWidgets('without the agent login the ticket says what files need', (tester) async {
    await _pump(tester, TicketFilesCard(ticket: _ticket));
    expect(find.text('Add'), findsNothing);
    expect(find.textContaining('agent email + password'), findsOneWidget);
  });

  test('sizes read in KB and MB', () {
    expect(fileSize(900), '900 B');
    expect(fileSize(2048), '2 KB');
    expect(fileSize(5 * 1024 * 1024 + 300000), '5.3 MB');
    expect(Uint8List.fromList(_png), isNotEmpty);
  });
}
