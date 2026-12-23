import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../player/player_controller.dart';
import 'audio_levels_animation.dart';

/// Spectrum bars that stay in place and move up and down with the real audio,
/// bass on the left and treble on the right like the equalizer. Fills its
/// parent.
class Visualizer extends StatelessWidget {
  const Visualizer({super.key, required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return AudioLevelsAnimation(
      controller: controller,
      builder: (context, levels) => CustomPaint(
        size: Size.infinite,
        painter: _BarsPainter(levels: levels, color: color),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({required this.levels, required this.color})
    : super(repaint: levels);

  /// Bars shown before the first levels arrive, same as the player sends.
  static const _defaultCount = 24;
  static const _minBarHeight = 3.0;

  static const _highColor = Color(0xFFFFB300);
  static const _peakColor = Color(0xFFFF3D3D);

  final SmoothedLevels levels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final values = levels.values;
    final count = values.isEmpty ? _defaultCount : values.length;
    final slot = size.width / count;
    final barWidth = slot * 0.7;
    final radius = Radius.circular(min(4, barWidth / 2));

    // Colors belong to a height, not to a bar: only bars that get high enough
    // reach into yellow and red.
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, size.height),
        Offset.zero,
        [color, color, _highColor, _peakColor],
        const [0, 0.5, 0.72, 0.92],
      );
    for (var i = 0; i < count; i++) {
      final level = values.isEmpty ? 0.0 : values[i];
      final height = max(_minBarHeight, level * size.height);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(
            i * slot + (slot - barWidth) / 2,
            size.height - height,
            barWidth,
            height,
          ),
          topLeft: radius,
          topRight: radius,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.levels != levels || old.color != color;
}
