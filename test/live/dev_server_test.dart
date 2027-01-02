// Pre-deploy checks against a live ITFlow server (by default the public
// develop instance, which tracks upstream's develop branch and resets
// itself). Every run starts from nothing: it signs in, has the app create
// its own API key the way first-run setup does, seeds the records it needs,
// then drives every feature through the app's real repositories and web
// client.
//
// Skipped unless FERRULE_LIVE=1, so plain `flutter test` stays offline:
//   FERRULE_LIVE=1 flutter test test/live
// Point it elsewhere with FERRULE_LIVE_URL / _EMAIL / _PASSWORD (the account
// must be an admin, and needs no 2FA: the suite has no one to type a code).
@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:ferrule/core/api/api_response.dart';
import 'package:ferrule/core/api/itflow_client.dart';
import 'package:ferrule/core/api/itflow_web_client.dart';
import 'package:ferrule/core/api/providers.dart';
import 'package:ferrule/core/auth/api_key_provisioning.dart';
import 'package:ferrule/core/storage/secure_store.dart';
import 'package:ferrule/features/ai/ai_repository.dart';
import 'package:ferrule/features/ai/html_text.dart';
import 'package:ferrule/features/assets/asset_repository.dart';
import 'package:ferrule/features/banners/agent_banners.dart';
import 'package:ferrule/features/clients/client_repository.dart';
import 'package:ferrule/features/credentials/credential_repository.dart';
import 'package:ferrule/features/dashboard/itflow_dashboard.dart';
import 'package:ferrule/features/files/file_actions.dart';
import 'package:ferrule/features/files/files_repository.dart';
import 'package:ferrule/features/invoices/quick_pay.dart';
import 'package:ferrule/features/kb/kb_repository.dart';
import 'package:ferrule/features/notifications/notice.dart';
import 'package:ferrule/features/tickets/reply_model.dart';
import 'package:ferrule/features/tickets/ticket_history.dart';
import 'package:ferrule/features/tickets/ticket_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _env = Platform.environment;
final _live = _env['FERRULE_LIVE'] == '1';
final _url = _env['FERRULE_LIVE_URL'] ?? 'https://develop.dev.itflow.org';
// The develop instance prints its own login on the sign-in page.
final _email = _env['FERRULE_LIVE_EMAIL'] ?? 'dev@itflow.org';
final _password = _env['FERRULE_LIVE_PASSWORD'] ?? 'dev@itflow.org';

/// Credentials kept in memory instead of the OS keystore.
class _MemoryStore extends SecureStore {
  Credentials? c;
  @override
  Future<Credentials?> read() async => c;
  @override
  Future<void> save(Credentials creds) async => c = creds;
  @override
  Future<void> clear() async => c = null;
}

void main() {
  late Credentials creds;
  late ProviderContainer container;
  late ItflowClient api;
  late ItflowWebClient web;
  final stamp = DateTime.now().millisecondsSinceEpoch;

  // Records the suite seeds and later tests use.
  late int clientId;
  late int ticketId;
  late int invoiceId;
  late int quoteId;

  Future<int> create(String module, Map<String, dynamic> body,
      {bool decrypt = false}) async {
    final r = await api.post(module, 'create', body: body, includeDecrypt: decrypt);
    expect(r.success, isTrue, reason: '$module create: ${r.message}');
    return r.insertId!;
  }

  setUpAll(() async {
    if (!_live) return;
    creds = await provisionCredentials(
        instanceUrl: _url, email: _email, password: _password);
    final store = _MemoryStore()..c = creds;
    container = ProviderContainer(
        overrides: [secureStoreProvider.overrideWithValue(store)]);
    await container.read(credentialsProvider.future);
    api = container.read(itflowClientProvider)!;
    web = container.read(itflowWebClientProvider)!;

    // Seed. The develop server comes back empty after a reset.
    clientId = await create('clients', {
      'client_name': 'Ferrule Predeploy $stamp',
      'client_type': 'Test',
    });
    await create('contacts', {
      'client_id': clientId,
      'contact_name': 'Pat Predeploy',
      'contact_email': 'pat$stamp@example.com',
      'contact_primary': 1,
    });
    await create('vendors', {'client_id': 0, 'vendor_name': 'Predeploy Vendor $stamp'});
    await create('vendors', {'client_id': clientId, 'vendor_name': 'Client Vendor $stamp'});
    await create('locations', {
      'client_id': clientId,
      'location_name': 'Head Office',
      'location_address': '1 Main St',
      'location_primary': 1,
    });
    await create('domains', {
      'client_id': clientId,
      'domain_name': 'predeploy$stamp.test',
      'domain_expire': '2030-01-01',
    });
    await create('networks', {
      'client_id': clientId,
      'network_name': 'LAN',
      'network': '10.9.0.0/24',
      'network_gateway': '10.9.0.1',
    });
    await create('documents', {
      'client_id': clientId,
      'document_name': 'Runbook',
      'document_content': '<p>Steps</p>',
    });
    await create('products', {'product_name': 'Labour $stamp', 'product_price': 120});
    await create('certificates', {
      'client_id': clientId,
      'certificate_name': 'Web',
      'certificate_domain': 'predeploy$stamp.test',
      'certificate_expire': '2030-01-01',
    });
    await create('software', {
      'client_id': clientId,
      'software_name': 'Office',
      'software_type': 'SaaS',
    });
    await create('credentials', {
      'client_id': clientId,
      'credential_name': 'Router',
      'credential_username': 'admin',
      'credential_password': 'Pw-$stamp',
    }, decrypt: true);
    invoiceId = await create('invoices', {
      'client_id': clientId,
      'scope': 'Support',
      'items': [
        {'name': 'Labour', 'qty': 2, 'price': 120}
      ],
    });
    quoteId = await create('quotes', {
      'client_id': clientId,
      'scope': 'Laptop',
      'items': [
        {'name': 'Laptop', 'qty': 1, 'price': 1500}
      ],
    });
    // Only a sent invoice takes payments.
    await web.postAgentForm({
      'mark_invoice_sent': '1',
      'invoice_id': invoiceId,
      'sent_method': 'Other',
    }, referer: '$_url/agent/invoice.php?invoice_id=$invoiceId');

    final t = await container.read(ticketRepositoryProvider).create(
          subject: 'Predeploy ticket $stamp',
          details: 'Created by the pre-deploy suite',
          priority: 'Low',
          clientId: clientId,
        );
    expect(t.error, isNull);
    ticketId = t.id!;
  });

  tearDownAll(() {
    if (_live) container.dispose();
  });

  group('setup', skip: !_live, () {
    test('provisioned key is managed and works', () async {
      expect(creds.apiKeyManaged, isTrue);
      expect(creds.apiKeyId, isNotNull);
      final r = await api.get('clients', 'read', query: {'limit': 1});
      expect(r.success, isTrue);
    });

    test('branding: name and accent', () async {
      final b = await web.fetchInstanceBranding();
      expect(b.name, isNotNull);
      expect(b.accent, isNotNull);
    });

    test('rejected login is reported', () async {
      final bad = ItflowWebClient(baseUrl: _url, email: _email, password: 'wrong-$stamp');
      await expectLater(bad.login(), throwsA(isA<ApiException>()));
    });
  });

  group('API reads', skip: !_live, () {
    for (final m in [
      'clients', 'contacts', 'assets', 'tickets', 'invoices', 'quotes',
      'expenses', 'products', 'vendors', 'locations', 'networks',
      'certificates', 'software', 'documents', 'domains', 'payments',
    ]) {
      test(m, () async {
        final r = await api.get(m, 'read', query: {'limit': 5});
        expect(r.success || (r.message ?? '').contains('No resource'), isTrue,
            reason: r.message);
      });
    }

    test('line items', () async {
      final i = await api.get('invoice_items', 'read', query: {'invoice_id': invoiceId});
      expect(i.rows, isNotEmpty);
      final q = await api.get('quote_items', 'read', query: {'quote_id': quoteId});
      expect(q.rows, isNotEmpty);
    });

    test('vault decrypts with the provisioned password', () async {
      final repo = container.read(credentialRepositoryProvider);
      final page = await repo.fetchPage(offset: 0, pageSize: 500);
      final ours = page.where((c) => c.name == 'Router' && c.clientId == clientId);
      expect(ours, isNotEmpty);
      expect(ours.first.password, 'Pw-$stamp');
    });
  });

  group('vault + assets writes', skip: !_live, () {
    test('credential create and update', () async {
      final repo = container.read(credentialRepositoryProvider);
      final c = await repo.create({
        'name': 'Switch $stamp',
        'username': 'root',
        'password': 'first',
        'client_id': clientId,
      });
      expect(c.error, isNull);
      final u = await repo.update(c.id!, {
        'name': 'Switch $stamp',
        'username': 'root',
        'password': 'second',
        'client_id': clientId,
      });
      expect(u.ok, isTrue, reason: u.error);
      expect((await repo.get(c.id!))?.password, 'second');
    });

    test('asset create, update, delete', () async {
      final repo = container.read(assetRepositoryProvider);
      final a = await repo.create({
        'name': 'PC-$stamp',
        'type': 'Desktop',
        'client_id': clientId,
      });
      expect(a.error, isNull);
      final u = await repo.update(a.id!, {
        'name': 'PC-$stamp-renamed',
        'type': 'Desktop',
        'client_id': clientId,
      });
      expect(u.ok, isTrue, reason: u.error);
      expect((await repo.get(a.id!))?.name, 'PC-$stamp-renamed');
      final d = await repo.delete(a.id!);
      expect(d.ok, isTrue, reason: d.error);
    });

    test('client archive and unarchive', () async {
      final repo = container.read(clientRepositoryProvider);
      expect(await repo.archive(clientId), isTrue);
      expect(await repo.unarchive(clientId), isTrue);
    });

    test('client edit keeps the other fields', () async {
      final repo = container.read(clientRepositoryProvider);
      final before = (await repo.get(clientId))!;
      final error = await repo.update(clientId, {
        'client_website': 'example.com',
        'client_is_lead': 1,
        'client_lead': 1,
      });
      expect(error, isNull);
      final after = (await repo.get(clientId))!;
      expect(after.raw['client_website'], 'example.com');
      expect(after.lead, isTrue);
      expect(after.name, before.name);
      expect(after.type, before.type);
      expect(
          await repo.update(
              clientId, {'client_is_lead': 0, 'client_lead': 0}),
          isNull);
      expect((await repo.get(clientId))!.lead, isFalse);
    });

    test('dashboard page, for each period it offers', () async {
      final d = ItflowDashboard.parse(
          await web.fetchAgentHtml('agent/dashboard.php'));
      // Older ITFlow has a different dashboard, and Home stays as it was.
      if (d == null) return;
      expect(d.greeting, isNotEmpty);
      expect(d.periods, isNotEmpty);
      expect(d.tickets, isNotNull);
      expect(d.money, isNotEmpty);
      expect(d.cashFlow?.labels, isNotEmpty);
      for (final p in d.periods) {
        final other = ItflowDashboard.parse(await web.fetchAgentHtml(
            'agent/dashboard.php',
            query: {'period': p.key}));
        expect(other?.periods.singleWhere((x) => x.selected).key, p.key);
      }
    });
  });

  group('tickets', skip: !_live, () {
    test('created under the picked client', () async {
      final t = await container.read(ticketRepositoryProvider).get(ticketId);
      expect(t?.clientId, clientId);
    });

    test('edit over the API keeps other fields', () async {
      final repo = container.read(ticketRepositoryProvider);
      final r = await repo.edit(
          ticketId: ticketId, priority: 'High', details: 'Edited $stamp');
      expect(r.ok, isTrue, reason: r.error);
      final t = await repo.get(ticketId);
      expect(t?.priority, 'High');
      expect(t?.details, contains('Edited $stamp'));
      expect(t?.clientId, clientId);
    });

    test('reply statuses come from the server', () async {
      final list = await web.fetchReplyStatuses(ticketId);
      expect(list.map((s) => s.name), containsAll(['Open', 'Resolved']));
      // A New ticket has none picked: New isn't a status a reply may set.
      expect(list.where((s) => s.selected).length, lessThanOrEqualTo(1));
      expect(list.map((s) => s.id), isNot(contains(1)));
    });

    test('internal note over the web stays internal', () async {
      await web.addTicketReply(
        ticketId: ticketId,
        clientId: clientId,
        statusId: 2,
        hours: 0,
        minutes: 2,
        seconds: 0,
        replyText: 'web internal $stamp',
        replyType: 0,
      );
      final rows = (await api.get('ticket_replies', 'read', query: {'ticket_id': ticketId})).rows;
      final mine = rows.firstWhere((r) => '${r['ticket_reply']}'.contains('web internal $stamp'));
      expect(mine['ticket_reply_type'], 'Internal');
      expect(mine['ticket_reply_time_worked'], '00:02:00');
    });

    test('legacy internal code 3 never sends a text', () async {
      await web.addTicketReply(
        ticketId: ticketId,
        clientId: clientId,
        statusId: 2,
        hours: 0,
        minutes: 0,
        seconds: 0,
        replyText: 'legacy three $stamp',
        replyType: 3,
      );
      final rows = (await api.get('ticket_replies', 'read', query: {'ticket_id': ticketId})).rows;
      final mine = rows.firstWhere((r) => '${r['ticket_reply']}'.contains('legacy three $stamp'));
      expect(mine['ticket_reply_type'], 'Internal');
    });

    test('public note over the web', () async {
      await web.addTicketReply(
        ticketId: ticketId,
        clientId: clientId,
        statusId: 2,
        hours: 0,
        minutes: 0,
        seconds: 0,
        replyText: 'web public $stamp',
        replyType: 1,
      );
      final rows = (await api.get('ticket_replies', 'read', query: {'ticket_id': ticketId})).rows;
      final mine = rows.firstWhere((r) => '${r['ticket_reply']}'.contains('web public $stamp'));
      expect(mine['ticket_reply_type'], 'Public');
    });

    test('internal note over the API with time and status', () async {
      final r = await container.read(ticketRepositoryProvider).addReply(
            ticketId: ticketId,
            clientId: clientId,
            body: 'api internal $stamp',
            replyType: 0,
            status: 3,
            timeWorked: const Duration(minutes: 7),
          );
      expect(r.ok, isTrue, reason: r.error);
      final rows = (await api.get('ticket_replies', 'read', query: {'ticket_id': ticketId})).rows;
      final mine = rows.firstWhere((r) => '${r['ticket_reply']}'.contains('api internal $stamp'));
      expect(mine['ticket_reply_type'], 'Internal');
      expect(mine['ticket_reply_time_worked'], '00:07:00');
      final t = await container.read(ticketRepositoryProvider).get(ticketId);
      expect(t?.statusId, 3);
    });

    test('public note without email needs the web form', () async {
      final r = await container.read(ticketRepositoryProvider).addReply(
            ticketId: ticketId, body: 'x', replyType: 1);
      expect(r.ok, isFalse);
    });

    test('conversation: API and scraped page agree', () async {
      final fromApi = await container.read(ticketRepliesProvider(ticketId).future);
      final scraped = await web.fetchTicketReplies(ticketId);
      expect(fromApi, isNotEmpty);
      expect(scraped.length, fromApi.length);
      expect(scraped.first.id, fromApi.first.id);
      expect(scraped.first.type, fromApi.first.type);
      final internal = scraped.firstWhere((r) => r.bodyHtml.contains('web internal $stamp'));
      expect(internal.type, ReplyType.internal);
      expect(internal.authorName, isNotEmpty);
      expect(internal.timeWorked, isNotNull);
    });

    test('resolve with an all-clients key', () async {
      final r = await container
          .read(ticketRepositoryProvider)
          .resolve(ticketId, clientId: clientId);
      expect(r.ok, isTrue, reason: r.error);
      final t = await container.read(ticketRepositoryProvider).get(ticketId);
      expect(t?.isResolved, isTrue);
    });
  });

  group('files', skip: !_live, () {
    late Directory dir;
    final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
    setUpAll(() => dir = Directory.systemTemp.createTempSync('ferrule_live'));
    tearDownAll(() => dir.deleteSync(recursive: true));

    PickedFile make(String name, List<int> bytes) {
      final f = File('${dir.path}/$name')..writeAsBytesSync(bytes);
      return PickedFile(name: name, path: f.path, size: bytes.length);
    }

    Future<int> send(String text, List<PickedFile> files) => web.addTicketReply(
          ticketId: ticketId,
          clientId: clientId,
          statusId: 2,
          hours: 0,
          minutes: 0,
          seconds: 0,
          replyText: text,
          replyType: 0,
          attachments: files,
        );

    test('photo and text file on a reply come back the same', () async {
      final text = utf8.encode('notes $stamp');
      final refused = await send('with files $stamp',
          [make('photo $stamp.png', png), make('notes $stamp.txt', text)]);
      expect(refused, 0);
      final list = await web.fetchTicketAttachments(ticketId);
      final photo = list.firstWhere((a) => a.name == 'photo $stamp.png');
      final notes = list.firstWhere((a) => a.name == 'notes $stamp.txt');
      expect(await web.downloadTicketAttachment(photo.id), png);
      expect(await web.downloadTicketAttachment(notes.id), text);
      expect(await web.downloadTicketAttachment(photo.id, thumb: true), isNotEmpty);
      final rows = (await api.get('ticket_replies', 'read', query: {'ticket_id': ticketId})).rows;
      expect(rows.where((r) => '${r['ticket_reply']}'.contains('with files $stamp')), hasLength(1));
    });

    test('files alone go on the ticket without a reply', () async {
      Future<int> replies() async =>
          (await api.get('ticket_replies', 'read', query: {'ticket_id': ticketId, 'limit': 500})).rows.length;
      final before = await replies();
      expect(await send('', [make('alone $stamp.txt', [65])]), 0);
      expect(await replies(), before);
      expect((await web.fetchTicketAttachments(ticketId)).map((a) => a.name),
          contains('alone $stamp.txt'));
    });

    test('a type ITFlow skips is counted as refused', () async {
      expect(await send('refused $stamp', [make('bad $stamp.exe', [1])]), 1);
    });

    test('an upload over the server limit says so', () async {
      await expectLater(
          send('too big $stamp', [make('big $stamp.txt', List.filled(9 * 1024 * 1024, 65))]),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('size limit'))));
    });

    test('a missing attachment is an error, not a file', () async {
      await expectLater(web.downloadTicketAttachment(99999999), throwsA(isA<ApiException>()));
    });

    test('client file: upload, list, download', () async {
      final repo = container.read(filesRepositoryProvider);
      final id = await repo.upload(clientId, make('client $stamp.png', png));
      final rows = await repo.list(clientId: clientId);
      expect(rows.firstWhere((f) => f.id == id).name, 'client $stamp.png');
      expect(await repo.download(id), png);
      await expectLater(repo.download(99999999), throwsA(isA<ApiException>()));
    });
  });

  group('web forms', skip: !_live, () {
    test('trip: form, add, list', () async {
      final f = await web.fetchTripAddForm();
      expect(f.drivers, isNotEmpty);
      expect(f.defaultDriverId, isNotNull);
      await web.addTrip(
        csrfToken: f.csrfToken,
        date: '2026-11-18',
        miles: 12.5,
        source: 'Office',
        destination: 'Site $stamp',
        purpose: 'Predeploy',
        driverId: f.defaultDriverId!,
        clientId: clientId,
        roundtrip: true,
      );
      final list = await web.fetchTripList();
      final mine = list.firstWhere((t) => t.destination == 'Site $stamp');
      expect(mine.source, 'Office');
      expect(mine.purpose, 'Predeploy');
      expect(mine.roundtrip, isTrue);
      expect(mine.driver, isNotEmpty);
      expect(mine.miles, greaterThan(0));
    });

    test('expense with receipt', () async {
      final f = await web.fetchExpenseAddForm();
      expect(f.vendors, isNotEmpty);
      expect(f.categories, isNotEmpty);
      expect(f.accounts, isNotEmpty);
      await web.addExpense(
        csrfToken: f.csrfToken,
        date: '2026-11-18',
        amount: 12.34,
        accountId: f.defaultAccountId ?? f.accounts.first.id,
        vendorId: f.vendors.first.id,
        categoryId: f.categories.first.id,
        clientId: clientId,
        description: 'Predeploy expense $stamp',
        reference: 'R$stamp',
        receiptBytes: const [0x25, 0x50, 0x44, 0x46, 0x2d],
        receiptFileName: 'receipt.pdf',
      );
      final rows = (await api.get('expenses', 'read', query: {'limit': 500})).rows;
      expect(rows.any((e) => e['expense_description'] == 'Predeploy expense $stamp'), isTrue);
    });

    test('expense refusal is surfaced', () async {
      final f = await web.fetchExpenseAddForm();
      await expectLater(
        web.addExpense(
          csrfToken: f.csrfToken,
          date: '2026-11-18',
          amount: 1,
          accountId: f.accounts.first.id,
          vendorId: 0,
          categoryId: f.categories.first.id,
          clientId: 0,
          description: 'no vendor',
          reference: '',
        ),
        throwsA(isA<ApiException>()),
      );
    });

    test('payment on a sent invoice', () async {
      final f = await web.fetchInvoicePaymentForm(invoiceId);
      expect(f.balance, closeTo(240, 0.01));
      expect(f.accounts, isNotEmpty);
      expect(f.paymentMethods, isNotEmpty);
      expect(f.invoiceLabel, isNot(contains('#')));
      await web.addInvoicePayment(
        csrfToken: f.csrfToken,
        invoiceId: invoiceId,
        balance: f.balance,
        currencyCode: f.currencyCode,
        date: '2026-11-18',
        amount: 40,
        accountId: f.defaultAccountId ?? f.accounts.first.id,
        paymentMethod: f.paymentMethods.first,
      );
      final after = await web.fetchInvoicePaymentForm(invoiceId);
      expect(after.balance, closeTo(200, 0.01));
    });

    test('payment form on a draft says why', () async {
      final draft = await create('invoices', {
        'client_id': clientId,
        'scope': 'Draft',
        'items': [
          {'name': 'x', 'qty': 1, 'price': 1}
        ],
      });
      await expectLater(web.fetchInvoicePaymentForm(draft),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('draft'))));
    });

    test('invoice and quote PDFs', () async {
      final inv = await web.downloadInvoicePdf(invoiceId);
      expect(String.fromCharCodes(inv.take(5)), '%PDF-');
      final q = await web.downloadQuotePdf(quoteId);
      expect(String.fromCharCodes(q.take(5)), '%PDF-');
    });
  });

  // Needs an AI model on the server. A stand-in one will do: these check what
  // ITFlow does with an answer, not how good the answer is.
  group('AI tools', skip: !_live, () {
    late AiRepository ai;
    late bool ready;
    setUpAll(() async {
      if (!_live) return;
      ai = AiRepository(web);
      ready = parseAiEditorConfig(await web.fetchAgentHtml('index.php')).draft;
    });
    bool skipped() {
      if (!ready) markTestSkipped('No AI model on this server');
      return !ready;
    }

    test('reword: text back, or the server\'s reason', () async {
      try {
        expect(await web.rewordText('this are a test', tone: 'shorter'),
            isNotEmpty);
      } on ApiException catch (e) {
        expect(e.message, contains('AI'));
      }
    });

    test('summary, saved as an internal note', () async {
      if (skipped()) return;
      final html = await ai.summary(ticketId);
      await ai.saveSummaryNote(ticketId, html);
      final replies =
          await container.refresh(ticketRepliesProvider(ticketId).future);
      expect(replies.first.type, ReplyType.internal);
      expect(replies.first.bodyHtml, contains('AI summary'));
    });

    test('draft keeps its paragraphs once posted', () async {
      if (skipped()) return;
      final before =
          (await container.refresh(ticketRepliesProvider(ticketId).future))
              .length;
      final text = htmlToText(
          await ai.draft(ticketId, notes: 'fixed', type: 'internal'));
      expect(text, contains('\n'));
      expect(
          (await container.refresh(ticketRepliesProvider(ticketId).future))
              .length,
          before);
      await web.addTicketReply(
        ticketId: ticketId,
        clientId: clientId,
        statusId: 2,
        hours: 0,
        minutes: 0,
        seconds: 0,
        replyText: typedToHtml(text),
        replyType: 0,
      );
      final after =
          await container.refresh(ticketRepliesProvider(ticketId).future);
      expect(htmlToText(after.first.bodyHtml), text);
    });

    test('triage suggests, applies and dismisses', () async {
      if (skipped()) return;
      final t = await container.read(ticketRepositoryProvider).create(
          subject: 'Triage $stamp',
          details: 'Nobody has email',
          priority: 'Urgent',
          clientId: clientId);
      Future<TicketAi> offered() {
        container.invalidate(ticketPageProvider(t.id!));
        return container.read(ticketAiProvider(t.id!).future);
      }
      expect((await offered()).triage, isTrue);
      await ai.triage(t.id!);
      final change = (await offered())
          .suggestion!
          .changes
          .singleWhere((c) => c.field == 'priority');
      expect(change.now, 'Urgent');
      await ai.dismissTriage(t.id!);
      expect((await offered()).suggestion, isNull);
      await ai.triage(t.id!);
      await ai.applyTriage(t.id!, ['priority']);
      final now = await container.read(ticketRepositoryProvider).get(t.id!);
      expect(now!.priority, change.to);
    });

    test('a ticket written up as a document, then reviewed', () async {
      if (skipped()) return;
      final place = await ai.documentPlace(ticketId);
      expect(place.clientId, clientId);
      final w = await ai.ticketDocument(ticketId);
      expect(w.markdown, contains('## '));
      await ai.saveDocument(
          clientId: clientId,
          fromTicketId: ticketId,
          name: 'Write-up $stamp',
          description: w.description,
          markdown: w.markdown);
      final docs = await api.get('documents', 'read',
          query: {'client_id': clientId, 'limit': 500});
      final doc = docs.rows
          .singleWhere((d) => d['document_name'] == 'Write-up $stamp');
      expect(doc['document_content'], contains('<h2'));
      final id = int.parse('${doc['document_id']}');
      expect(
          await container.read(documentReviewOfferedProvider(
              (id: id, clientId: clientId)).future),
          isTrue);
      final r = await ai.reviewDocument(id);
      expect(r.verdict, isNotEmpty);
    });

    test('client briefing is offered and answers', () async {
      if (skipped()) return;
      expect(await container.read(briefingOfferedProvider(clientId).future),
          isTrue);
      expect(await ai.briefing(clientId, 30), isNotEmpty);
    });

    test('a ticket written up as an article', () async {
      if (skipped()) return;
      final w = await ai.ticketArticle(ticketId);
      final kb = container.read(kbRepositoryProvider)!;
      final id = await kb.createFromTicket(
          ticketId,
          KbDraft(
              title: '${w.title} $stamp',
              summary: w.description,
              markdown: w.markdown,
              published: false));
      final a = (await kb.get(id!))!;
      expect(a.published, isFalse);
      expect(a.markdown, w.markdown);
      expect((await ai.reviewArticle(id)).findings, isNotEmpty);
    });
  });

  test('ticket history sits between the replies', skip: !_live, () async {
    final tickets = container.read(ticketRepositoryProvider);
    final t = await tickets.create(
        subject: 'History $stamp',
        details: 'x',
        priority: 'Low',
        clientId: clientId);
    final id = t.id!;
    Future<void> note(String text) => web.addTicketReply(
          ticketId: id,
          clientId: clientId,
          statusId: 2,
          hours: 0,
          minutes: 0,
          seconds: 0,
          replyText: text,
          replyType: 0,
        );
    await note('first');
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect((await tickets.resolve(id, clientId: clientId)).ok, isTrue);
    final replies = await container.refresh(ticketRepliesProvider(id).future);
    final history = await container.refresh(ticketHistoryProvider(id).future);
    expect(history.replyTimes.keys, containsAll(replies.map((r) => r.id)));
    final thread = ticketThread(replies, history);
    final resolved = thread.indexWhere((e) =>
        e is List<TicketChange> &&
        e.any((c) => c.text.toLowerCase().contains('resolved')));
    final first = thread.indexWhere(
        (e) => e is TicketReply && e.bodyHtml.contains('first'));
    expect(resolved, isNonNegative);
    expect(resolved, lessThan(first));
    final at = (thread[resolved] as List<TicketChange>).first.at;
    expect(DateTime.now().difference(at).inMinutes.abs(), lessThan(5));
  });

  group('Knowledge Base', skip: !_live, () {
    test('write, read back and change an article', () async {
      final kb = container.read(kbRepositoryProvider)!;
      final id = await kb.create(KbDraft(
          title: 'Article $stamp',
          summary: 'A test',
          markdown: '# Steps\n\n1. One\n2. Two',
          visibility: 'clients',
          clientIds: [clientId]));
      var a = (await kb.list()).singleWhere((a) => a.id == id);
      expect(a.html, contains('<ol'));
      expect(a.clientIds, [clientId]);
      expect(a.published, isTrue);

      // Without its text, what it says stays.
      await kb.update(
          id, KbDraft(title: 'Renamed $stamp', published: false));
      a = (await kb.get(id))!;
      expect(a.title, 'Renamed $stamp');
      expect(a.markdown, '# Steps\n\n1. One\n2. Two');
      expect(a.visibility, 'agents');
      expect(a.published, isFalse);
      await kb.categories();
      await kb.tags('client');
      await kb.tags('kb_article');
    });

    test('rich text turns into Markdown', () async {
      final r = await api.post('kb_articles', 'create', body: {
        'kb_article_title': 'Rich $stamp',
        'kb_article_content': '<h2>Hi</h2><p>A <strong>b</strong></p>',
      });
      final kb = container.read(kbRepositoryProvider)!;
      final a = (await kb.get(r.insertId!))!;
      expect(a.markdown, isNull);
      expect(await web.htmlToMarkdown(a.html), contains('**b**'));
    });
  });

  group('agent banners', skip: !_live, () {
    late AgentBannerRepository repo;
    setUpAll(() {
      if (_live) repo = container.read(agentBannerRepositoryProvider)!;
    });

    test('client banner: post, show, hide, edit, archive, restore, delete', () async {
      final form = await repo.loadForm(clientId: clientId);
      expect(form.clientFixed, isTrue);
      expect(form.clientId, clientId);
      await repo.save(
        title: 'Credit hold $stamp',
        body: 'Ask accounts first',
        tone: 'warning',
        clientId: clientId,
        startsAt: '',
        endsAt: '',
      );
      var st = await repo.forClient(clientId);
      expect(st.canEdit, isTrue);
      final shown = st.showing.firstWhere((b) => b.title == 'Credit hold $stamp');
      expect(shown.tone, BannerTone.warning);
      expect(shown.hideable, isTrue);
      expect(st.clientBanners.map((b) => b.id), contains(shown.id));

      await repo.hide(shown.id);
      st = await repo.forClient(clientId);
      expect(st.showing.map((b) => b.id), isNot(contains(shown.id)));

      // Changing it brings it back for everyone who hid it. ITFlow compares
      // the two times to the second, so they can't share one.
      await Future.delayed(const Duration(milliseconds: 1100));
      final edit = await repo.loadForm(id: shown.id, clientId: clientId);
      expect(edit.title, 'Credit hold $stamp');
      expect(edit.tone, 'warning');
      await repo.save(
        id: shown.id,
        title: 'Credit hold $stamp',
        body: 'Ask accounts first - updated',
        tone: 'warning',
        clientId: clientId,
        startsAt: '',
        endsAt: '',
      );
      st = await repo.forClient(clientId);
      expect(st.showing.map((b) => b.id), contains(shown.id));

      await repo.archive(shown.id);
      st = await repo.forClient(clientId);
      expect(st.showing.map((b) => b.id), isNot(contains(shown.id)));
      expect((await repo.loadForm(id: shown.id)).archived, isTrue);
      await repo.restore(shown.id);
      await repo.delete(shown.id);
      st = await repo.forClient(clientId);
      expect(st.clientBanners.map((b) => b.id), isNot(contains(shown.id)));
    });

    test('every-client urgent banner shows everywhere and can\'t be hidden', () async {
      await repo.save(
        title: 'Urgent $stamp',
        body: '',
        tone: 'danger',
        clientId: 0,
        startsAt: '',
        endsAt: '',
      );
      final global = await repo.globalBanners();
      final b = global.firstWhere((x) => x.title == 'Urgent $stamp');
      expect(b.tone, BannerTone.danger);
      expect(b.hideable, isFalse);
      expect(b.clientName, isNull);
      final onClient = await repo.forClient(clientId);
      expect(onClient.showing.first.id, b.id, reason: 'Urgent sorts first');
      final admin = await repo.adminList();
      expect(admin, isNotNull);
      expect(admin!.map((x) => x.id), contains(b.id));
      await repo.delete(b.id);
    });

    test('scheduled banner is listed but not shown yet', () async {
      final next = DateTime.now().add(const Duration(days: 3));
      String two(int n) => n.toString().padLeft(2, '0');
      await repo.save(
        title: 'Later $stamp',
        body: '',
        tone: 'info',
        clientId: clientId,
        startsAt: '${next.year}-${two(next.month)}-${two(next.day)}T09:00',
        endsAt: '',
      );
      final st = await repo.forClient(clientId);
      expect(st.showing.map((b) => b.title), isNot(contains('Later $stamp')));
      final listed = st.clientBanners.firstWhere((b) => b.title == 'Later $stamp');
      expect(listed.status, 'Scheduled');
      await repo.delete(listed.id);
    });
  });

  group('technician setup code', skip: !_live, () {
    test('admin makes a code; it signs in without admin rights', () async {
      final agents = await web.fetchApiKeyAgents();
      expect(agents, isNotEmpty);
      final code = await createSetupCode(creds,
          agentId: agents.first.id, agentName: agents.first.name);
      final scanned = SetupCode.tryParse(code.encode())!;
      final techCreds =
          scanned.toCredentials(webEmail: _email, webPassword: _password);
      expect(techCreds.apiKeyManaged, isFalse);
      expect(techCreds.apiKeyExpiresAt!.isAfter(
          DateTime.now().add(const Duration(days: 300))), isTrue);
      final client = ItflowClient(
          baseUrl: techCreds.instanceUrl,
          apiKey: techCreds.apiKey,
          decryptPassword: techCreds.decryptPassword);
      expect((await client.get('clients', 'read', query: {'limit': 1})).success,
          isTrue);
      final vault = await client.get('credentials', 'read',
          query: {'limit': 1}, includeDecrypt: true);
      expect(vault.success, isTrue, reason: vault.message);
      // The app never rotates a key it didn't make for itself.
      expect(await rotateApiKeyIfNeeded(techCreds, force: true), isNull);
      if (code.apiKeyId != null) await web.revokeApiKey(code.apiKeyId!);
    });
  });

  group('quick payment', skip: !_live, () {
    test('ticket quick pay makes a sent invoice for the typed amount', () async {
      final t = await container.read(ticketRepositoryProvider).create(
            subject: 'Quick pay ticket $stamp',
            priority: 'Low',
            clientId: clientId,
            billable: true,
          );
      // Upstream only bills done tickets.
      expect((await container.read(ticketRepositoryProvider)
              .resolve(t.id!, clientId: clientId)).ok, isTrue);
      final r = await container.read(quickPayRepositoryProvider).create(
            clientId: clientId,
            ticketId: t.id,
            amount: 110,
            lineName: 'On-site service $stamp',
            note: 'Predeploy quick pay',
          );
      final inv = await api.get('invoices', 'read', query: {'invoice_id': r.invoiceId});
      expect(inv.row?['invoice_status'], 'Sent');
      expect(inv.row?['invoice_scope'], quickPayScope);
      expect(double.parse('${inv.row?['invoice_amount']}'), 110);
      expect(r.total, 110);
      expect(r.warning, isNull);
      final tk = await api.get('tickets', 'read', query: {'ticket_id': t.id});
      expect('${tk.row?['ticket_invoice_id']}', '${r.invoiceId}');
      final items = await api.get('invoice_items', 'read',
          query: {'invoice_id': r.invoiceId, 'limit': 50});
      final mine = items.rows
          .where((i) => '${i['item_invoice_id']}' == '${r.invoiceId}')
          .toList();
      expect(mine.length, 1);
      expect(mine.single['item_name'], 'On-site service $stamp');

      final form = await web.fetchInvoicePaymentForm(r.invoiceId);
      expect(form.balance, 110);
      await web.addInvoicePayment(
        csrfToken: form.csrfToken,
        invoiceId: r.invoiceId,
        balance: form.balance,
        currencyCode: form.currencyCode,
        date: DateTime.now().toIso8601String().substring(0, 10),
        amount: 110,
        accountId: form.defaultAccountId ?? form.accounts.first.id,
        paymentMethod: form.paymentMethods.first,
        reference: 'Cash, tendered 120.00, change 10.00',
      );
      final paid = await api.get('invoices', 'read', query: {'invoice_id': r.invoiceId});
      expect(paid.row?['invoice_status'], 'Paid');
    });

    test('non-billable ticket still takes the money, with a warning', () async {
      final r = await container.read(quickPayRepositoryProvider).create(
            clientId: clientId,
            ticketId: ticketId,
            amount: 50,
            lineName: 'Callout',
          );
      expect(r.warning, startsWith('Ticket not put on the invoice'));
      expect(r.total, 50);
    });

    test('an unpaid quick-pay invoice can be cancelled', () async {
      final r = await container.read(quickPayRepositoryProvider).create(
            clientId: clientId,
            amount: 25,
            lineName: 'Walked away $stamp',
          );
      await web.cancelInvoice(r.invoiceId);
      final inv = await api.get('invoices', 'read', query: {'invoice_id': r.invoiceId});
      expect(inv.row?['invoice_status'], 'Cancelled');
    });
  });

  group('notifications', skip: !_live, () {
    test('an assigned ticket shows, and marking it agrees with the website',
        () async {
      final subject = 'Bell $stamp';
      await create('tickets', {
        'ticket_client_id': clientId,
        'client_id': clientId,
        'ticket_subject': subject,
        'ticket_details': 'x',
        'ticket_priority': 'Low',
        // The account the server was set up with, which the suite signs in as.
        'ticket_assigned_to': 1,
        // Tell the team, or the API assigns it silently.
        'ticket_notify': 'agents',
      });
      final feed = parseNoticeFeed(await web.fetchNoticeFeed())!;
      final notice = feed.items.firstWhere((n) => n.text.contains(subject),
          orElse: () => fail('not in the feed: '
              '${feed.items.map((n) => n.text).take(5).toList()}'));
      expect(notice.unread, isTrue);
      expect(notice.forYou, isTrue, reason: notice.text);
      expect(notice.ticketId, isNotNull);

      Future<List<Notice>> page({bool all = false}) async =>
          parseNoticePage(await web.fetchAgentHtml('agent/notifications.php',
              query: {'q': subject, if (all) 'view': 'all'}));
      Iterable<int> ids(List<Notice> l) => l.map((n) => n.id);

      expect(ids(await page()), contains(notice.id));
      await web.markNotices([notice.id], read: true);
      expect(ids(await page()), isNot(contains(notice.id)));
      final read =
          (await page(all: true)).firstWhere((n) => n.id == notice.id);
      expect(read.unread, isFalse);
      expect(read.url, notice.url);
      await web.markNotices([notice.id], read: false);
      expect(ids(await page()), contains(notice.id));
      expect(ids(parseNoticePage(await web.fetchTicketNoticePage())),
          contains(notice.id));
    });
  });

  // Last: it replaces the key the other tests use.
  group('key rotation', skip: !_live, () {
    test('rotate now makes a new key and revokes the old one', () async {
      final oldKey = creds.apiKey;
      final updated = await rotateApiKeyIfNeeded(creds, force: true);
      expect(updated, isNotNull);
      expect(updated!.apiKey, isNot(oldKey));
      final fresh = ItflowClient(baseUrl: _url, apiKey: updated.apiKey);
      expect((await fresh.get('clients', 'read', query: {'limit': 1})).success, isTrue);
      final old = ItflowClient(baseUrl: _url, apiKey: oldKey);
      await expectLater(old.get('clients', 'read', query: {'limit': 1}),
          throwsA(isA<ApiException>()));
      // Not due yet: nothing happens.
      expect(await rotateApiKeyIfNeeded(updated), isNull);
    });
  });
}
