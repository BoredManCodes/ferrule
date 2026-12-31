import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/providers.dart';
import 'dash_charts.dart';
import 'itflow_dashboard.dart';

/// ITFlow's dashboard, laid out the way the website does it: side by side on
/// a tablet, one card after another on a phone.
class ItflowDashboardView extends ConsumerWidget {
  final ItflowDashboard data;
  final bool loading;
  final ValueChanged<String> onPeriod;

  const ItflowDashboardView({
    super.key,
    required this.data,
    required this.onPeriod,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = data;
    final root = ref.watch(credentialsProvider).value?.instanceUrl;

    /// Opens a link in the app, or on the website when the app lacks the page.
    VoidCallback? go(String? url) {
      if (url == null || url.isEmpty) return null;
      final route = appRouteFor(url);
      if (route != null) return () => context.push(route);
      final web = root == null ? null : Uri.tryParse(root)?.resolve(url);
      if (web == null) return null;
      return () => launchUrl(web, mode: LaunchMode.externalApplication);
    }

    final currency = NumberFormat.simpleCurrency(
        name: d.currency, decimalDigits: 0);
    String money(double v) => currency.format(v);
    String count(double v) => NumberFormat.decimalPattern().format(v);

    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 960;
      final medium = box.maxWidth >= 600;

      /// Cards beside each other, or stacked when there isn't room. A null
      /// card is one the user can't see.
      Widget row(List<(int, Widget?)> cards, {bool? across}) {
        final shown = [
          for (final (flex, w) in cards)
            if (w != null) (flex, w)
        ];
        if (shown.isEmpty) return const SizedBox.shrink();
        if (!(across ?? wide)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (_, w) in shown)
                Padding(padding: const EdgeInsets.only(bottom: 12), child: w),
            ],
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, (flex, w)) in shown.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(flex: flex, child: w),
                ],
              ],
            ),
          ),
        );
      }

      List<Widget> rows(List<DashRow>? list) => [
            for (final r in list ?? const <DashRow>[])
              _RowTile(row: r, onTap: go(r.url)),
          ];

      final period = d.periods.where((p) => p.selected).firstOrNull;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.greeting,
                      style: Theme.of(context).textTheme.headlineSmall),
                  Text(d.summary, style: _muted(context)),
                ],
              ),
              if (d.periods.length > 1)
                DropdownButton<String>(
                  value: period?.key,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final p in d.periods)
                      DropdownMenuItem(value: p.key, child: Text(p.label)),
                  ],
                  onChanged: (v) => v == null ? null : onPeriod(v),
                ),
            ],
          ),
          SizedBox(
            height: 16,
            child: loading
                ? const Center(child: LinearProgressIndicator())
                : null,
          ),
          if (d.attention != null) ...[
            const _Heading('Needs attention'),
            _Attention(items: d.attention!, go: go),
            const SizedBox(height: 20),
          ],
          if (d.tickets != null || d.schedule != null) ...[
            const _Heading('Your day'),
            row([
              (2, d.tickets == null ? null : _Tickets(data: d)),
              (1, d.schedule == null ? null : _Schedule(d.schedule!, go: go)),
            ]),
            row(across: medium, [
              (1, d.timeWeek == null ? null : _TimeWeek(data: d)),
              (
                1,
                d.team == null
                    ? null
                    : _DashCardBox(
                        title: 'Open tickets by tech',
                        empty: d.team!.isEmpty ? 'No open tickets.' : null,
                        children: [
                          for (final r in d.team!)
                            _BarRow(row: r, onTap: go(r.url)),
                        ],
                      )
              ),
              (
                1,
                d.ticketTrend == null
                    ? null
                    : _DashCardBox(
                        title: 'Opened and resolved',
                        note: 'Last 12 weeks',
                        padded: [DashBars(chart: d.ticketTrend!, format: count)],
                      )
              ),
            ]),
            const SizedBox(height: 8),
          ],
          if (d.money.isNotEmpty || d.now.isNotEmpty) ...[
            _Heading(d.moneyTitle ?? 'Finance', note: d.moneyNote),
            row(across: medium, [
              (
                2,
                d.money.isEmpty
                    ? null
                    : Card(
                        clipBehavior: Clip.antiAlias,
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final m in d.money)
                                Expanded(
                                    child: _Money(row: m, onTap: go(m.url))),
                            ],
                          ),
                        ),
                      )
              ),
              (
                1,
                d.now.isEmpty
                    ? null
                    : _DashCardBox(title: 'Right now', children: rows(d.now))
              ),
            ]),
          ],
          row([
            (
              2,
              d.cashFlow == null
                  ? null
                  : _DashCardBox(title: 'Cash flow', padded: [
                      DashBars(
                          chart: d.cashFlow!, format: money, height: 240),
                      if (d.cashFlow!.series
                          .any((s) => s.expected?.any((v) => v > 0) ?? false))
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text('Lighter bars are expected.',
                              style: _muted(context)),
                        ),
                    ])
            ),
            (
              1,
              d.accounts == null
                  ? null
                  : _DashCardBox(
                      title: 'Accounts',
                      headline: d.accounts!.headline,
                      headlineNote: 'Total balance',
                      empty:
                          d.accounts!.rows.isEmpty ? 'No accounts yet.' : null,
                      children: rows(d.accounts!.rows),
                    )
            ),
          ]),
          row(across: medium, [
            (
              1,
              d.aging == null
                  ? null
                  : _DashCardBox(
                      title: 'Receivables aging',
                      headline: d.aging!.headline,
                      headlineNote: d.aging!.note,
                      empty: d.aging!.headline == null
                          ? 'Nothing is owed on unpaid invoices.'
                          : null,
                      padded: [
                        if (d.agingBuckets.isNotEmpty) _Aging(d.agingBuckets)
                      ],
                      children: rows(d.aging!.rows),
                    )
            ),
            (
              1,
              d.topClients == null
                  ? null
                  : _DashCardBox(
                      title: 'Top clients',
                      note: period == null ? 'Paid' : 'Paid, ${period.label}',
                      empty: d.topClients!.isEmpty
                          ? 'No client payments in this period.'
                          : null,
                      children: [
                        for (final r in d.topClients!)
                          _BarRow(row: r, onTap: go(r.url)),
                      ],
                    )
            ),
          ]),
          row(across: medium, [
            for (final b in d.breakdowns.entries)
              (
                1,
                _DashCardBox(
                  title: b.key,
                  note: 'Top 5',
                  empty: b.value.isEmpty ? 'Nothing in this period.' : null,
                  padded: [
                    if (b.value.isNotEmpty)
                      DashDonut(parts: b.value, format: money)
                  ],
                )
              ),
          ]),
          row(across: medium, [
            (
              1,
              d.latestIncome == null
                  ? null
                  : _DashCardBox(
                      title: 'Latest income',
                      empty:
                          d.latestIncome!.isEmpty ? 'No payments yet.' : null,
                      children: rows(d.latestIncome),
                    )
            ),
            (
              1,
              d.latestExpenses == null
                  ? null
                  : _DashCardBox(
                      title: 'Latest expenses',
                      empty:
                          d.latestExpenses!.isEmpty ? 'No expenses yet.' : null,
                      children: rows(d.latestExpenses),
                    )
            ),
            (
              1,
              d.trips == null
                  ? null
                  : _DashCardBox(
                      title: 'Trips',
                      note: d.tripsNote,
                      padded: [DashBars(chart: d.trips!, format: count)],
                    )
            ),
          ]),
          if (d.attention == null &&
              d.tickets == null &&
              d.money.isEmpty &&
              d.now.isEmpty)
            const _DashCardBox(
                title: 'Dashboard',
                empty: 'Your ITFlow role has no dashboard sections.'),
        ],
      );
    });
  }
}

TextStyle _muted(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall!.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant);

Color _toneColor(BuildContext context, Tone tone) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (tone) {
    Tone.danger => Theme.of(context).colorScheme.error,
    Tone.warning => dark ? Colors.amber.shade300 : Colors.orange.shade900,
    Tone.info => dark ? Colors.lightBlue.shade200 : Colors.blue.shade800,
    Tone.success => dark ? Colors.green.shade300 : Colors.green.shade800,
    Tone.neutral => Theme.of(context).colorScheme.onSurface,
  };
}

class _Heading extends StatelessWidget {
  final String title;
  final String? note;
  const _Heading(this.title, {this.note});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (note != null) Text(note!, style: _muted(context)),
          ],
        ),
      );
}

class _DashCardBox extends StatelessWidget {
  final String title;
  final String? note;
  final String? headline;
  final String? headlineNote;
  final String? empty;

  /// Content kept off the card's edges.
  final List<Widget> padded;

  /// Rows that run edge to edge.
  final List<Widget> children;

  const _DashCardBox({
    required this.title,
    this.note,
    this.headline,
    this.headlineNote,
    this.empty,
    this.padded = const [],
    this.children = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(child: Text(title, style: theme.titleSmall)),
                      const SizedBox(width: 8),
                      if (note != null)
                        Flexible(
                          child: Text(note!,
                              textAlign: TextAlign.end,
                              style: _muted(context)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (headline != null) ...[
                    Text(headline!, style: theme.headlineSmall),
                    if (headlineNote != null)
                      Text(headlineNote!, style: _muted(context)),
                    const SizedBox(height: 8),
                  ],
                  ...padded,
                  if (empty != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(empty!,
                          textAlign: TextAlign.center, style: _muted(context)),
                    ),
                ],
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _RowTile extends StatelessWidget {
  final DashRow row;
  final VoidCallback? onTap;
  const _RowTile({required this.row, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyMedium),
                  if (row.detail != null)
                    Text(row.detail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _muted(context)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(row.value,
                style: theme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: _toneColor(context, row.tone))),
          ],
        ),
      ),
    );
  }
}

class _BarRow extends StatelessWidget {
  final DashRow row;
  final VoidCallback? onTap;
  const _BarRow({required this.row, this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context).textTheme;
    int part(double v) => (v * 1000).round();
    final rest = 1000 - part(row.fill) - part(row.badFill);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(row.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyMedium),
                ),
                if (row.detail != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(row.detail!,
                        style: _muted(context).copyWith(
                            color: row.badFill > 0 ? scheme.error : null)),
                  ),
                Text(row.value,
                    style: theme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 6,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (row.fill > 0)
                      Expanded(
                          flex: part(row.fill),
                          child: ColoredBox(color: scheme.primary)),
                    if (row.badFill > 0)
                      Expanded(
                          flex: part(row.badFill),
                          child: ColoredBox(color: scheme.error)),
                    if (rest > 0)
                      Expanded(
                          flex: rest,
                          child: ColoredBox(
                              color: scheme.surfaceContainerHighest)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Attention extends StatelessWidget {
  final List<DashRow> items;
  final VoidCallback? Function(String?) go;
  const _Attention({required this.items, required this.go});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Card(
        child: ListTile(
          leading: Icon(Icons.check_circle_outline,
              color: _toneColor(context, Tone.success)),
          title: const Text('Nothing needs attention'),
        ),
      );
    }
    final theme = Theme.of(context).textTheme;
    return LayoutBuilder(builder: (context, box) {
      // As many as fit, filling the row on a phone.
      final across = (box.maxWidth / 176).floor().clamp(2, 6);
      final width = ((box.maxWidth - 12 * (across - 1)) / across)
          .clamp(0.0, 220.0);
      return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final i in items)
          SizedBox(
            width: width,
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: go(i.url),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(i.value,
                          style: theme.headlineSmall
                              ?.copyWith(color: _toneColor(context, i.tone))),
                      Text(i.title, style: theme.bodyMedium),
                      if (i.detail != null)
                        Text(i.detail!, style: _muted(context)),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    });
  }
}

class _Tickets extends StatelessWidget {
  final ItflowDashboard data;
  const _Tickets({required this.data});

  @override
  Widget build(BuildContext context) {
    final tickets = data.tickets!;
    final theme = Theme.of(context).textTheme;
    return _DashCardBox(
      title: 'Open and assigned to you',
      note: data.ticketTotal > tickets.length
          ? 'First ${tickets.length} of ${data.ticketTotal}'
          : null,
      empty: tickets.isEmpty ? 'No open tickets assigned to you.' : null,
      children: [
        for (final t in tickets)
          InkWell(
            onTap: () => context.push('/tickets/${t.id}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Tooltip(
                    message: '${t.priority} priority',
                    child: Icon(Icons.circle,
                        size: 10,
                        color: _toneColor(
                            context,
                            switch (t.priority) {
                              'High' => Tone.danger,
                              'Medium' => Tone.warning,
                              'Low' => Tone.info,
                              _ => Tone.neutral,
                            })),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.subject,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodyMedium),
                        Text(
                            [t.ref, t.client, t.activity]
                                .where((s) => s.isNotEmpty)
                                .join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _muted(context)),
                      ],
                    ),
                  ),
                  if (t.slaBreached)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text('SLA',
                          style: theme.labelMedium?.copyWith(
                              color: Theme.of(context).colorScheme.error,
                              fontWeight: FontWeight.w700)),
                    ),
                  const SizedBox(width: 8),
                  Text(t.status, style: theme.labelMedium),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Schedule extends StatelessWidget {
  final List<DashEvent> events;
  final VoidCallback? Function(String?) go;
  const _Schedule(this.events, {required this.go});

  @override
  Widget build(BuildContext context) {
    return _DashCardBox(
      title: 'Your schedule',
      empty: events.isEmpty ? 'Nothing scheduled in the next 7 days.' : null,
      children: [
        for (final (i, e) in events.indexed) ...[
          if (i == 0 || events[i - 1].day != e.day)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(e.day, style: Theme.of(context).textTheme.labelLarge),
            ),
          _RowTile(
            row: DashRow(
              title: e.title,
              detail: [e.time, ?e.detail].join(' · '),
            ),
            onTap: go(e.url),
          ),
        ],
      ],
    );
  }
}

class _TimeWeek extends StatelessWidget {
  final ItflowDashboard data;
  const _TimeWeek({required this.data});

  @override
  Widget build(BuildContext context) {
    final week = data.timeWeek!;
    final none = week.headline == null;
    return _DashCardBox(
      title: 'Your time this week',
      note: week.note,
      headline: week.headline,
      headlineNote: [for (final r in week.rows) r.title].join(' · '),
      empty: none ? 'No time logged on tickets yet this week.' : null,
      padded: [
        if (!none && data.timeChart != null)
          DashBars(
            chart: data.timeChart!,
            format: (v) => '${NumberFormat('0.#').format(v)}h',
            height: 140,
          ),
      ],
    );
  }
}

class _Money extends StatelessWidget {
  final DashRow row;
  final VoidCallback? onTap;
  const _Money({required this.row, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(row.title, style: _muted(context)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(row.value, style: theme.titleLarge),
            ),
            if (row.detail != null)
              Text(row.detail!,
                  style: _muted(context).copyWith(
                      color: row.tone == Tone.neutral
                          ? null
                          : _toneColor(context, row.tone))),
          ],
        ),
      ),
    );
  }
}

class _Aging extends StatelessWidget {
  final List<DashRow> buckets;
  const _Aging(this.buckets);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Greener when it isn't late, redder the later it is.
    final colors = [
      _toneColor(context, Tone.success),
      Colors.amber,
      Colors.orange,
      Colors.deepOrange,
      scheme.error,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: SizedBox(
            height: 10,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, b) in buckets.indexed)
                  if (b.fill > 0)
                    Expanded(
                      flex: (b.fill * 1000).ceil(),
                      child: ColoredBox(color: colors[i % colors.length]),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 20,
          runSpacing: 8,
          children: [
            for (final (i, b) in buckets.indexed)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DashLegend(color: colors[i % colors.length], label: b.title),
                  Text(b.value,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600)),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
