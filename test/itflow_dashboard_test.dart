import 'dart:io';

import 'package:ferrule/core/api/providers.dart';
import 'package:ferrule/features/dashboard/itflow_dashboard.dart';
import 'package:ferrule/features/dashboard/itflow_dashboard_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _html = File('test/fixtures/itflow_dashboard.html').readAsStringSync();

void main() {
  final d = ItflowDashboard.parse(_html)!;

  test('reads the greeting and periods', () {
    expect(d.greeting, 'Good afternoon, Live');
    expect(d.summary, startsWith("It's Thursday"));
    expect(d.periods.singleWhere((p) => p.selected).key, 'ytd');
    expect(d.periods, hasLength(5));
  });

  test('reads what needs attention', () {
    expect([for (final a in d.attention!) (a.title, a.value, a.tone)], [
      ('Unassigned tickets', '1,204', Tone.warning),
      ('Overdue invoices', '2', Tone.danger),
      ('Draft invoices', '8', Tone.neutral),
    ]);
    expect(d.attention![1].detail, r'$300.00 outstanding');
  });

  test('reads my tickets', () {
    final t = d.tickets!.first;
    expect((t.id, t.ref, t.subject), (7, 'TCK-7', 'Predeploy ticket 1'));
    expect((t.client, t.priority, t.status), ('Ferrule Predeploy 1', 'High', 'Open'));
    expect(t.activity, '2 days ago');
    expect([for (final t in d.tickets!) t.slaBreached],
        [true, false, false, false, false]);
    expect(d.ticketTotal, 5);
  });

  test('reads the schedule, time and team', () {
    final e = d.schedule!.single;
    expect((e.day, e.time), ('Today', '9:30 AM'));
    expect(e.title, 'TCK-7 Swap the switch');
    expect(e.detail, 'Onsite Example Co');
    expect(d.timeWeek!.headline, '1h 12m');
    expect(d.timeWeek!.note, 'Last week 0m');
    expect([for (final r in d.timeWeek!.rows) r.title],
        ['Billable 0m', 'Not billable 1h 12m']);
    final t = d.team!.single;
    expect((t.title, t.value, t.detail), ('Live Test', '5', '2 past SLA'));
    expect((t.fill, t.badFill), (0.6, 0.4));
  });

  test('reads the money', () {
    expect(d.moneyTitle, 'Finance');
    expect([for (final m in d.money) (m.title, m.value)], [
      ('Income', r'$1,200.00'),
      ('Expenses', r'$98.72'),
      ('Profit', r'$1,101.28'),
    ]);
    expect(d.money.first.detail, '↑ 12.5% vs last year');
    expect(d.money.first.tone, Tone.success);
    expect(d.now.first.title, 'Receivables');
    expect(d.now.first.detail, 'owed to you now');
    expect(d.now.first.value, r'$2,000.00');
    expect(d.accounts!.rows.single.title, 'Cash');
    expect(d.accounts!.rows.single.value, r'$1,101.28');
    expect(d.aging!.headline, r'$2,000.00');
    expect(d.aging!.note, 'owed on 16 invoices');
    expect(d.agingBuckets, hasLength(5));
    expect(d.agingBuckets.first.fill, 1);
    expect(d.agingBuckets[1].fill, 0);
    expect(d.currency, 'AUD');
  });

  test('reads the charts', () {
    expect(d.ticketTrend!.labels.last, 'Dec 28');
    expect(d.ticketTrend!.series.first.values.last, 16);
    expect(d.cashFlow!.series.first.values.last, 880);
    expect(d.breakdowns['Expenses by category'], [
      (label: 'Advertising', value: 98.72),
    ]);
  });

  test('an unknown page gives nothing', () {
    expect(ItflowDashboard.parse('<html><h1>Dashboard</h1></html>'), isNull);
    expect(ItflowDashboard.parse(''), isNull);
  });

  test('sections the role lacks are left out', () {
    final none = ItflowDashboard.parse('<div class="itflow-dash"></div>')!;
    expect(none.attention, isNull);
    expect(none.tickets, isNull);
    expect(none.accounts, isNull);
    expect(none.latestIncome, isNull);
    expect(none.money, isEmpty);
  });

  test('links open the matching screen', () {
    expect(appRouteFor('/agent/ticket.php?client_id=5&ticket_id=7'),
        '/tickets/7');
    expect(appRouteFor('/agent/invoices.php?status=Overdue'),
        '/invoices?Status=Overdue');
    expect(appRouteFor('/agent/tickets.php?assigned=unassigned'),
        '/tickets?Assigned=Unassigned');
    expect(appRouteFor('/agent/tickets.php?sla=breached'), isNull);
    expect(appRouteFor('/agent/client_overview.php?client_id=3'), '/clients/3');
    expect(appRouteFor('/agent/accounts.php'), isNull);
  });

  for (final (name, size, text) in [
    ('phone', const Size(380, 800), 1.0),
    ('phone, large text', const Size(380, 800), 1.6),
    ('tablet upright', const Size(800, 1200), 1.0),
    ('tablet sideways', const Size(1280, 900), 1.0),
  ]) {
    for (final page in [_html, '<div class="itflow-dash"></div>']) {
      testWidgets('$name lays out ${page.length > 99 ? 'all' : 'nothing'}',
          (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.view.reset);
        addTearDown(
            tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(ProviderScope(
          overrides: [
            credentialsProvider.overrideWith(_NoCredentials.new),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ItflowDashboardView(
                    data: ItflowDashboard.parse(page)!, onPeriod: (_) {}),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}

class _NoCredentials extends CredentialsController {
  @override
  Future<Never> build() => Future.error('none');
}
