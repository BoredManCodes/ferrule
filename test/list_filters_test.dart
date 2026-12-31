import 'package:ferrule/core/list_filters.dart';
import 'package:ferrule/features/assets/asset_model.dart';
import 'package:ferrule/features/assets/asset_repository.dart';
import 'package:ferrule/features/assets/assets_screen.dart';
import 'package:ferrule/features/clients/client_form_screen.dart';
import 'package:ferrule/features/clients/client_model.dart';
import 'package:ferrule/features/clients/client_repository.dart';
import 'package:ferrule/features/clients/clients_screen.dart';
import 'package:ferrule/features/clients/contact_buttons.dart';
import 'package:ferrule/features/invoices/invoice_status.dart';
import 'package:ferrule/features/tickets/ticket_model.dart';
import 'package:ferrule/features/tickets/ticket_repository.dart';
import 'package:ferrule/features/tickets/tickets_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _FakeClients extends ClientRepository {
  _FakeClients(super.ref);
  static Map<String, dynamic>? saved;
  static String? error;

  @override
  Future<String?> update(int id, Map<String, dynamic> changes) async {
    saved = {...changes, 'id': id};
    return error;
  }
}

Future<void> _show(WidgetTester t, String start) async {
  _FakeClients.saved = null;
  _FakeClients.error = null;
  final router = GoRouter(initialLocation: start, routes: [
    GoRoute(path: '/assets', builder: (_, _) => const AssetsScreen()),
    GoRoute(path: '/tickets', builder: (_, _) => const TicketsScreen()),
    GoRoute(path: '/clients', builder: (_, _) => const ClientsScreen()),
    GoRoute(
      path: '/',
      builder: (c, _) => TextButton(
          onPressed: () => c.push('/edit'), child: const Text('open')),
    ),
    GoRoute(path: '/edit', builder: (_, _) => const ClientFormScreen(id: 1)),
  ]);
  addTearDown(router.dispose);
  final clients = [
    Client.fromRow({
      'client_id': 1,
      'client_name': 'Acme',
      'client_type': 'Retail',
      'client_currency_code': 'AUD',
    }),
    Client.fromRow(
        {'client_id': 2, 'client_name': 'Bolt', 'client_type': 'Trade'}),
  ];
  await t.pumpWidget(ProviderScope(
    overrides: [
      assetsProvider.overrideWith((ref) async => [
            Asset(id: 1, name: 'Spare', status: 'Ready To Deploy', clientId: 1),
            Asset(id: 2, name: 'Desk PC', status: 'Deployed', clientId: 1),
            Asset(id: 3, name: 'Old PC', status: 'Broken', clientId: 2),
          ]),
      clientsProvider.overrideWith((ref) async => clients),
      ticketsProvider.overrideWith((ref) async => [
            Ticket.fromRow({
              'ticket_id': 1,
              'ticket_subject': 'Printer jam',
              'ticket_client_id': 1,
            }),
            Ticket.fromRow({
              'ticket_id': 2,
              'ticket_subject': 'New laptop',
              'ticket_client_id': 2,
            }),
            Ticket.fromRow({'ticket_id': 3, 'ticket_subject': 'No client'}),
          ]),
      clientProvider.overrideWith((ref, id) async => clients[id - 1]),
      overdueClientIdsProvider.overrideWith((ref) async => {2}),
      clientRepositoryProvider.overrideWith(_FakeClients.new),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await t.pumpAndSettle();
}

Future<void> _pick(WidgetTester t, String value) async {
  await t.tap(find.byTooltip('Filter'));
  await t.pumpAndSettle();
  final chip = find.widgetWithText(FilterChip, value).last;
  await t.ensureVisible(chip);
  await t.tap(chip);
  await t.pumpAndSettle();
  await t.tap(find.text('Done'));
  await t.pumpAndSettle();
}

Map<String, dynamic> _invoice(String status, int days) => {
      'invoice_status': status,
      'invoice_due': DateTime.now()
          .add(Duration(days: days))
          .toIso8601String()
          .substring(0, 10),
    };

void main() {
  testWidgets('assets narrow to ready to deploy, and back', (t) async {
    await _show(t, '/assets');
    expect(find.text('Desk PC'), findsOneWidget);
    await _pick(t, 'Ready To Deploy');
    expect(find.text('Spare'), findsOneWidget);
    expect(find.text('Desk PC'), findsNothing);
    await t.tap(find.descendant(
        of: find.byType(InputChip), matching: find.byIcon(Icons.clear)));
    await t.pumpAndSettle();
    expect(find.text('Desk PC'), findsOneWidget);
  });

  testWidgets('clients narrow to the ones overdue', (t) async {
    await _show(t, '/clients');
    await _pick(t, 'Overdue');
    expect(find.text('Bolt'), findsOneWidget);
    expect(find.text('Acme'), findsNothing);
  });

  testWidgets('tickets show their client and can be searched by it',
      (t) async {
    await _show(t, '/tickets');
    expect(find.text('Acme'), findsOneWidget);
    expect(find.text('Bolt'), findsOneWidget);
    expect(find.text('No client'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'acme');
    await t.pumpAndSettle();
    expect(find.text('Printer jam'), findsOneWidget);
    expect(find.text('New laptop'), findsNothing);
  });

  testWidgets('a link can open a list already filtered', (t) async {
    await _show(t, '/assets?Status=Broken');
    expect(find.text('Old PC'), findsOneWidget);
    expect(find.text('Spare'), findsNothing);
  });

  test('values of one filter add up, filters narrow each other', () {
    final filters = [
      ListFilter<(String, String)>('A', (r) => [r.$1]),
      ListFilter<(String, String)>('B', (r) => [r.$2]),
    ];
    bool ok((String, String) r, FilterPicks p) => passesFilters(r, filters, p);
    expect(ok(('x', 'm'), {'A': {'x', 'y'}}), isTrue);
    expect(ok(('z', 'm'), {'A': {'x', 'y'}}), isFalse);
    expect(ok(('x', 'n'), {'A': {'x'}, 'B': {'m'}}), isFalse);
    expect(ok(('x', 'n'), {'Unknown': {'q'}}), isTrue);
  });

  test('only sent invoices past their due date are overdue', () {
    expect(invoiceOverdue(_invoice('Sent', -1)), isTrue);
    expect(invoiceOverdue(_invoice('Partial', -40)), isTrue);
    expect(invoiceOverdue(_invoice('Sent', 0)), isFalse);
    for (final s in ['Paid', 'Draft', 'Cancelled']) {
      expect(invoiceOverdue(_invoice(s, -40)), isFalse, reason: s);
    }
  });

  testWidgets('editing a client sends only what changed', (t) async {
    await _show(t, '/');
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    // This server has no rate on clients.
    expect(find.text('Hourly rate'), findsNothing);
    await t.enterText(find.widgetWithText(TextFormField, 'Name'), 'Acme Ltd');
    await t.scrollUntilVisible(find.text('Save Changes'), 200,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Save Changes'));
    await t.pumpAndSettle();
    expect(_FakeClients.saved, {'client_name': 'Acme Ltd', 'id': 1});
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a refused edit keeps the form open and says why', (t) async {
    await _show(t, '/');
    _FakeClients.error = 'This needs Modify on Clients';
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextFormField, 'Name'), 'Nope');
    await t.scrollUntilVisible(find.text('Save Changes'), 200,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Save Changes'));
    await t.pumpAndSettle();
    expect(find.text('This needs Modify on Clients'), findsOneWidget);
    expect(find.text('Edit Client'), findsOneWidget);
  });

  testWidgets('Call asks which number when there are several', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: ContactButtons(phones: [
          (label: 'Sam', value: '0400 000 001'),
          (label: 'Office', value: '02 0000 0000'),
        ], emails: []),
      ),
    ));
    expect(find.text('Email'), findsNothing);
    await t.tap(find.text('Call'));
    await t.pumpAndSettle();
    expect(find.text('Office'), findsOneWidget);
    expect(find.text('0400 000 001'), findsOneWidget);
  });
}
