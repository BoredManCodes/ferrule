// The Knowledge Base screens against a fake ITFlow.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:ferrule/core/api/itflow_client.dart';
import 'package:ferrule/core/api/providers.dart';
import 'package:ferrule/core/storage/secure_store.dart';
import 'package:ferrule/features/kb/kb_form_screen.dart';
import 'package:ferrule/features/kb/kb_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Map<String, dynamic> article(int id, String title,
        {String? markdown, String html = '<p>Words</p>', Object? published}) =>
    {
      'kb_article_id': id,
      'kb_article_title': title,
      'kb_article_summary': null,
      'kb_article_content': html,
      'kb_article_markdown': markdown,
      'kb_article_category_id': 3,
      'kb_article_category_name': 'Email',
      'kb_article_published_at': published,
      'kb_article_visibility': 'agents',
      'kb_article_all_clients': false,
      'kb_article_client_tag_ids': [],
      'kb_article_client_ids': [],
      'kb_article_review_months': 12,
      'kb_article_review_due': false,
      'kb_article_created_at': '2026-12-01 10:00:00',
      'tags': [
        {'tag_id': 4, 'tag_name': 'Phones'}
      ],
    };

class _Api implements HttpClientAdapter {
  List<Map<String, dynamic>> articles = [];
  bool missing = false;
  final saved = <(String, Map<String, dynamic>)>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s,
      Future<void>? cancel) async {
    ResponseBody send(Object b, [int code = 200]) =>
        ResponseBody.fromString(jsonEncode(b), code, headers: {
          Headers.contentTypeHeader: ['application/json'],
        });
    if (missing) return send({}, 404);
    final path = o.uri.path;
    if (o.method == 'POST') {
      final body = utf8.decode(await s!.expand((b) => b).toList());
      saved.add((path.split('/').last, jsonDecode(body)));
      return send({
        'success': 'True',
        'data': [
          {'insert_id': 9}
        ]
      });
    }
    final id = int.tryParse(o.uri.queryParameters['kb_article_id'] ?? '');
    final rows = switch (path) {
      '/api/v1/kb_articles/read.php' => [
          for (final a in articles)
            if (id == null || a['kb_article_id'] == id) a
        ],
      '/api/v1/categories/read.php' => [
          {'category_id': 3, 'category_name': 'Email'}
        ],
      _ => [
          {'tag_id': 4, 'tag_name': 'Phones'}
        ],
    };
    return send({'success': 'True', 'data': rows});
  }

  @override
  void close({bool force = false}) {}
}

class _Creds extends CredentialsController {
  @override
  Future<Credentials?> build() async =>
      Credentials(instanceUrl: 'https://itflow.test', apiKey: 'k');
}

void main() {
  late _Api api;
  setUp(() => api = _Api());

  Future<GoRouter> open(WidgetTester t, String at) async {
    t.view.physicalSize = const Size(1080, 6000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final router = GoRouter(initialLocation: '/kb', routes: [
      GoRoute(path: '/kb', builder: (_, _) => const KbScreen(), routes: [
        GoRoute(path: 'new', builder: (_, _) => const KbFormScreen()),
        GoRoute(
            path: ':id',
            builder: (_, s) =>
                KbArticleScreen(id: int.parse(s.pathParameters['id']!))),
        GoRoute(
            path: ':id/edit',
            builder: (_, s) =>
                KbFormScreen(id: int.parse(s.pathParameters['id']!))),
      ]),
    ]);
    await t.pumpWidget(ProviderScope(
      retry: (_, _) => null,
      overrides: [
        credentialsProvider.overrideWith(_Creds.new),
        itflowClientProvider.overrideWithValue(ItflowClient(
            baseUrl: 'https://itflow.test',
            apiKey: 'k',
            dio: Dio()..httpClientAdapter = api)),
        itflowWebClientProvider.overrideWithValue(null),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await t.pumpAndSettle();
    if (at != '/kb') {
      router.push(at);
      await t.pumpAndSettle();
    }
    return router;
  }

  testWidgets('the list finds words inside an article', (t) async {
    api.articles = [
      article(1, 'Set up email', html: '<p>Open Outlook</p>'),
      article(2, 'Reset a router', published: '2026-12-02 10:00:00'),
    ];
    await open(t, '/kb');
    expect(find.text('Set up email'), findsOneWidget);
    expect(find.textContaining('Draft · Email · Agents only'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'OUTLOOK');
    await t.pumpAndSettle();
    expect(find.text('Set up email'), findsOneWidget);
    expect(find.text('Reset a router'), findsNothing);
  });

  testWidgets('a server without it says so', (t) async {
    api.missing = true;
    await open(t, '/kb');
    expect(find.textContaining("doesn't have this yet"), findsOneWidget);
    expect(find.text('New Article'), findsNothing);
  });

  testWidgets('a new article is sent in Markdown', (t) async {
    await open(t, '/kb/new');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('Required'), findsOneWidget);
    expect(api.saved, isEmpty);
    api.articles = [article(9, 'New one', markdown: '# Hi')];
    await t.enterText(find.widgetWithText(TextFormField, 'Title'), 'New one');
    await t.enterText(
        find.widgetWithText(TextField, 'Content, in Markdown'), '# Hi');
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    final (what, body) = api.saved.single;
    expect(what, 'create.php');
    expect(body['kb_article_markdown'], '# Hi');
    expect(body['kb_article_visibility'], 'agents');
    expect(body['kb_article_published'], 1);
    expect(find.byType(KbArticleScreen), findsOneWidget);
  });

  testWidgets('sharing with clients needs to say which', (t) async {
    await open(t, '/kb/new');
    await t.enterText(find.widgetWithText(TextFormField, 'Title'), 'X');
    await t.tap(find.text('Agents only'));
    await t.pumpAndSettle();
    await t.tap(find.text('Clients').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('Pick which clients can read it.'), findsOneWidget);
    expect(api.saved, isEmpty);
  });

  testWidgets('leaving with changes asks first', (t) async {
    api.articles = [article(1, 'One', markdown: 'old')];
    await open(t, '/kb/1/edit');
    await t.enterText(find.widgetWithText(TextFormField, 'Title'), 'Two');
    await t.pump();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await t.tap(find.text('Leave'));
    await t.pumpAndSettle();
    expect(find.byType(KbFormScreen), findsNothing);
    expect(api.saved, isEmpty);
  });

  testWidgets('a rich text article keeps its words without the web login',
      (t) async {
    api.articles = [article(1, 'One')];
    await open(t, '/kb/1/edit');
    expect(find.textContaining('written in rich text'), findsOneWidget);
    expect(find.text('Content, in Markdown'), findsNothing);
    await t.enterText(find.widgetWithText(TextFormField, 'Title'), 'Two');
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    final (what, body) = api.saved.single;
    expect(what, 'update.php');
    expect(body['kb_article_title'], 'Two');
    expect(body.containsKey('kb_article_markdown'), isFalse);
    expect(body.containsKey('kb_article_content'), isFalse);
    expect(body['tags'], [4]);
  });

  test('pictures on the server get its address', () {
    expect(
        withServerAddresses(
            '<img src="/uploads/kb/1/a.png"><a href="//x.test">x</a>',
            'https://itflow.test/'),
        '<img src="https://itflow.test/uploads/kb/1/a.png"><a href="//x.test">x</a>');
  });
}
