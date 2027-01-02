// ITFlow's AI tools against a fake ITFlow: what's sent, what's offered, and
// what the screens do with the answers.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:ferrule/core/api/api_response.dart';
import 'package:ferrule/core/api/itflow_web_client.dart';
import 'package:ferrule/core/api/providers.dart';
import 'package:ferrule/core/auth/mfa_bridge.dart';
import 'package:ferrule/core/widgets/markdown_editor.dart';
import 'package:ferrule/features/ai/ai_repository.dart';
import 'package:ferrule/features/ai/ai_sheets.dart';
import 'package:ferrule/features/ai/html_text.dart';
import 'package:ferrule/features/ai/ticket_ai.dart';
import 'package:ferrule/features/tickets/ticket_repository.dart';
import 'package:ferrule/features/timer/log_reply_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeItflow implements HttpClientAdapter {
  final answers = <String, Object>{};
  final asked = <(Uri, String)>[];
  final posts = <String>[];
  String page = '<input type="hidden" name="csrf_token" value="c">';
  bool expired = false;
  int status = 200;

  ResponseBody _send(String b, String type, [int code = 200]) =>
      ResponseBody.fromString(b, code, headers: {
        Headers.contentTypeHeader: [type],
      });

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s,
      Future<void>? cancel) async {
    final body =
        s == null ? '' : utf8.decode(await s.expand((b) => b).toList());
    ResponseBody to(String l) =>
        ResponseBody.fromString('', 302, headers: {'location': [l]});
    switch (o.uri.path) {
      case '/login.php':
        expired = false;
        return to('agent/dashboard.php');
      case '/agent/ajax.php':
        if (expired) return to('/login.php');
        asked.add((o.uri, body));
        final a = answers[o.uri.queryParameters.keys.first] ?? {'ok': true};
        return a is String
            ? _send(a, 'text/html', status)
            : _send(jsonEncode(a), 'application/json', status);
      case '/agent/post.php':
        posts.add(body);
        return to('kb_article.php?kb_article_id=7');
    }
    return _send(page, 'text/html');
  }

  @override
  void close({bool force = false}) {}
}

const ticketPage = '''
<a data-modal-url="modals/ticket/ticket_summary.php?ticket_id=5">Summarize</a>
<a href="post.php?triage_ticket_ai=5&csrf_token=x">Triage</a>
<form data-ai-triage>
 <label data-ai-triage-change="category"><input type="checkbox"> Category
  <strong>Email &amp; Calendar</strong> <span class="small opacity-75">(none now)</span></label>
 <label data-ai-triage-change="priority"><input type="checkbox"> Priority
  <span class="badge">High</span> <span class="small opacity-75">(now Low)</span></label>
 <button name="apply_ticket_ai_triage">Apply</button>
 <div data-ai-triage-summary>Mail is down <span>- whole office</span></div>
</form>''';

void main() {
  late FakeItflow server;
  late ItflowWebClient web;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    MfaBridge.debugUseStorage(const FlutterSecureStorage());
    server = FakeItflow();
    web = ItflowWebClient(
        baseUrl: 'https://itflow.test',
        email: 'a@example.com',
        password: 'pw',
        dio: Dio()..httpClientAdapter = server);
  });

  group('text', () {
    test('typed line breaks survive as HTML', () {
      expect(typedToHtml('Hi\n\n1 < 2 & 3'),
          'Hi<br>\n<br>\n1 &lt; 2 &amp; 3');
      expect(typedToHtml('<p>Hi</p>'), '<p>Hi</p>');
      expect(typedToHtml('<bob@example.com>'), '&lt;bob@example.com&gt;');
    });

    test('what was typed comes back the same', () {
      const typed = 'Hi\n\n- One\n- Two\n\n1 < 2';
      expect(htmlToText(typedToHtml(typed)), typed);
    });

    test('HTML reads as plain text', () {
      expect(
          htmlToText('<p>Hi Sam,</p>\n<p>Done:</p><ul><li><p>One</p></li>'
              '<li>Two<ul><li>Deep</li></ul></li></ul>'
              '<ol><li>First</li><li>Next</li></ol>'
              '<p>See <a href="https://x.test/a">this</a>.<br>Bye</p>'),
          'Hi Sam,\n\nDone:\n\n- One\n- Two\n  - Deep\n\n1. First\n2. Next\n\n'
          'See this (https://x.test/a).\nBye');
    });
  });

  group('what the server offers', () {
    test('the ticket page', () {
      final t = parseTicketAi(ticketPage);
      expect([t.summary, t.triage, t.document, t.kbArticle],
          [true, true, false, false]);
      final [c, p] = t.suggestion!.changes;
      expect([c.field, c.to, c.now], ['category', 'Email & Calendar', null]);
      expect([p.field, p.to, p.now], ['priority', 'High', 'Low']);
      expect(t.suggestion!.why, 'Mail is down - whole office');
      expect(parseTicketAi('<html></html>').any, isFalse);
    });

    test('the editors', () {
      final c = parseAiEditorConfig('<script>window.itflowAi = '
          '{"reword":true,"rewordTicket":false,"draft":true,'
          '"tones":{"shorter":"Make it shorter"},"languages":["Thai"]};</script>');
      expect([c.reword, c.rewordTicket, c.draft], [true, false, true]);
      expect(c.tones, {'shorter': 'Make it shorter'});
      expect(c.languages, ['Thai']);
      expect(
          parseAiEditorConfig('<script>window.itflowAi = false;</script>').reword,
          isFalse);
      // An older server says nothing.
      expect(parseAiEditorConfig('<html></html>').reword, isTrue);
      expect(parseAiEditorConfig('<html></html>').draft, isFalse);
    });
  });

  group('asking', () {
    test('sends the ticket and signs in again when the session ran out',
        () async {
      server.answers['ai_ticket_summary'] = {'html': '<p>Short</p>'};
      await web.login();
      server.expired = true;
      expect(await AiRepository(web).summary(5), '<p>Short</p>');
      expect(server.asked.single.$2, 'ticket_id=5');
    });

    test("passes on the server's words", () async {
      server.status = 403;
      server.answers['ai_ticket_summary'] = {
        'ok': false,
        'error': 'Your role can\'t use AI.'
      };
      await expectLater(
          AiRepository(web).summary(5),
          throwsA(isA<ApiException>().having(
              (e) => e.message, 'message', "Your role can't use AI.")));
    });

    test('reads an older server\'s summary, and says when there is none',
        () async {
      server.answers['ai_ticket_summary'] = '<p>Old</p>';
      expect(await AiRepository(web).summary(5), '<p>Old</p>');
      server.answers['ai_client_briefing'] = '<html>Home</html>';
      await expectLater(AiRepository(web).briefing(1, 90),
          throwsA(isA<ApiException>()));
    });

    test('a tone goes to the ticket model when asked', () async {
      server.answers['ai_reword'] = {'rewordedText': 'x'};
      await web.rewordText('hi', tone: 'shorter', ticket: true);
      final (uri, body) = server.asked.single;
      expect(uri.queryParameters['use_case'], 'Tickets');
      expect(jsonDecode(body),
          {'text': 'hi', 'tone': 'shorter', 'language': ''});
    });

    test('applies only what was ticked', () async {
      await AiRepository(web).applyTriage(5, ['priority']);
      expect(server.posts.single, contains('name="apply[]"\r\n\r\npriority'));
      expect(server.posts.single, isNot(contains('category')));
    });
  });

  group('the formatting bar', () {
    TextEditingValue at(String t, int a, int b) => TextEditingValue(
        text: t, selection: TextSelection(baseOffset: a, extentOffset: b));
    test('bold goes on and comes off', () {
      final on = wrapPicked(at('a word', 2, 6), '**');
      expect(on.text, 'a **word**');
      expect(wrapPicked(on, '**').text, 'a word');
    });
    test('lists cover every picked line', () {
      final on = prefixLines(at('a\nb\nc', 0, 3), '1. ', numbered: true);
      expect(on.text, '1. a\n2. b\nc');
      expect(prefixLines(at(on.text, 0, 8), '1. ', numbered: true).text,
          'a\nb\nc');
      expect(prefixLines(at('a\nb', 2, 2), '## ').text, 'a\n## b');
    });
    test('a link leaves the cursor in its address', () {
      final v = insertLink(at('see here', 4, 8));
      expect(v.text, 'see [here](https://)');
      expect(v.selection.baseOffset, v.text.length - 1);
    });
  });

  group('screens', () {
    Widget app(Widget child) => ProviderScope(
          retry: (_, _) => null,
          overrides: [
            itflowWebClientProvider.overrideWithValue(web),
            ticketReplyStatusesProvider.overrideWith(
                (ref, id) async => [(id: 2, name: 'Open', selected: true)]),
          ],
          child: MaterialApp(home: Scaffold(body: child)),
        );

    testWidgets('a summary shows, and a failure can be asked again',
        (t) async {
      var fail = true;
      var kept = '';
      await t.pumpWidget(app(AiAnswerSheet(
        title: 'Summary',
        waiting: 'Reading…',
        ask: (_) async =>
            fail ? throw ApiException('No model') : '<p>All good</p>',
        save: (h, _) async => kept = h,
        saveLabel: 'Save as note',
        saved: 'Saved',
      )));
      await t.pumpAndSettle();
      expect(find.text('No model'), findsOneWidget);
      fail = false;
      await t.tap(find.text('Again'));
      await t.pumpAndSettle();
      expect(find.textContaining('All good', findRichText: true),
          findsWidgets);
      await t.tap(find.text('Save as note'));
      await t.pump();
      expect(kept, '<p>All good</p>');
    });

    testWidgets('a suggestion can be applied in part', (t) async {
      server.page =
          '$ticketPage<input type="hidden" name="csrf_token" value="c">';
      await t.pumpWidget(app(const TriageCard(ticketId: 5)));
      await t.pumpAndSettle();
      await t.tap(find.text('Category: Email & Calendar'));
      await t.pump();
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(server.posts.single, contains('priority'));
      expect(server.posts.single, isNot(contains('category')));
    });

    testWidgets('a draft can be undone, and warns when it turns public',
        (t) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      server.page = '<input type="hidden" name="csrf_token" value="c">'
          '<script>window.itflowAi = {"rewordTicket":true,"draft":true,'
          '"tones":{},"languages":[]};</script>';
      server.answers['ai_ticket_draft'] = {
        'html': '<p>Hi Sam,</p><p>Fixed.</p>'
      };
      await t.pumpWidget(app(const LogReplySheet(
          ticketId: 5, duration: Duration.zero, replyOnly: true)));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'fixed it');
      await t.tap(find.text('AI draft'));
      await t.pumpAndSettle();
      expect(jsonDecode(server.asked.single.$2),
          {'ticket_id': 5, 'notes': 'fixed it', 'type': 'internal'});
      expect(find.text('Hi Sam,\n\nFixed.'), findsOneWidget);
      expect(server.posts, isEmpty);

      await t.tap(find.text('Internal note'));
      await t.pumpAndSettle();
      await t.tap(find.text('Public reply + email').last);
      await t.pumpAndSettle();
      expect(find.textContaining('drafted as an internal note'),
          findsOneWidget);

      await t.tap(find.text('Undo draft'));
      await t.pumpAndSettle();
      expect(find.text('fixed it'), findsOneWidget);
      expect(find.textContaining('Drafted'), findsNothing);
    });
  });
}
