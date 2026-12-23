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

/// Draws the levels in one of the [WaveStyle]s. Every shape keeps its place,
/// only its height follows the music: bass on the left, treble on the right.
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
    WaveStyle.spikes ||
    WaveStyle.skyline ||
    WaveStyle.ripples ||
    WaveStyle.pixels => true,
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
    switch (style) {
      case WaveStyle.bars:
        _bars(canvas, area, fill);
      case WaveStyle.pulse:
        _baseline(canvas, area, line);
        canvas.drawPath(_lobes(area, _odd(area, 44)), line);
      case WaveStyle.spikes:
        _spikes(canvas, area, fill);
      case WaveStyle.echo:
        _baseline(canvas, area, line);
        final count = _odd(area, 26);
        canvas
          ..drawPath(_lobes(area, count), line)
          ..drawPath(_lobes(area, count, height: -0.3), line);
      case WaveStyle.thorns:
        _thorns(canvas, area, fill);
      case WaveStyle.harmonic:
        _baseline(canvas, area, line);
        final count = _odd(area, 90) + 1;
        for (final height in const [0.2, 0.4, 0.6, 0.8, 1.0]) {
          canvas.drawPath(_lobes(area, count, height: height), line);
        }
      case WaveStyle.skyline:
        _skyline(canvas, area, fill);
      case WaveStyle.ripples:
        _ripples(canvas, area, line);
      case WaveStyle.lava:
        final count = _count(area, 48);
        canvas.drawPath(
          _envelope(area, count, 1)
            ..addPath(_envelope(area, count, -1, reversed: true), Offset.zero),
          fill,
        );
      case WaveStyle.needles:
        _needles(canvas, area, line);
      case WaveStyle.buzz:
        _baseline(canvas, area, line);
        canvas.drawPath(_lobes(area, _odd(area, 8), uneven: true), line);
      case WaveStyle.strings:
        final count = _count(area, 70);
        for (var i = -4; i <= 4; i++) {
          canvas.drawPath(_envelope(area, count, i / 4, open: true), line);
        }
      case WaveStyle.tides:
        _tides(canvas, area, fill, line);
      case WaveStyle.petals:
        _petals(canvas, area, fill);
      case WaveStyle.pixels:
        _pixels(canvas, area, fill);
      case WaveStyle.mosaic:
        _mosaic(canvas, area, fill);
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

  /// Odd counts make waves start and end in the same direction.
  static int _odd(Size size, double spacing) => _count(size, spacing) | 1;

  /// Level of shape [index] out of [count], never completely flat.
  double _level(int index, int count) =>
      max(0.04, levels.at((index + 0.5) / count));

  /// Fixed pseudo random factor so neighbouring shapes differ in height.
  static double _uneven(int index) => 0.6 + 0.4 * ((index * 37 % 11) / 10);

  void _baseline(Canvas canvas, Size size, Paint line) {
    final y = size.height / 2;
    canvas.drawRect(
      Rect.fromLTWH(0, y - 0.5, size.width, 1),
      Paint()..shader = line.shader,
    );
  }

  /// One line that swings up and down, a half wave per shape.
  Path _lobes(Size size, int count, {double height = 1, bool uneven = false}) {
    final middle = size.height / 2;
    final reach = (middle - _stroke) * height;
    final slot = size.width / count;
    final path = Path()..moveTo(0, middle);
    for (var i = 0; i < count; i++) {
      final level = _level(i, count) * (uneven ? _uneven(i) : 1);
      final direction = i.isEven ? -1 : 1;
      final steps = (slot / 2).ceil().clamp(4, 40);
      for (var step = 1; step <= steps; step++) {
        final t = step / steps;
        path.lineTo(
          (i + t) * slot,
          middle + direction * level * reach * sin(t * pi),
        );
      }
    }
    return path;
  }

  /// Smooth outline that swells at every shape, [height] below 0 mirrors it.
  Path _envelope(
    Size size,
    int count,
    double height, {
    bool open = false,
    bool reversed = false,
  }) {
    final middle = size.height / 2;
    final reach = (middle - _stroke) * height;
    final slot = size.width / count;
    final path = Path();
    final steps = (slot / 2).ceil().clamp(4, 40);
    final total = count * steps;
    for (var n = 0; n <= total; n++) {
      final index = reversed ? total - n : n;
      final shape = min(index ~/ steps, count - 1);
      final t = index / steps - shape;
      final swell = 0.15 + 0.85 * pow(sin(t * pi), 2);
      // Blend the narrow parts too, or they would jump between two levels.
      final level = ui.lerpDouble(
        _edgeLevel(index / total),
        _level(shape, count),
        sin(t * pi),
      )!;
      final x = index * size.width / total;
      final y = middle - level * swell * reach;
      n == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    if (!open) {
      path
        ..lineTo(reversed ? 0 : size.width, middle)
        ..lineTo(reversed ? size.width : 0, middle)
        ..close();
    }
    return path;
  }

  double _edgeLevel(double x) => max(0.04, levels.at(x));

  /// Pointed shape with a wide foot, from [base] towards [tip].
  static void _addSpike(
    Path path,
    double x,
    double width,
    double base,
    double tip,
  ) {
    final waist = base + (tip - base) * 0.35;
    path
      ..moveTo(x - width / 2, base)
      ..quadraticBezierTo(x - width * 0.18, waist, x, tip)
      ..quadraticBezierTo(x + width * 0.18, waist, x + width / 2, base)
      ..close();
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

  void _spikes(Canvas canvas, Size size, Paint fill) {
    final count = _count(size, 24);
    final slot = size.width / count;
    final bottom = size.height - _stroke;
    final path = Path()..addRect(Rect.fromLTWH(0, bottom, size.width, _stroke));
    for (var i = 0; i < count; i++) {
      final tip = bottom * (1 - _level(i, count));
      _addSpike(path, (i + 0.5) * slot, slot * 0.8, bottom, tip);
    }
    canvas.drawPath(path, fill);
  }

  void _thorns(Canvas canvas, Size size, Paint fill) {
    final count = _count(size, 26);
    final slot = size.width / (count + 0.5);
    final middle = size.height / 2;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final reach = _level(i, count) * (middle - 2);
      // The ones pointing down sit in the gaps of the ones pointing up.
      _addSpike(path, (i + 0.5) * slot, slot, middle - 1.5, middle - reach - 2);
      _addSpike(
        path,
        (i + 1) * slot,
        slot,
        middle + 1.5,
        middle + reach * 0.8 + 2,
      );
    }
    canvas.drawPath(path, fill);
  }

  void _skyline(Canvas canvas, Size size, Paint fill) {
    final count = _count(size, 14);
    final slot = size.width / count;
    final radius = Radius.circular(slot / 2);
    final path = Path();
    for (var i = 0; i < count; i++) {
      final level = _level(i, count) * (i.isEven ? 1 : 0.68);
      final height = max(4.0, level * size.height);
      path.addRRect(
        RRect.fromRectAndCorners(
          // Overlaps the next one a little so no gap shines through.
          Rect.fromLTWH(i * slot, size.height - height, slot + 0.5, height),
          topLeft: radius,
          topRight: radius,
        ),
      );
    }
    canvas.drawPath(path, fill);
  }

  void _ripples(Canvas canvas, Size size, Paint line) {
    const lines = 6;
    final count = _odd(size, 100);
    final slot = size.width / count;
    // The lines share the lower part, the waves rise above it.
    final gap = size.height * 0.5 / lines;
    final reach = size.height * 0.5 - _stroke;
    final steps = (size.width / 3).ceil();
    for (var n = 0; n < lines; n++) {
      final base = size.height - _stroke - n * gap;
      final path = Path();
      for (var step = 0; step <= steps; step++) {
        final x = step / steps * size.width;
        final shape = min(x ~/ slot, count - 1);
        final swell = pow(sin((x / slot - shape) * pi), 2);
        final y = base - _level(shape, count) * swell * reach;
        step == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(path, line);
    }
  }

  void _needles(Canvas canvas, Size size, Paint line) {
    _baseline(canvas, size, line);
    final count = _count(size, 9);
    final slot = size.width / count;
    final middle = size.height / 2;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) * slot;
      final reach = _level(i, count) * _uneven(i) * (middle - _stroke);
      path
        ..moveTo(x, middle - reach)
        ..lineTo(x, middle + reach);
    }
    canvas.drawPath(path, line);
  }

  void _tides(Canvas canvas, Size size, Paint fill, Paint line) {
    _baseline(canvas, size, line);
    final path = _lobes(size, _odd(size, 40));
    final middle = size.height / 2;
    // Everything above the middle is filled, below only the outline shows.
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, 0, size.width, middle))
      ..drawPath(Path.from(path)..close(), fill)
      ..restore()
      ..drawPath(path, line);
  }

  void _petals(Canvas canvas, Size size, Paint fill) {
    final count = _count(size, 20);
    final slot = size.width / count;
    final width = slot * 0.62;
    final middle = size.height / 2;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) * slot;
      final reach = _level(i, count) * (middle - 2);
      for (final direction in const [-1, 1]) {
        final base = middle + direction * 1.5;
        final tip = base + direction * reach;
        final bulge = base + direction * reach * 0.45;
        path
          ..moveTo(x - width / 2, base)
          ..quadraticBezierTo(x - width / 2, bulge, x, tip)
          ..quadraticBezierTo(x + width / 2, bulge, x + width / 2, base)
          ..close();
      }
    }
    canvas.drawPath(path, fill);
  }

  void _pixels(Canvas canvas, Size size, Paint fill) {
    final count = _count(size, 9);
    final cell = size.width / count;
    final rows = max(1, size.height ~/ cell);
    final side = cell * 0.72;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final lit = max(1, (_level(i, count) * _uneven(i) * rows).round());
      for (var row = 0; row < lit; row++) {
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

  void _mosaic(Canvas canvas, Size size, Paint fill) {
    const thickness = 3.0;
    const step = 5.0;
    final count = _count(size, 16);
    final slot = size.width / count;
    final middle = size.height / 2;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) * slot;
      final reach = max(step, _level(i, count) * _uneven(i) * middle);
      for (var offset = 1.0; offset + thickness <= reach; offset += step) {
        // Gets narrower towards the tips.
        final width = slot * 0.85 * (1 - offset / reach * 0.8);
        path
          ..addRect(
            Rect.fromLTWH(
              x - width / 2,
              middle - offset - thickness,
              width,
              thickness,
            ),
          )
          ..addRect(
            Rect.fromLTWH(x - width / 2, middle + offset, width, thickness),
          );
      }
    }
    canvas.drawPath(path, fill);
  }

  @override
  bool shouldRepaint(WavePainter old) =>
      old.levels != levels ||
      old.style != style ||
      old.palette != palette ||
      old.themeColor != themeColor ||
      old.scale != scale;
}
