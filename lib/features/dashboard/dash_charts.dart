import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'itflow_dashboard.dart';

/// The colours of a chart's series, first to last.
List<Color> dashColors(BuildContext context) {
  final s = Theme.of(context).colorScheme;
  return [
    s.primary,
    s.tertiary,
    s.secondary,
    s.error,
    s.outline,
    s.primaryContainer,
  ];
}

/// Bars side by side for each label. What is only expected sits on top,
/// lighter.
class DashBars extends StatelessWidget {
  final DashChart chart;
  final double height;
  final String Function(double) format;

  const DashBars(
      {super.key,
      required this.chart,
      required this.format,
      this.height = 180});

  @override
  Widget build(BuildContext context) {
    final colors = dashColors(context);
    final text = Theme.of(context).textTheme.bodySmall!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (chart.series.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 16,
              children: [
                for (final (i, s) in chart.series.indexed)
                  DashLegend(color: colors[i], label: s.name),
              ],
            ),
          ),
        Semantics(
          label: [
            for (final s in chart.series)
              '${s.name}: ${[
                for (final (i, l) in chart.labels.indexed)
                  '$l ${format(s.values.elementAtOrNull(i) ?? 0)}'
              ].join(', ')}'
          ].join('. '),
          child: SizedBox(
            height: height,
            child: CustomPaint(
              painter: _BarsPainter(
                chart: chart,
                colors: colors,
                grid: Theme.of(context).colorScheme.outlineVariant,
                text: text.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
                format: format,
                scaler: MediaQuery.textScalerOf(context),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class DashLegend extends StatelessWidget {
  final Color color;
  final String label;
  const DashLegend({super.key, required this.color, required this.label});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(3)),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      );
}

class _BarsPainter extends CustomPainter {
  final DashChart chart;
  final List<Color> colors;
  final Color grid;
  final TextStyle text;
  final String Function(double) format;
  final TextScaler scaler;

  _BarsPainter({
    required this.chart,
    required this.colors,
    required this.grid,
    required this.text,
    required this.format,
    required this.scaler,
  });

  TextPainter _label(String s) => TextPainter(
      text: TextSpan(text: s, style: text),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1)
    ..layout();

  double _at(List<double>? v, int i) =>
      math.max(0.0, v?.elementAtOrNull(i) ?? 0.0);

  @override
  void paint(Canvas canvas, Size size) {
    final n = chart.labels.length;
    if (n == 0) return;
    var top = 0.0;
    for (final s in chart.series) {
      for (var i = 0; i < n; i++) {
        top = math.max(top, _at(s.values, i) + _at(s.expected, i));
      }
    }
    final max = _label(format(top));
    final labels = [for (final l in chart.labels) _label(l)];
    final foot = labels.first.height + 6;
    final area = Rect.fromLTRB(
        0, max.height + 4, size.width, math.max(0, size.height - foot));
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(area.topLeft, area.topRight, line);
    canvas.drawLine(area.bottomLeft, area.bottomRight, line);
    if (top > 0) max.paint(canvas, Offset.zero);

    final slot = area.width / n;
    final group = math.min(slot * 0.7, 56.0);
    final bar = group / chart.series.length;
    for (var i = 0; i < n; i++) {
      var x = slot * i + (slot - group) / 2;
      for (final (si, s) in chart.series.indexed) {
        final real = top == 0 ? 0.0 : _at(s.values, i) / top * area.height;
        final more = top == 0 ? 0.0 : _at(s.expected, i) / top * area.height;
        final color = colors[si];
        void draw(double from, double height, Color c) {
          if (height <= 0) return;
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTWH(x + 1, area.bottom - from - height,
                  math.max(1, bar - 2), height),
              topLeft: const Radius.circular(3),
              topRight: const Radius.circular(3),
            ),
            Paint()..color = c,
          );
        }

        draw(0, real, color);
        draw(real, more, color.withValues(alpha: 0.35));
        x += bar;
      }
    }

    // Skip labels that would run into each other.
    final widest = labels.map((l) => l.width).reduce(math.max) + 8;
    final every = math.max(1, (widest / slot).ceil());
    for (var i = 0; i < n; i += every) {
      final l = labels[i];
      final x = (slot * i + (slot - l.width) / 2)
          .clamp(0.0, math.max<double>(0, size.width - l.width));
      l.paint(canvas, Offset(x, area.bottom + 6));
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.chart != chart || old.grid != grid || old.scaler != scaler;
}

/// A ring split by share, with the total in the middle.
class DashDonut extends StatelessWidget {
  final List<({String label, double value})> parts;
  final String Function(double) format;
  const DashDonut({super.key, required this.parts, required this.format});

  @override
  Widget build(BuildContext context) {
    final colors = dashColors(context);
    final total = parts.fold(0.0, (t, p) => t + p.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 150,
          child: CustomPaint(
            painter: _DonutPainter([for (final p in parts) p.value], colors),
            child: Center(
              child: SizedBox(
                width: 90,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    children: [
                      Text('Total',
                          style: Theme.of(context).textTheme.bodySmall),
                      Text(format(total),
                          style: Theme.of(context).textTheme.titleSmall),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final (i, p) in parts.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(
                  child: DashLegend(
                      color: colors[i % colors.length], label: p.label),
                ),
                const SizedBox(width: 8),
                Text(format(p.value),
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  _DonutPainter(this.values, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold(0.0, (a, b) => a + b);
    if (total <= 0) return;
    const width = 18.0;
    final side = math.min(size.width, size.height) - width;
    final box = Rect.fromCenter(
        center: size.center(Offset.zero), width: side, height: side);
    var from = -math.pi / 2;
    for (final (i, v) in values.indexed) {
      final sweep = v / total * 2 * math.pi;
      canvas.drawArc(
          box,
          from,
          math.max(0, sweep - (values.length > 1 ? 0.03 : 0)),
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..color = colors[i % colors.length]);
      from += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.values != values || old.colors != colors;
}
