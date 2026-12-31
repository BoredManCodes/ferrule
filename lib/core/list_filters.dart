import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// One thing a list can be narrowed by. The choices offered are whatever
/// values the loaded rows have.
class ListFilter<T> {
  final String label;
  final Iterable<String?> Function(T row) valuesOf;

  /// Choices in this order come first; the rest follow by name.
  final List<String> order;

  const ListFilter(this.label, this.valuesOf, {this.order = const []});

  List<String> choices(Iterable<T> rows) {
    final all = <String>{
      for (final r in rows)
        for (final v in valuesOf(r))
          if (v != null && v.trim().isNotEmpty) v.trim(),
    };
    final rest = all.difference(order.toSet()).toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [...order.where(all.contains), ...rest];
  }
}

/// The values picked for each filter, by its label.
typedef FilterPicks = Map<String, Set<String>>;

/// Any picked value of a filter will do, but every filter has to match.
bool passesFilters<T>(T row, List<ListFilter<T>> filters, FilterPicks picks) {
  for (final f in filters) {
    final want = picks[f.label];
    if (want == null || want.isEmpty) continue;
    if (!f.valuesOf(row).any((v) => v != null && want.contains(v.trim()))) {
      return false;
    }
  }
  return true;
}

/// Filters asked for by the link that opened the screen, such as
/// /invoices?Status=Overdue.
FilterPicks filterPicksFromRoute(BuildContext context) {
  try {
    return {
      for (final e in GoRouterState.of(context).uri.queryParametersAll.entries)
        if (e.key != 'client') e.key: e.value.toSet(),
    };
  } catch (_) {
    return {}; // Not opened by the router.
  }
}

/// Where a date falls, for lists of things that run out.
Iterable<String?> expiryValues(DateTime? date) {
  if (date == null) return const ['No date'];
  final days = date.difference(DateUtils.dateOnly(DateTime.now())).inDays;
  if (days < 0) return const ['Expired'];
  return [
    if (days <= 30) 'Within 30 days',
    if (days <= 90) 'Within 90 days',
    if (days > 90) 'Later',
  ];
}

const expiryOrder = [
  'Expired',
  'Within 30 days',
  'Within 90 days',
  'Later',
  'No date',
];

/// The search box at the top of a list, with a filter button beside it and
/// the filters in use underneath.
class SearchFilterBar<T> extends StatelessWidget {
  final String hint;
  final ValueChanged<String> onSearch;
  final List<ListFilter<T>> filters;
  final List<T> rows;
  final FilterPicks picks;
  final ValueChanged<FilterPicks> onPicks;

  const SearchFilterBar({
    super.key,
    required this.hint,
    required this.onSearch,
    required this.filters,
    required this.rows,
    required this.picks,
    required this.onPicks,
  });

  void _set(String label, String value, bool on) {
    final next = {
      for (final e in picks.entries) e.key: {...e.value}
    };
    final values = next.putIfAbsent(label, () => {});
    on ? values.add(value) : values.remove(value);
    if (values.isEmpty) next.remove(label);
    onPicks(next);
  }

  @override
  Widget build(BuildContext context) {
    final usable = filters.where((f) => f.choices(rows).length > 1).toList();
    final inUse = [
      for (final f in filters)
        for (final v in picks[f.label] ?? const <String>{}) (f.label, v),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: hint,
                  ),
                  onChanged: (v) => onSearch(v.toLowerCase()),
                ),
              ),
              if (usable.isNotEmpty || inUse.isNotEmpty) ...[
                const SizedBox(width: 8),
                Badge(
                  isLabelVisible: inUse.isNotEmpty,
                  label: Text('${inUse.length}'),
                  child: IconButton.filledTonal(
                    tooltip: 'Filter',
                    icon: const Icon(Icons.filter_list),
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      builder: (_) => _FilterSheet<T>(
                        filters: usable,
                        rows: rows,
                        picks: picks,
                        onPicks: onPicks,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (inUse.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final (label, value) in inUse)
                    InputChip(
                      label: Text(value),
                      onDeleted: () => _set(label, value, false),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _FilterSheet<T> extends StatefulWidget {
  final List<ListFilter<T>> filters;
  final List<T> rows;
  final FilterPicks picks;
  final ValueChanged<FilterPicks> onPicks;

  const _FilterSheet({
    required this.filters,
    required this.rows,
    required this.picks,
    required this.onPicks,
  });

  @override
  State<_FilterSheet<T>> createState() => _FilterSheetState<T>();
}

class _FilterSheetState<T> extends State<_FilterSheet<T>> {
  /// Longer lists, clients mostly, get a search box and show this many.
  static const _most = 12;

  late final FilterPicks _picks = {
    for (final e in widget.picks.entries) e.key: {...e.value}
  };
  final _find = <String, String>{};

  void _changed() {
    setState(() {});
    widget.onPicks({
      for (final e in _picks.entries)
        if (e.value.isNotEmpty) e.key: {...e.value}
    });
  }

  Widget _group(ListFilter<T> f) {
    final all = f.choices(widget.rows);
    final picked = _picks.putIfAbsent(f.label, () => {});
    final find = _find[f.label] ?? '';
    final shown = all.length <= _most
        ? all
        : [
            ...picked,
            ...all
                .where((v) =>
                    !picked.contains(v) && v.toLowerCase().contains(find))
                .take(_most),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Text(f.label, style: Theme.of(context).textTheme.titleSmall),
        ),
        if (all.length > _most)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search),
                hintText: 'Find in ${all.length}…',
              ),
              onChanged: (v) =>
                  setState(() => _find[f.label] = v.toLowerCase()),
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final v in shown)
              FilterChip(
                label: Text(v),
                selected: picked.contains(v),
                onSelected: (on) {
                  on ? picked.add(v) : picked.remove(v);
                  _changed();
                },
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.75),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final f in widget.filters) _group(f)],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () {
                        for (final v in _picks.values) {
                          v.clear();
                        }
                        _changed();
                      },
                      child: const Text('Clear'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Done'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
