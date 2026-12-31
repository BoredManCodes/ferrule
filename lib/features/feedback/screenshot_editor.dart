import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'feedback.dart';

/// A line drawn on the screenshot. Points run from 0 to 1 across and down
/// the picture, and [width] is a share of its longest side.
class Stroke {
  final Color color;
  final double width;
  final List<Offset> points;
  Stroke(this.color, this.width, this.points);
}

void paintStrokes(Canvas canvas, Size size, List<Stroke> strokes) {
  for (final s in strokes) {
    final paint = Paint()
      ..color = s.color
      ..strokeWidth = s.width * size.longestSide
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    Offset at(Offset p) => Offset(p.dx * size.width, p.dy * size.height);
    final path = Path()..moveTo(at(s.points.first).dx, at(s.points.first).dy);
    // A tap is a dot.
    if (s.points.length == 1) {
      path.lineTo(at(s.points.first).dx + 0.1, at(s.points.first).dy);
    }
    for (final p in s.points.skip(1)) {
      path.lineTo(at(p).dx, at(p).dy);
    }
    canvas.drawPath(path, paint);
  }
}

/// The picture with the drawing burned in, as a PNG the server will take.
/// What was covered isn't in it.
Future<Uint8List?> flatten(ui.Image image, List<Stroke> strokes) async {
  for (final scale in const [1.0, 0.7, 0.5, 0.35]) {
    final w = (image.width * scale).round(), h = (image.height * scale).round();
    final size = Size(w.toDouble(), h.toDouble());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    paintImage(
        canvas: canvas,
        rect: Offset.zero & size,
        image: image,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium);
    paintStrokes(canvas, size, strokes);
    final picture = recorder.endRecording();
    final out = await picture.toImage(w, h);
    final data = await out.toByteData(format: ui.ImageByteFormat.png);
    picture.dispose();
    out.dispose();
    if (data != null && data.lengthInBytes <= maxScreenshotBytes) {
      return data.buffer.asUint8List();
    }
  }
  return null;
}

class _StrokePainter extends CustomPainter {
  final List<Stroke> strokes;
  _StrokePainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    paintStrokes(canvas, size, strokes);
  }

  @override
  bool shouldRepaint(_StrokePainter old) => true;
}

/// The screenshot with its drawing, as big as fits.
class MarkedScreenshot extends StatelessWidget {
  final ui.Image image;
  final List<Stroke> strokes;
  const MarkedScreenshot(
      {super.key, required this.image, required this.strokes});

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: image.width / image.height,
        child: CustomPaint(
          foregroundPainter: _StrokePainter(strokes),
          child: RawImage(image: image, fit: BoxFit.fill),
        ),
      );
}

enum _Pen {
  red('Red', Colors.red, 0.005),
  yellow('Yellow', Colors.amber, 0.005),
  cover('Cover', Colors.black, 0.03);

  const _Pen(this.label, this.color, this.width);
  final String label;
  final Color color;
  final double width;
}

/// Full screen drawing. Gives back the strokes, or null when cancelled.
class ScreenshotEditor extends StatefulWidget {
  final ui.Image image;
  final List<Stroke> strokes;
  const ScreenshotEditor(
      {super.key, required this.image, required this.strokes});

  @override
  State<ScreenshotEditor> createState() => _ScreenshotEditorState();
}

class _ScreenshotEditorState extends State<ScreenshotEditor> {
  late final List<Stroke> _strokes = [...widget.strokes];
  _Pen _pen = _Pen.red;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Draw'),
        actions: [
          IconButton(
            tooltip: 'Undo',
            icon: const Icon(Icons.undo),
            onPressed: _strokes.isEmpty
                ? null
                : () => setState(() => _strokes.removeLast()),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _strokes),
            child: const Text('Done'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: widget.image.width / widget.image.height,
                    child: LayoutBuilder(builder: (context, box) {
                      Offset at(Offset p) => Offset(
                          p.dx / box.maxWidth, p.dy / box.maxHeight);
                      return GestureDetector(
                        key: const Key('draw-area'),
                        onPanDown: (d) => setState(() => _strokes.add(Stroke(
                            _pen.color, _pen.width, [at(d.localPosition)]))),
                        onPanUpdate: (d) => setState(() =>
                            _strokes.last.points.add(at(d.localPosition))),
                        child: MarkedScreenshot(
                            image: widget.image, strokes: _strokes),
                      );
                    }),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final p in _Pen.values)
                    ChoiceChip(
                      avatar: Icon(Icons.circle, color: p.color),
                      label: Text(p.label),
                      selected: _pen == p,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _pen = p),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
