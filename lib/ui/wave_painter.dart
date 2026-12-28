import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../player/visualizer_settings.dart';
import 'audio_levels_animation.dart';

/// Colors from left to right, null for palettes that depend on the theme.
List<Color>? _spread(WavePalette palette) => switch (palette) {
  WavePalette.rainbow => const [
    Color(0xFFFF4D6D),
    Color(0xFFFF9F1C),
    Color(0xFFFFE04A),
    Color(0xFF3DDC84),
    Color(0xFF38BDF8),
    Color(0xFFA78BFA),
  ],
  WavePalette.sunset => const [
    Color(0xFFFFC857),
    Color(0xFFFF7A59),
    Color(0xFFE9438E),
    Color(0xFF9B5DE5),
  ],
  WavePalette.ocean => const [
    Color(0xFF64F4D0),
    Color(0xFF22B8E6),
    Color(0xFF4F7CFF),
  ],
  WavePalette.aurora => const [
    Color(0xFF5CF29A),
    Color(0xFF2DD4BF),
    Color(0xFF7C8CFF),
    Color(0xFFD46BFF),
  ],
  WavePalette.neon => const [
    Color(0xFF00F5FF),
    Color(0xFFFF2BD6),
    Color(0xFFF9FF3D),
  ],
  WavePalette.candy => const [
    Color(0xFFFF9AC9),
    Color(0xFFC6A5FF),
    Color(0xFF8FD8FF),
    Color(0xFFA8F5C8),
  ],
  WavePalette.fire => const [
    Color(0xFFFF3D3D),
    Color(0xFFFF8A00),
    Color(0xFFFFE04A),
  ],
  WavePalette.level || WavePalette.theme => null,
};

/// Colors to show for [palette] in a picker.
List<Color> paletteColors(WavePalette palette, Color themeColor) =>
    _spread(palette) ??
    (palette == WavePalette.level
        ? [themeColor, _high, _peak]
        : [themeColor, themeColor]);

const _high = Color(0xFFFFB300);
const _peak = Color(0xFFFF3D3D);

/// Draws the levels in one of the [WaveStyle]s. The height always follows the
/// music, bass on the left and treble on the right. On top of that every style
/// moves in its own way, driven by [SmoothedLevels.time].
class WavePainter extends CustomPainter {
  WavePainter({
    required this.levels,
    required this.style,
    required this.palette,
    required this.themeColor,
    this.scale = 1,
  }) : super(repaint: levels);

  final SmoothedLevels levels;
  final WaveStyle style;
  final WavePalette palette;
  final Color themeColor;

  /// Below 1 draws the shape as if there was more room, for small previews.
  final double scale;

  static const _stroke = 2.0;

  /// Styles that grow up from the bottom, the others from the middle.
  bool get _fromBottom => switch (style) {
    WaveStyle.bars ||
    WaveStyle.pixels ||
    WaveStyle.reflection ||
    WaveStyle.towers ||
    WaveStyle.cascade ||
    WaveStyle.chevrons => true,
    _ => false,
  };

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.scale(scale);
    final area = size / scale;
    final shader = _shader(area);
    final fill = Paint()..shader = shader;
    final line = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    // Styles that slide are cut off at the edges.
    canvas.clipRect(Offset.zero & area);
    switch (style) {
      case WaveStyle.bars:
        _bars(canvas, area, fill);
      case WaveStyle.needles:
        _needles(canvas, area, line);
      case WaveStyle.pixels:
        _pixels(canvas, area, fill);
      case WaveStyle.mosaic:
        _mosaic(canvas, area, fill);
      case WaveStyle.capsules:
        _capsules(canvas, area, fill);
      case WaveStyle.reflection:
        _reflection(canvas, area, shader);
      case WaveStyle.towers:
        _towers(canvas, area, fill);
      case WaveStyle.cascade:
        _cascade(canvas, area, shader);
      case WaveStyle.halftone:
        _halftone(canvas, area, line);
      case WaveStyle.chevrons:
        _chevrons(canvas, area, line);
      case WaveStyle.crystals:
        _crystals(canvas, area, fill);
      case WaveStyle.helix:
        _helix(canvas, area, shader);
    }
  }

  ui.Shader _shader(Size size) {
    if (palette == WavePalette.level) {
      // Colors belong to a height: only what gets loud reaches yellow and red.
      return ui.Gradient.linear(
        Offset(0, _fromBottom ? size.height : size.height / 2),
        Offset.zero,
        [themeColor, themeColor, _high, _peak],
        const [0, 0.5, 0.72, 0.92],
        // The lower half of centered shapes looks like the upper one.
        TileMode.mirror,
      );
    }
    final colors = paletteColors(palette, themeColor);
    return ui.Gradient.linear(Offset.zero, Offset(size.width, 0), colors, [
      for (var i = 0; i < colors.length; i++) i / (colors.length - 1),
    ]);
  }

  /// How many shapes of about [spacing] pixels fit.
  static int _count(Size size, double spacing) =>
      max(3, (size.width / spacing).round());

  double get time => levels.time;

  /// Level at [x] from 0 to 1, never completely flat.
  double _level(double x) => max(0.04, levels.at(x));

  /// Fixed pseudo random factor so neighbouring shapes differ in height.
  static double _uneven(int index) => 0.6 + 0.4 * ((index * 37 % 11) / 10);

  void _baseline(Canvas canvas, Size size, Paint line) {
    final y = size.height / 2;
    canvas.drawRect(
      Rect.fromLTWH(0, y - 0.5, size.width, 1),
      Paint()..shader = line.shader,
    );
  }

  void _bars(Canvas canvas, Size size, Paint fill) {
    // One bar per measured band, unless there is no room for them.
    final bands = levels.values.isEmpty ? 24 : levels.values.length;
    final count = min(bands, _count(size, 9));
    final slot = size.width / count;
    final width = slot * 0.7;
    final radius = Radius.circular(min(4, width / 2));
    for (var i = 0; i < count; i++) {
      final level = levels.at(i / (count - 1));
      final height = max(3.0, level * size.height);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(
            i * slot + (slot - width) / 2,
            size.height - height,
            width,
            height,
          ),
          topLeft: radius,
          topRight: radius,
        ),
        fill,
      );
    }
  }

  /// Gusts run through the needles from left to right.
  void _needles(Canvas canvas, Size size, Paint line) {
    _baseline(canvas, size, line);
    final count = _count(size, 9);
    final slot = size.width / count;
    final middle = size.height / 2;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) * slot;
      final gust = 0.8 + 0.2 * sin(i * 0.35 - time * 5);
      final reach =
          _level((i + 0.5) / count) * _uneven(i) * gust * (middle - _stroke);
      path
        ..moveTo(x, middle - reach)
        ..lineTo(x, middle + reach);
    }
    canvas.drawPath(path, line);
  }

  /// Stacks with a loose pixel on top that stays up and then falls down.
  void _pixels(Canvas canvas, Size size, Paint fill) {
    final count = _count(size, 9);
    final cell = size.width / count;
    final rows = max(1, size.height ~/ cell);
    final side = cell * 0.72;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) / count;
      final lit = max(1, (_level(x) * _uneven(i) * rows).round());
      final peak = (levels.peakAt(x) * _uneven(i) * rows).round();
      for (var row = 0; row < max(lit, peak); row++) {
        if (row >= lit && row < peak - 1) continue;
        path.addRect(
          Rect.fromLTWH(
            i * cell + (cell - side) / 2,
            size.height - (row + 1) * cell + (cell - side) / 2,
            side,
            side,
          ),
        );
      }
    }
    canvas.drawPath(path, fill);
  }

  /// Tiles stream from the middle to the tips.
  void _mosaic(Canvas canvas, Size size, Paint fill) {
    const thickness = 3.0;
    const step = 5.0;
    final count = _count(size, 16);
    final slot = size.width / count;
    final middle = size.height / 2;
    final shift = time * 2.5 % 1 * step;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) * slot;
      final reach = max(step, _level((i + 0.5) / count) * _uneven(i) * middle);
      for (var start = shift - step; start < reach; start += step) {
        // Tiles appear in the middle and vanish at the tips bit by bit.
        final offset = max(1.0, start);
        final height = min(reach, start + thickness) - offset;
        if (height <= 0) continue;
        // Gets narrower towards the tips.
        final width = slot * 0.85 * (1 - offset / reach * 0.8);
        path
          ..addRect(
            Rect.fromLTWH(
              x - width / 2,
              middle - offset - height,
              width,
              height,
            ),
          )
          ..addRect(
            Rect.fromLTWH(x - width / 2, middle + offset, width, height),
          );
      }
    }
    canvas.drawPath(path, fill);
  }

  /// The colors of the wave, see-through by [opacity].
  static Paint _faded(ui.Shader shader, double opacity) => Paint()
    ..shader = shader
    ..color = Colors.black.withValues(alpha: opacity);

  /// Light and shadow on top of any color.
  static Paint _tint(Color color, double opacity) =>
      Paint()..color = color.withValues(alpha: opacity);

  /// Thick pills with a cap on both ends that floats away on every beat.
  void _capsules(Canvas canvas, Size size, Paint fill) {
    const cap = 3.0;
    const gap = 2.0;
    final count = _count(size, 13);
    final slot = size.width / count;
    final width = slot * 0.58;
    final middle = size.height / 2;
    final room = middle - cap - gap;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) / count;
      final left = i * slot + (slot - width) / 2;
      final gust = 0.85 + 0.15 * sin(i * 0.5 - time * 4);
      final reach = max(width / 2, _level(x) * _uneven(i) * gust * room);
      final peak = max(reach, levels.peakAt(x) * _uneven(i) * room) + gap;
      path
        ..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, middle - reach, width, reach * 2),
            Radius.circular(width / 2),
          ),
        )
        ..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, middle - peak - cap, width, cap),
            const Radius.circular(cap / 2),
          ),
        )
        ..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, middle + peak, width, cap),
            const Radius.circular(cap / 2),
          ),
        );
    }
    canvas.drawPath(path, fill);
  }

  /// Bars at the shore, the water below mirrors them in wobbling stripes.
  void _reflection(Canvas canvas, Size size, ui.Shader shader) {
    const stripe = 2.0;
    const step = 3.5;
    final count = _count(size, 12);
    final slot = size.width / count;
    final width = slot * 0.68;
    final shore = size.height * 0.68;
    final depth = size.height - shore;
    final radius = Radius.circular(min(4, width / 2));
    final heights = [
      for (var i = 0; i < count; i++)
        max(3.0, _level((i + 0.5) / count) * shore),
    ];
    final bars = Path();
    for (var i = 0; i < count; i++) {
      bars.addRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(
            i * slot + (slot - width) / 2,
            shore - heights[i],
            width,
            heights[i],
          ),
          topLeft: radius,
          topRight: radius,
        ),
      );
    }
    canvas.drawPath(bars, _faded(shader, 1));
    for (var down = 2.0; down + stripe <= depth; down += step) {
      final wobble = sin(time * 4 - down * 0.45) * (0.8 + down * 0.09);
      final stripes = Path();
      for (var i = 0; i < count; i++) {
        if (heights[i] / shore * depth < down) continue;
        stripes.addRect(
          Rect.fromLTWH(
            i * slot + (slot - width) / 2 + wobble,
            shore + down,
            width,
            stripe,
          ),
        );
      }
      canvas.drawPath(stripes, _faded(shader, 0.65 - 0.5 * down / depth));
    }
  }

  /// Solid blocks, lit from above.
  void _towers(Canvas canvas, Size size, Paint fill) {
    final count = _count(size, 20);
    final slot = size.width / count;
    final width = slot * 0.6;
    final depth = slot * 0.28;
    final rise = depth * 0.7;
    final bottom = size.height;
    final blocks = Path();
    final tops = Path();
    final sides = Path();
    for (var i = 0; i < count; i++) {
      final left = i * slot + (slot - width - depth) / 2;
      final right = left + width;
      final top =
          bottom - max(2.0, _level((i + 0.5) / count) * (bottom - rise));
      blocks.addPolygon([
        Offset(left, bottom),
        Offset(left, top),
        Offset(left + depth, top - rise),
        Offset(right + depth, top - rise),
        Offset(right + depth, bottom - rise),
        Offset(right, bottom),
      ], true);
      tops.addPolygon([
        Offset(left, top),
        Offset(left + depth, top - rise),
        Offset(right + depth, top - rise),
        Offset(right, top),
      ], true);
      sides.addPolygon([
        Offset(right, top),
        Offset(right + depth, top - rise),
        Offset(right + depth, bottom - rise),
        Offset(right, bottom),
      ], true);
    }
    canvas
      ..drawPath(blocks, fill)
      ..drawPath(tops, _tint(Colors.white, 0.45))
      ..drawPath(sides, _tint(Colors.black, 0.45));
  }

  /// The front row shows the music now, the rows behind it what was before, so
  /// every beat rolls away to the back.
  void _cascade(Canvas canvas, Size size, ui.Shader shader) {
    const rows = 5;
    final count = _count(size, 14);
    final slot = size.width / count;
    final gap = size.height * 0.07;
    final reach = size.height - gap * (rows - 1);
    for (var row = rows - 1; row >= 0; row--) {
      final past = levels.before(row * 0.08);
      // Bars further away are narrower.
      final width = slot * (0.66 - row * 0.07);
      final left = (slot - width) / 2;
      final base = size.height - row * gap;
      final path = Path();
      for (var i = 0; i < count; i++) {
        final level = SmoothedLevels.blend(past, (i + 0.5) / count);
        final height = max(2.0, level * reach);
        path.addRect(
          Rect.fromLTWH(left + i * slot, base - height, width, height),
        );
      }
      canvas.drawPath(path, _faded(shader, row == 0 ? 1 : 0.5 - row * 0.09));
    }
  }

  /// Printed dots that shrink away from the middle, a shimmer runs through.
  void _halftone(Canvas canvas, Size size, Paint line) {
    const sizes = 8;
    final count = _count(size, 7);
    final cell = size.width / count;
    final middle = size.height / 2;
    // Dots of about the same size are drawn together.
    final dots = List.generate(sizes, (_) => <Offset>[]);
    for (var i = 0; i < count; i++) {
      final shimmer = 0.85 + 0.15 * sin(i * 0.35 - time * 4);
      final level = _level((i + 0.5) / count) * shimmer;
      // Every other column is moved by half a dot.
      for (
        var away = i.isEven ? 0.0 : cell / 2;
        away + cell / 2 <= middle;
        away += cell
      ) {
        final least = away < cell ? 0.25 : 0.0;
        final full = ((level - away / middle) * 2.5).clamp(least, 1.0);
        final index = (full * sizes).ceil() - 1;
        if (index < 0) break;
        final x = (i + 0.5) * cell;
        dots[index].add(Offset(x, middle - away));
        if (away > 0) dots[index].add(Offset(x, middle + away));
      }
    }
    for (var index = 0; index < sizes; index++) {
      if (dots[index].isEmpty) continue;
      line.strokeWidth = cell * 0.95 * (index + 1) / sizes;
      canvas.drawPoints(ui.PointMode.points, dots[index], line);
    }
  }

  /// Arrows climb up and shrink away at the top of the level.
  void _chevrons(Canvas canvas, Size size, Paint line) {
    const step = 8.0;
    final count = _count(size, 20);
    final slot = size.width / count;
    final arm = slot * 0.36;
    final rise = arm * 0.7;
    final bottom = size.height - _stroke;
    final room = bottom - rise - _stroke;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) * slot;
      final reach = max(step * 1.5, _level((i + 0.5) / count) * room);
      final shift = (time * 2 + (i.isEven ? 0 : 0.5)) % 1 * step;
      for (var up = shift - step; up < reach; up += step) {
        final grown = min(1.0, (reach - up) / step);
        final foot = bottom - up;
        path
          ..moveTo(x - arm * grown, foot)
          ..lineTo(x, foot - rise * grown)
          ..lineTo(x + arm * grown, foot);
      }
    }
    canvas.drawPath(path, line..strokeWidth = 2.5);
  }

  /// Cut gems that turn from side to side and catch the light.
  void _crystals(Canvas canvas, Size size, Paint fill) {
    final count = _count(size, 20);
    final slot = size.width / count;
    final half = slot * 0.42;
    final middle = size.height / 2;
    final gems = Path();
    final light = Path();
    final shadow = Path();
    final darkest = Path();
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) * slot;
      final reach = max(
        half * 0.8,
        _level((i + 0.5) / count) * _uneven(i) * (middle - 1),
      );
      final top = Offset(x, middle - reach);
      final bottom = Offset(x, middle + reach);
      final left = Offset(x - half, middle);
      final right = Offset(x + half, middle);
      // The edge that points at the viewer.
      final front = Offset(
        x + half * 0.7 * sin(time * 2 - i * 0.6),
        middle + min(reach * 0.3, half * 0.5),
      );
      gems.addPolygon([top, right, bottom, left], true);
      light.addPolygon([top, front, left], true);
      shadow.addPolygon([right, bottom, left, front], true);
      darkest.addPolygon([right, bottom, front], true);
    }
    canvas
      ..drawPath(gems, fill)
      ..drawPath(light, _tint(Colors.white, 0.4))
      ..drawPath(shadow, _tint(Colors.black, 0.25))
      ..drawPath(darkest, _tint(Colors.black, 0.25));
  }

  /// Two strands of beads that twist around each other like DNA.
  void _helix(Canvas canvas, Size size, ui.Shader shader) {
    const bead = 3.6;
    final count = _count(size, 10);
    final slot = size.width / count;
    final middle = size.height / 2;
    final rungs = Path();
    final back = Path();
    final front = Path();
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) * slot;
      final reach = _level((i + 0.5) / count) * (middle - bead);
      final angle = i * 0.4 - time * 2.5;
      final y = sin(angle) * reach;
      final near = cos(angle);
      rungs.addRect(
        Rect.fromLTRB(x - 0.75, middle - y.abs(), x + 0.75, middle + y.abs()),
      );
      for (final side in const [1, -1]) {
        // Beads that are closer look bigger.
        (side * near >= 0 ? front : back).addOval(
          Rect.fromCircle(
            center: Offset(x, middle + side * y),
            radius: bead * (0.75 + 0.25 * side * near),
          ),
        );
      }
    }
    canvas
      ..drawPath(rungs, _faded(shader, 0.35))
      ..drawPath(back, _faded(shader, 0.6))
      ..drawPath(front, _faded(shader, 1));
  }

  @override
  bool shouldRepaint(WavePainter old) =>
      old.levels != levels ||
      old.style != style ||
      old.palette != palette ||
      old.themeColor != themeColor ||
      old.scale != scale;
}
