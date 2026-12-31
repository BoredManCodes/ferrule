import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tour_pages.dart';

/// A tour screenshot with the words on it, each pointing at the part it is
/// about. The words are real text, so they stay sharp and screen readers get
/// them. Where they wouldn't fit they go in a list under the picture.
class TourShot extends StatelessWidget {
  final TourPage page;
  const TourShot({super.key, required this.page});

  static const _minWidth = 250.0;
  static const _maxTextScale = 1.15;

  @override
  Widget build(BuildContext context) {
    final bigText =
        MediaQuery.textScalerOf(context).scale(100) > _maxTextScale * 100;
    return LayoutBuilder(builder: (context, box) {
      final aspect = tourImageSize.aspectRatio;
      final width = math.min(420.0, math.min(box.maxWidth, box.maxHeight * aspect));
      if (!bigText && width >= _minWidth) {
        return Center(child: _picture(context, width, bubbles: true));
      }
      final list = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, n) in page.notes.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(child: _Number(i + 1)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(n.text,
                        style: Theme.of(context).textTheme.bodyLarge),
                  ),
                ],
              ),
            ),
        ],
      );
      if (box.maxWidth > box.maxHeight) {
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _picture(context, math.min(width, box.maxWidth * 0.4),
                bubbles: false),
            const SizedBox(width: 24),
            Expanded(child: SingleChildScrollView(child: list)),
          ],
        );
      }
      return SingleChildScrollView(
        child: Column(
          children: [
            _picture(context, math.min(box.maxWidth, 240), bubbles: false),
            const SizedBox(height: 12),
            list,
          ],
        ),
      );
    });
  }

  Widget _picture(BuildContext context, double width, {required bool bubbles}) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final k = width / tourImageSize.width;
    final size = tourImageSize * k;
    final targets = [
      for (final n in page.notes)
        Rect.fromLTRB(n.target.left * k, (n.target.top - page.top) * k,
                n.target.right * k, (n.target.bottom - page.top) * k)
            // Stacked menu rows have no room to spare.
            .inflate(n.side == BubbleSide.right ? 0 : 3)
            .intersect((Offset.zero & size).deflate(2)),
    ];
    return Container(
      width: size.width,
      height: size.height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/tour/${page.image}_${dark ? 'dark' : 'light'}.webp',
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
            ),
          ),
          Positioned.fill(
            child: CustomPaint(
              painter: _Spotlight(
                targets: targets,
                shade: Colors.black.withValues(alpha: dark ? 0.55 : 0.35),
                ring: scheme.primary,
              ),
            ),
          ),
          for (final (i, n) in page.notes.indexed)
            if (bubbles)
              Positioned.fill(
                child: CustomSingleChildLayout(
                  delegate: _BubbleLayout(targets[i], n.side),
                  child: _Bubble(n.text),
                ),
              )
            else
              Positioned(
                left: (targets[i].right - 18).clamp(0, size.width - 24),
                top: (targets[i].top - 8).clamp(0, size.height - 24),
                child: ExcludeSemantics(child: _Number(i + 1)),
              ),
        ],
      ),
    );
  }
}

class _Number extends StatelessWidget {
  final int number;
  const _Number(this.number);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
      child: Text('$number',
          textScaler: TextScaler.noScaling,
          style: TextStyle(
              color: scheme.onPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600)),
    );
  }
}

class _Bubble extends StatelessWidget {
  final String text;
  const _Bubble(this.text);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        // Not the accent colour, or it looks like one of the app's buttons.
        color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text(
          text,
          style: TextStyle(
            color: scheme.onInverseSurface,
            fontSize: 13,
            height: 1.25,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _BubbleLayout extends SingleChildLayoutDelegate {
  final Rect target;
  final BubbleSide side;
  const _BubbleLayout(this.target, this.side);

  static const _gap = 6.0;
  static const _edge = 6.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints box) => BoxConstraints(
        maxWidth: side == BubbleSide.right
            ? box.maxWidth - target.right - _gap - _edge
            // Two fit side by side above neighbouring buttons.
            : target.width < box.maxWidth * 0.3
                ? box.maxWidth * 0.46
                : box.maxWidth * 0.75,
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final (x, y) = switch (side) {
      BubbleSide.above => (
          target.center.dx - child.width / 2,
          target.top - _gap - child.height
        ),
      BubbleSide.below => (
          target.center.dx - child.width / 2,
          target.bottom + _gap
        ),
      BubbleSide.right => (
          target.right + _gap,
          target.center.dy - child.height / 2
        ),
    };
    return Offset(
      x.clamp(_edge, math.max(_edge, size.width - child.width - _edge)),
      y.clamp(_edge, math.max(_edge, size.height - child.height - _edge)),
    );
  }

  @override
  bool shouldRelayout(_BubbleLayout old) =>
      old.target != target || old.side != side;
}

/// Dims everything but the parts being talked about.
class _Spotlight extends CustomPainter {
  final List<Rect> targets;
  final Color shade;
  final Color ring;
  const _Spotlight(
      {required this.targets, required this.shade, required this.ring});

  @override
  void paint(Canvas canvas, Size size) {
    final holes = [
      for (final t in targets)
        RRect.fromRectAndRadius(t, const Radius.circular(8)),
    ];
    final path = Path()..addRect(Offset.zero & size);
    final cut = Path();
    for (final h in holes) {
      cut.addRRect(h);
    }
    canvas.drawPath(Path.combine(PathOperation.difference, path, cut),
        Paint()..color = shade);
    final line = Paint()
      ..color = ring
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    for (final h in holes) {
      canvas.drawRRect(h, line);
    }
  }

  @override
  bool shouldRepaint(_Spotlight old) =>
      old.shade != shade || old.ring != ring || old.targets != targets;
}
