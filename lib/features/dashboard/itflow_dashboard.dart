import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../../core/api/providers.dart';
import '../../core/util.dart';

/// Good, bad and so on, as ITFlow colours it.
enum Tone { danger, warning, info, success, neutral }

/// A line on the dashboard: a name, a smaller note, an amount and a link.
class DashRow {
  final String title;
  final String? detail;
  final String value;
  final String? url;
  final Tone tone;

  /// How much of its bar is filled, and how much of that is past its SLA.
  final double fill;
  final double badFill;

  const DashRow({
    required this.title,
    this.detail,
    this.value = '',
    this.url,
    this.tone = Tone.neutral,
    this.fill = 0,
    this.badFill = 0,
  });
}

class DashTicket {
  final int id;
  final String ref;
  final String subject;
  final String client;
  final String priority;
  final String status;
  final String activity;
  final bool slaBreached;

  const DashTicket({
    required this.id,
    required this.ref,
    required this.subject,
    required this.client,
    required this.priority,
    required this.status,
    required this.activity,
    required this.slaBreached,
  });
}

class DashEvent {
  final String day;
  final String time;
  final String title;
  final String? detail;
  final String? url;

  const DashEvent(
      {required this.day,
      required this.time,
      required this.title,
      this.detail,
      this.url});
}

class DashSeries {
  final String name;
  final List<double> values;
  final List<double>? expected;
  const DashSeries(this.name, this.values, [this.expected]);
}

class DashChart {
  final List<String> labels;
  final List<DashSeries> series;
  const DashChart(this.labels, this.series);

  bool get isEmpty => series
      .every((s) => [...s.values, ...?s.expected].every((v) => v == 0));
}

/// A card with a headline figure and rows under it.
class DashCard {
  final String? headline;
  final String? note;
  final List<DashRow> rows;
  const DashCard({this.headline, this.note, this.rows = const []});
}

/// Everything on ITFlow's own dashboard page. ITFlow leaves out what the
/// user's role can't see, and so a null section is one to leave out here.
class ItflowDashboard {
  final String greeting;
  final String summary;
  final List<({String key, String label, bool selected})> periods;
  final List<DashRow>? attention;
  final List<DashTicket>? tickets;
  final int ticketTotal;
  final List<DashEvent>? schedule;
  final DashCard? timeWeek;
  final DashChart? timeChart;
  final List<DashRow>? team;
  final DashChart? ticketTrend;
  final String? moneyTitle;
  final String? moneyNote;
  final List<DashRow> money;
  final List<DashRow> now;
  final DashChart? cashFlow;
  final DashCard? accounts;
  final DashCard? aging;
  final List<DashRow> agingBuckets;
  final List<DashRow>? topClients;
  final Map<String, List<({String label, double value})>> breakdowns;
  final List<DashRow>? latestIncome;
  final List<DashRow>? latestExpenses;
  final DashChart? trips;
  final String? tripsNote;
  final String? currency;

  const ItflowDashboard({
    required this.greeting,
    required this.summary,
    this.periods = const [],
    this.attention,
    this.tickets,
    this.ticketTotal = 0,
    this.schedule,
    this.timeWeek,
    this.timeChart,
    this.team,
    this.ticketTrend,
    this.moneyTitle,
    this.moneyNote,
    this.money = const [],
    this.now = const [],
    this.cashFlow,
    this.accounts,
    this.aging,
    this.agingBuckets = const [],
    this.topClients,
    this.breakdowns = const {},
    this.latestIncome,
    this.latestExpenses,
    this.trips,
    this.tripsNote,
    this.currency,
  });

  /// Reads ITFlow's dashboard page. Null when it isn't one this knows, such
  /// as the dashboard of an older ITFlow.
  static ItflowDashboard? parse(String html) {
    final root = html_parser.parse(html).querySelector('.itflow-dash');
    if (root == null) return null;
    final data = _chartData(html);

    final cards = <String, Element>{};
    for (final h in root.querySelectorAll('h3.card-title')) {
      Element? e = h;
      while (e != null && !e.classes.contains('card')) {
        e = e.parent;
      }
      if (e != null) cards[_text(h)] = e;
    }
    List<DashRow>? rows(String title) => cards[title]
        ?.querySelectorAll('.list-group-item')
        .map(_row)
        .toList();

    final rail = root.querySelector('.itflow-dash-rail');
    final mine = cards['Open and assigned to you'];
    final time = cards['Your time this week'];
    final aging = cards['Receivables aging'];
    final accounts = cards['Accounts'];
    final money = root.querySelectorAll('.itflow-dash-money > a');
    final moneyHead = root
        .querySelectorAll('h2.itflow-dash-section')
        .where((h) => const {'Finance', 'Billing'}.contains(_text(h)))
        .firstOrNull;

    return ItflowDashboard(
      greeting: _text(root.querySelector('.itflow-dash-greeting')),
      summary: _text(root.querySelector('.itflow-dash-greeting + p')),
      periods: [
        for (final o in root.querySelectorAll('#dashboardPeriod option'))
          (
            key: o.attributes['value'] ?? '',
            label: _text(o),
            selected: o.attributes.containsKey('selected')
          ),
      ],
      attention: rail?.querySelectorAll('a.itflow-dash-rail-item').map((a) {
        return DashRow(
          title: _text(a.querySelector('.itflow-dash-rail-label')),
          value: _text(a.querySelector('.itflow-dash-rail-count')),
          detail: _orNull(_text(a.querySelector('.itflow-dash-rail-detail'))),
          url: a.attributes['href'],
          tone: _tone(a.attributes['style'] ?? ''),
        );
      }).toList(),
      tickets: mine?.querySelectorAll('a.list-group-item').map(_ticket).toList(),
      ticketTotal: int.tryParse(
              _text(mine?.querySelector('.card-header a'))
                  .replaceAll(RegExp(r'\D'), '')) ??
          0,
      schedule: _schedule(cards['Your schedule']),
      timeWeek: time == null
          ? null
          : DashCard(
              headline:
                  _orNull(_text(time.querySelector('.itflow-dash-money-value'))),
              note: _orNull(_text(time.querySelector('.card-header .small'))),
              rows: [
                for (final s in time.querySelectorAll('.itflow-dash-legend-swatch'))
                  DashRow(title: _text(s.parent)),
              ],
            ),
      timeChart: _listChart(data['time_week'],
          const {'billable': 'Billable', 'other': 'Not billable'}),
      team: cards['Open tickets by tech']
          ?.querySelectorAll('.itflow-dash-bar')
          .map(_bar)
          .toList(),
      ticketTrend: _listChart(data['ticket_trend'],
          const {'opened': 'Opened', 'resolved': 'Resolved'}),
      moneyTitle: moneyHead == null ? null : _text(moneyHead),
      moneyNote: _orNull(_text(moneyHead?.nextElementSibling)),
      money: money.map(_moneyCell).toList(),
      now: root
          .querySelectorAll('.itflow-dash-now .list-group-item')
          .map(_row)
          .toList(),
      cashFlow: _cashFlow(data['cash_flow']),
      accounts: accounts == null
          ? null
          : DashCard(
              headline: _orNull(
                  _text(accounts.querySelector('.itflow-dash-money-value'))),
              rows: rows('Accounts')!,
            ),
      aging: aging == null
          ? null
          : DashCard(
              headline: _orNull(
                  _text(aging.querySelector('.itflow-dash-money-value'))),
              note: _orNull(_text(
                  aging.querySelector('.itflow-dash-money-value + .small'))),
              rows: rows('Receivables aging')!,
            ),
      agingBuckets: _aging(aging),
      topClients: cards['Top clients']
          ?.querySelectorAll('.itflow-dash-bar')
          .map(_bar)
          .toList(),
      breakdowns: _breakdowns(data['breakdowns']),
      latestIncome: rows('Latest income'),
      latestExpenses: rows('Latest expenses'),
      trips: _trips(data['trips']),
      tripsNote: _orNull(_text(cards['Trips']?.querySelector('.card-header .small'))),
      currency: str(data['currency']),
    );
  }

  static String _text(Element? e) =>
      (e?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Text of [e] with a space between its parts, for parts the page only
  /// keeps apart with margins.
  static String _spaced(Element? e) => (e?.nodes ?? const <Node>[])
      .map((n) => (n.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((t) => t.isNotEmpty)
      .join(' ');

  static String? _orNull(String s) => s.isEmpty ? null : s;

  static Tone _tone(String css) {
    for (final t in Tone.values) {
      if (css.contains('--bs-${t.name}')) return t;
    }
    return Tone.neutral;
  }

  static Tone _textTone(Element e) {
    final cls = [
      e.className,
      for (final c in e.querySelectorAll('[class]')) c.className
    ].join(' ');
    if (cls.contains('text-danger')) return Tone.danger;
    if (cls.contains('text-warning')) return Tone.warning;
    if (cls.contains('text-success')) return Tone.success;
    return Tone.neutral;
  }

  /// Text of [e] without the text of [child] inside it.
  static String _without(Element e, Element? child) {
    if (child == null) return _text(e);
    final copy = e.clone(true);
    copy.querySelector('.small')?.remove();
    return _text(copy);
  }

  /// A row with its name on the left and an amount on the right.
  static DashRow _row(Element e) {
    final left = e.children.first;
    final link = e.localName == 'a' ? e : e.querySelector('a');
    final String title;
    String? detail;
    if (left.classes.contains('overflow-hidden')) {
      title = _text(left.children.firstOrNull);
      if (left.children.length > 1) detail = _text(left.children[1]);
    } else {
      final small = left.querySelector('.small');
      title = _without(left, small);
      detail = small == null ? null : _text(small);
    }
    return DashRow(
      title: title,
      detail: detail == null ? null : _orNull(detail),
      value: e.children.length > 1 ? _text(e.children.last) : '',
      url: link?.attributes['href'],
      tone: _textTone(e),
    );
  }

  static DashTicket _ticket(Element a) {
    final main = a.querySelector('.overflow-hidden');
    final first = main?.children.firstOrNull;
    final ref = first?.querySelector('.small');
    final badges = a.querySelectorAll('.badge');
    return DashTicket(
      id: int.tryParse(Uri.tryParse(a.attributes['href'] ?? '')
                  ?.queryParameters['ticket_id'] ??
              '') ??
          0,
      ref: _text(ref),
      subject: first == null ? '' : _without(first, ref),
      client: main != null && main.children.length > 1
          ? _text(main.children[1])
          : '',
      priority: (a.querySelector('.itflow-dash-dot')?.attributes['title'] ?? '')
          .replaceFirst(' priority', ''),
      slaBreached: badges.any((b) => _text(b) == 'SLA'),
      status: badges.map(_text).where((t) => t != 'SLA').firstOrNull ?? '',
      activity: _text(a.querySelector('[title^="Last activity"]')),
    );
  }

  static List<DashEvent>? _schedule(Element? card) {
    if (card == null) return null;
    var day = '';
    final out = <DashEvent>[];
    for (final e
        in card.querySelector('.itflow-dash-schedule')?.children ??
            const <Element>[]) {
      if (e.classes.contains('itflow-dash-schedule-day')) {
        day = _text(e);
        continue;
      }
      final main = e.querySelector('.overflow-hidden');
      final kids = main?.children ?? const <Element>[];
      out.add(DashEvent(
        day: day,
        time: _text(e.querySelector('.itflow-dash-schedule-time')),
        title: _spaced(kids.firstOrNull),
        detail: kids.length > 1 ? _orNull(_spaced(kids[1])) : null,
        url: e.attributes['href'],
      ));
    }
    return out;
  }

  static DashRow _bar(Element a) {
    final value = a.querySelector('.itflow-dash-bar-value');
    final note = value?.querySelector('span');
    var good = 0.0, bad = 0.0;
    for (final f in a.querySelectorAll('.itflow-dash-bar-fill')) {
      final w = double.tryParse(RegExp(r'width:\s*([\d.]+)%')
                  .firstMatch(f.attributes['style'] ?? '')
                  ?.group(1) ??
              '') ??
          0;
      f.classes.contains('bg-danger') ? bad += w / 100 : good += w / 100;
    }
    var amount = _text(value);
    final small = _text(note);
    if (small.isNotEmpty) amount = amount.replaceFirst(small, '').trim();
    return DashRow(
      title: _text(a.querySelector('.itflow-dash-bar-label')),
      detail: _orNull(small),
      value: amount,
      url: a.attributes['href'],
      fill: good.clamp(0, 1),
      badFill: bad.clamp(0, 1),
    );
  }

  static DashRow _moneyCell(Element a) {
    final kids = a.children;
    final note = kids.length > 2 ? kids[2] : null;
    final arrow = note?.querySelector('i')?.className ?? '';
    final text = _text(note);
    return DashRow(
      title: _text(kids.firstOrNull),
      value: kids.length > 1 ? _text(kids[1]) : '',
      detail: _orNull(arrow.contains('fa-arrow-up')
          ? '↑ $text'
          : arrow.contains('fa-arrow-down')
              ? '↓ $text'
              : text),
      url: a.attributes['href'],
      tone: note == null ? Tone.neutral : _textTone(note),
    );
  }

  static List<DashRow> _aging(Element? card) {
    if (card == null) return const [];
    final widths = <String, double>{
      for (final s
          in card.querySelectorAll('.itflow-dash-aging span'))
        s.className: (double.tryParse(RegExp(r'width:\s*([\d.]+)%')
                        .firstMatch(s.attributes['style'] ?? '')
                        ?.group(1) ??
                    '') ??
                0) /
            100,
    };
    return [
      for (final cell in card.querySelectorAll('.card-body .row > div'))
        if (cell.children.length > 1)
          DashRow(
            title: _text(cell.children[0]),
            value: _text(cell.children[1]),
            fill: widths.entries
                    .where((w) => cell
                        .querySelector('.itflow-dash-legend-swatch')!
                        .classes
                        .contains(w.key))
                    .firstOrNull
                    ?.value ??
                0,
          ),
    ];
  }

  static Map<String, dynamic> _chartData(String html) {
    final m = RegExp(r'window\.itflowDashboardData = (\{.*?\});\s*</script>',
            dotAll: true)
        .firstMatch(html);
    if (m == null) return const {};
    try {
      final v = jsonDecode(m.group(1)!);
      return v is Map<String, dynamic> ? v : const {};
    } on FormatException {
      return const {};
    }
  }

  static List<double> _numbers(dynamic v) =>
      v is List ? [for (final n in v) toDouble(n) ?? 0] : const [];

  static List<String> _strings(dynamic v) =>
      v is List ? [for (final s in v) '$s'] : const [];

  static DashChart? _listChart(dynamic rows, Map<String, String> names) {
    if (rows is! List) return null;
    final maps = rows.whereType<Map>().toList();
    return DashChart([
      for (final r in maps) '${r['label']}'
    ], [
      for (final n in names.entries)
        DashSeries(n.value, [for (final r in maps) toDouble(r[n.key]) ?? 0]),
    ]);
  }

  static DashChart? _cashFlow(dynamic v) {
    if (v is! Map) return null;
    return DashChart(_strings(v['labels']), [
      DashSeries('Income', _numbers(v['income']), _numbers(v['expected_income'])),
      DashSeries(
          'Expenses', _numbers(v['expenses']), _numbers(v['expected_expenses'])),
    ]);
  }

  static DashChart? _trips(dynamic v) {
    if (v is! Map) return null;
    // The distances are the list as long as the labels.
    final labels = _strings(v['labels']);
    for (final e in v.entries) {
      if (e.key == 'labels' || e.value is! List) continue;
      final values = _numbers(e.value);
      if (values.length == labels.length) {
        return DashChart(labels, [DashSeries('Distance', values)]);
      }
    }
    return null;
  }

  static Map<String, List<({String label, double value})>> _breakdowns(
      dynamic v) {
    if (v is! Map) return const {};
    return {
      for (final (key, title) in const [
        ('income_by_category', 'Income by category'),
        ('expenses_by_category', 'Expenses by category'),
        ('expenses_by_vendor', 'Expenses by vendor'),
      ])
        if (v[key] is Map)
          title: [
            for (final (i, label) in _strings(v[key]['labels']).indexed)
              (
                label: label,
                value: _numbers(v[key]['values']).elementAtOrNull(i) ?? 0
              ),
          ],
    };
  }
}

/// ITFlow's dashboard for a period, or the one ITFlow picks when null. Null
/// without a web login or on an ITFlow with the old dashboard.
final itflowDashboardProvider = FutureProvider.autoDispose
    .family<ItflowDashboard?, String?>((ref, period) async {
  await ref.watch(credentialsProvider.future);
  final web = ref.watch(itflowWebClientProvider);
  if (web == null) return null;
  // Kept for a few minutes, so moving between tabs doesn't load it again. A
  // refused sign-in is kept too, or each visit would ask for a 2FA code.
  final link = ref.keepAlive();
  final timer = Timer(const Duration(minutes: 5), link.close);
  ref.onDispose(timer.cancel);
  return ItflowDashboard.parse(await web.fetchAgentHtml('agent/dashboard.php',
      query: {'period': ?period}));
}, retry: (_, _) => null);

/// Where one of ITFlow's links goes in the app, or null for pages the app
/// doesn't have.
String? appRouteFor(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  final q = uri.queryParameters;
  final page = uri.pathSegments.lastOrNull ?? '';
  String to(String path, [Map<String, String> filters = const {}]) => Uri(
          path: path, queryParameters: filters.isEmpty ? null : filters)
      .toString();
  final soon = q['expire_days'] == '30' ||
      q['show'] == 'soon' ||
      q['status'] == 'renewing';
  return switch (page) {
    'ticket.php' when q['ticket_id'] != null => '/tickets/${q['ticket_id']}',
    'tickets.php' when q['assigned'] == 'unassigned' =>
      to('/tickets', {'Assigned': 'Unassigned'}),
    // By technician or SLA, which the app's list can't narrow to.
    'tickets.php' when q.isNotEmpty => null,
    'tickets.php' => '/tickets',
    'invoice.php' when q['invoice_id'] != null =>
      '/invoices/${q['invoice_id']}',
    'invoices.php' when q['client_id'] != null => '/clients/${q['client_id']}',
    'invoices.php' when q['hardware'] != null => null,
    'invoices.php' => to('/invoices', {'Status': ?q['status']}),
    'client_overview.php' when q['client_id'] != null =>
      '/clients/${q['client_id']}',
    'domains.php' => to('/domains', {if (soon) 'Expiry': 'Within 30 days'}),
    'certificates.php' =>
      to('/certificates', {if (soon) 'Expiry': 'Within 30 days'}),
    'software.php' => to('/software', {if (soon) 'Expiry': 'Within 30 days'}),
    'assets.php' => to('/assets', {if (soon) 'Warranty': 'Within 30 days'}),
    'expenses.php' when q['show'] == null => '/expenses',
    _ => null,
  };
}
