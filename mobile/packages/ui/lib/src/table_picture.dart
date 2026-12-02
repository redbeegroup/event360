import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'seat_layout.dart';

/// Pixels per layout unit that fit a table of [places] places, with its place discs, into a square of [size].
double tablePictureScale(TableShape shape, int places, double size) {
  final offsets = tablePlaceOffsets(shape, places);
  final body = _body(shape, places, offsets);
  var half = math.max(body.width, body.height) / 2;
  for (final o in offsets) {
    half = math.max(half, math.max(o.dx.abs(), o.dy.abs()) + kSeatRadius + 3);
  }
  return size / 2 / half;
}

Size _body(TableShape shape, int places, List<Offset> offsets) {
  if (shape == TableShape.round) {
    var r = 0.0;
    for (final o in offsets) {
      r = math.max(r, o.distance);
    }
    final double d = 2 * math.max(r - kTablePlaceGap, 8.0);
    return Size(d, d);
  }
  return Size((places + 1) ~/ 2 * kSeatSpacing, kSeatSpacing);
}

/// One table drawn with its places, as the seat map draws it: the outline, and a disc per place painted with
/// [placeColors] (index = place number − 1; a place past the end of the list is grey). [highlight] is a place number to ring.
/// [label] (the table name) is written in the middle.
class TablePicture extends StatelessWidget {
  const TablePicture({super.key, required this.shape, required this.places, required this.placeColors, this.label, this.highlight, this.size = 240});

  final TableShape shape;
  final int places;
  final List<Color> placeColors;
  final String? label;
  final int? highlight;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _TablePainter(shape, places, placeColors, highlight, ink, label, Theme.of(context).textTheme.labelMedium),
      ),
    );
  }
}

class _TablePainter extends CustomPainter {
  _TablePainter(this.shape, this.places, this.colors, this.highlight, this.ink, this.label, this.labelStyle);
  final TableShape shape;
  final int places;
  final List<Color> colors;
  final int? highlight;
  final Color ink;
  final String? label;
  final TextStyle? labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = tablePictureScale(shape, places, size.shortestSide);
    final centre = size.center(Offset.zero);
    final offsets = tablePlaceOffsets(shape, places);
    final body = _body(shape, places, offsets);
    final fill = Paint()..color = ink.withValues(alpha: 0.08);
    final edge = Paint()
      ..color = ink.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    if (shape == TableShape.round) {
      canvas.drawCircle(centre, body.width / 2 * scale, fill);
      canvas.drawCircle(centre, body.width / 2 * scale, edge);
    } else {
      final r = RRect.fromRectAndRadius(Rect.fromCenter(center: centre, width: body.width * scale, height: body.height * scale), Radius.circular(4 * scale));
      canvas.drawRRect(r, fill);
      canvas.drawRRect(r, edge);
    }
    final ring = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (var i = 0; i < offsets.length; i++) {
      final p = centre + offsets[i] * scale;
      canvas.drawCircle(p, kSeatRadius * scale, Paint()..color = i < colors.length ? colors[i] : ink.withValues(alpha: 0.25));
      if (highlight == i + 1) canvas.drawCircle(p, (kSeatRadius + 2.5) * scale, ring);
    }
    if (label != null && label!.isNotEmpty) {
      final tp = TextPainter(text: TextSpan(text: label, style: (labelStyle ?? const TextStyle(fontSize: 12)).copyWith(color: ink)), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')
        ..layout(maxWidth: body.width * scale);
      tp.paint(canvas, centre - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_TablePainter o) =>
      o.shape != shape || o.places != places || o.highlight != highlight || o.ink != ink || o.label != label || o.colors.length != colors.length || !_same(o.colors);

  bool _same(List<Color> other) {
    for (var i = 0; i < colors.length; i++) {
      if (other[i] != colors[i]) return true;
    }
    return false;
  }
}
