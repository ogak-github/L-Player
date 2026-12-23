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
    // Styles that slide are cut off at the sides.
    canvas.clipRect(Offset.zero & area);
    switch (style) {
      case WaveStyle.bars:
        _bars(canvas, area, fill);
      case WaveStyle.pulse:
        // Travels to the right.
        _baseline(canvas, area, line);
        final count = _odd(area, 44);
        canvas.drawPath(
          _wave(area, (x) => _level(x) * sin(pi * x * count - time * 6)),
          line,
        );
      case WaveStyle.spikes:
        _spikes(canvas, area, fill);
      case WaveStyle.echo:
        _echo(canvas, area, line);
      case WaveStyle.thorns:
        _thorns(canvas, area, fill);
      case WaveStyle.harmonic:
        // Stands still like a plucked string and swings through the middle.
        _baseline(canvas, area, line);
        final count = _odd(area, 90) + 1;
        for (var i = 0; i < 5; i++) {
          final swing = cos(time * 3.5 - i * 0.45);
          canvas.drawPath(
            _wave(area, (x) => _level(x) * swing * sin(pi * x * count)),
            line,
          );
        }
      case WaveStyle.skyline:
        _skyline(canvas, area, fill);
      case WaveStyle.ripples:
        _ripples(canvas, area, line);
      case WaveStyle.lava:
        // Slow blobs, the upper and lower half flow in opposite directions.
        final count = _count(area, 48);
        for (final side in const [1, -1]) {
          canvas.drawPath(
            _wave(
              area,
              (x) => side * _level(x) * _swell(x * count - side * time * 0.6),
            )..close(),
            fill,
          );
        }
      case WaveStyle.needles:
        _needles(canvas, area, line);
      case WaveStyle.buzz:
        _buzz(canvas, area, line);
      case WaveStyle.strings:
        // A ribbon of strings that keeps twisting around its own axis.
        final count = _count(area, 70);
        for (var i = -4; i <= 4; i++) {
          canvas.drawPath(
            _wave(
              area,
              (x) =>
                  _level(x) *
                  _swell(x * count) *
                  sin(i * 0.35 + x * 4 - time * 1.8),
            ),
            line,
          );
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

  double get time => levels.time;

  /// Level at [x] from 0 to 1, never completely flat.
  double _level(double x) => max(0.04, levels.at(x));

  /// Swells once per unit of [x], never completely thin.
  static double _swell(double x) => 0.15 + 0.85 * pow(sin(x * pi), 2);

  /// Fixed pseudo random factor so neighbouring shapes differ in height.
  static double _uneven(int index) => 0.6 + 0.4 * ((index * 37 % 11) / 10);

  void _baseline(Canvas canvas, Size size, Paint line) {
    final y = size.height / 2;
    canvas.drawRect(
      Rect.fromLTWH(0, y - 0.5, size.width, 1),
      Paint()..shader = line.shader,
    );
  }

  /// Line from left to right at [height] for x from 0 to 1. Heights go from -1
  /// (bottom) to 1 (top) and fade out at both ends.
  Path _wave(Size size, double Function(double x) height) {
    final middle = size.height / 2;
    final reach = middle - _stroke;
    final fade = min(0.5, 16 / size.width);
    final steps = max(8, (size.width / 2).ceil());
    final path = Path()..moveTo(0, middle);
    for (var step = 1; step < steps; step++) {
      final x = step / steps;
      final edge = sin(min(1.0, min(x, 1 - x) / fade) * pi / 2);
      path.lineTo(x * size.width, middle - height(x) * edge * reach);
    }
    return path..lineTo(size.width, middle);
  }

  /// Waves that leave the center to both sides, with a late, smaller echo.
  void _echo(Canvas canvas, Size size, Paint line) {
    _baseline(canvas, size, line);
    final count = _odd(size, 26);
    final late = levels.before(0.2);
    double swing(double x, double delay) {
      // Rounded off so there is no kink in the center.
      final distance = sqrt(pow(x - 0.5, 2) + 0.0004);
      return cos(pi * distance * count - time * 6 + delay);
    }

    canvas
      ..drawPath(_wave(size, (x) => _level(x) * swing(x, 0)), line)
      ..drawPath(
        _wave(
          size,
          (x) => 0.4 * max(0.04, SmoothedLevels.blend(late, x)) * swing(x, 2),
        ),
        line,
      );
  }

  /// Stays in place but trembles, every half wave at random.
  void _buzz(Canvas canvas, Size size, Paint line) {
    _baseline(canvas, size, line);
    final count = _odd(size, 8);
    final beat = time * 12;
    final step = beat.floor();
    canvas.drawPath(
      _wave(size, (x) {
        final index = (x * count).floor();
        final height = ui.lerpDouble(
          _random(index, step),
          _random(index, step + 1),
          beat - step,
        )!;
        return _level(x) * height * sin(pi * x * count);
      }),
      line,
    );
  }

  /// Random number from 0.5 to 1 that is always the same for [index] and [step].
  static double _random(int index, int step) {
    final value = sin(index * 12.9898 + (step % 1000) * 78.233) * 43758.5453;
    return 0.5 + 0.5 * (value - value.floorToDouble());
  }

  /// Pointed shape with a wide foot, from [base] towards [tip]. The tip is
  /// [lean] pixels off to the side.
  static void _addSpike(
    Path path,
    double x,
    double width,
    double base,
    double tip, {
    double lean = 0,
  }) {
    final waist = base + (tip - base) * 0.35;
    final bend = x + lean * 0.2;
    path
      ..moveTo(x - width / 2, base)
      ..quadraticBezierTo(bend - width * 0.18, waist, x + lean, tip)
      ..quadraticBezierTo(bend + width * 0.18, waist, x + width / 2, base)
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

  /// Sways like grass in the wind.
  void _spikes(Canvas canvas, Size size, Paint fill) {
    final count = _count(size, 24);
    final slot = size.width / count;
    final bottom = size.height - _stroke;
    final path = Path()..addRect(Rect.fromLTWH(0, bottom, size.width, _stroke));
    for (var i = 0; i < count; i++) {
      final level = _level((i + 0.5) / count);
      _addSpike(
        path,
        (i + 0.5) * slot,
        slot * 0.8,
        bottom,
        bottom * (1 - level),
        lean: sin(time * 3 - i * 0.5) * level * slot * 0.6,
      );
    }
    canvas.drawPath(path, fill);
  }

  /// Two rows of teeth that slide past each other.
  void _thorns(Canvas canvas, Size size, Paint fill) {
    final count = _count(size, 26);
    final slot = size.width / count;
    final middle = size.height / 2;
    final shift = time * 0.9 % 1;
    final path = Path();
    for (var i = -1; i <= count; i++) {
      final up = i + 0.5 + shift;
      final down = i + 1 - shift;
      final reachUp = _level(up / count) * (middle - 2);
      final reachDown = _level(down / count) * (middle - 2) * 0.8;
      _addSpike(path, up * slot, slot, middle - 1.5, middle - reachUp - 2);
      _addSpike(path, down * slot, slot, middle + 1.5, middle + reachDown + 2);
    }
    canvas.drawPath(path, fill);
  }

  /// Houses that pass by like seen from a train.
  void _skyline(Canvas canvas, Size size, Paint fill) {
    final count = _count(size, 14);
    final slot = size.width / count;
    final radius = Radius.circular(slot / 2);
    final path = Path();
    final travelled = time * 2.5;
    final first = travelled.floor();
    for (var house = first; house <= first + count; house++) {
      final i = house - travelled;
      final level = _level((i + 0.5) / count) * (house.isEven ? 1 : 0.68);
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

  /// The front line shows the music now, the ones behind it what was before, so
  /// every beat rolls away to the back.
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
      final past = levels.before(n * 0.08);
      final path = Path();
      for (var step = 0; step <= steps; step++) {
        final x = step / steps * size.width;
        final level = max(0.04, SmoothedLevels.blend(past, x / size.width));
        final swell = pow(sin((x / slot - n * 0.1 + time * 0.3) * pi), 2);
        final y = base - level * swell * reach;
        step == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(path, line);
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

  /// Filled waves roll to the right, an outline comes back to the left.
  void _tides(Canvas canvas, Size size, Paint fill, Paint line) {
    _baseline(canvas, size, line);
    final count = _odd(size, 40);
    canvas
      ..drawPath(
        _wave(size, (x) => _level(x) * max(0, sin(pi * x * count - time * 3)))
          ..close(),
        fill,
      )
      ..drawPath(
        _wave(size, (x) => _level(x) * sin(pi * x * count + time * 3)),
        line,
      );
  }

  /// Every petal turns around its own axis, one after the other.
  void _petals(Canvas canvas, Size size, Paint fill) {
    final count = _count(size, 20);
    final slot = size.width / count;
    final middle = size.height / 2;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) * slot;
      final reach = _level((i + 0.5) / count) * (middle - 2);
      final width = slot * 0.85 * max(0.12, cos(time * 2 - i * 0.4).abs());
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

  @override
  bool shouldRepaint(WavePainter old) =>
      old.levels != levels ||
      old.style != style ||
      old.palette != palette ||
      old.themeColor != themeColor ||
      old.scale != scale;
}
