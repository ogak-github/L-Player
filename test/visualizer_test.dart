import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lplayer/player/equalizer_controller.dart';
import 'package:lplayer/player/settings_store.dart';
import 'package:lplayer/player/visualizer_settings.dart';
import 'package:lplayer/ui/audio_levels_animation.dart';
import 'package:lplayer/ui/visualizer.dart';
import 'package:lplayer/ui/wave_painter.dart';

import 'fake_controller.dart';

/// Height of what [style] draws, whether anything is outside of its area, and
/// the pixels. The music stays at [level] for [seconds] before drawing.
Future<(int, bool, Uint8List)> _draw(
  WaveStyle style,
  double level, {
  double seconds = 0,
}) async {
  final values = List.filled(24, level);
  final levels = SmoothedLevels()..values = values;
  for (var left = seconds; left > 0; left -= 0.05) {
    levels.advance(0.05, values, attack: 28, release: 7);
  }
  const size = Size(300, 80);
  const margin = 10.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..translate(margin, margin);
  WavePainter(
    levels: levels,
    style: style,
    palette: WavePalette.rainbow,
    themeColor: Colors.blue,
  ).paint(canvas, size);
  final width = (size.width + margin * 2).toInt();
  final height = (size.height + margin * 2).toInt();
  final image = await recorder.endRecording().toImage(width, height);
  final data = (await image.toByteData())!;
  var top = height;
  var bottom = -1;
  var outside = false;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (data.getUint8((y * width + x) * 4 + 3) < 32) continue;
      top = min(top, y);
      bottom = max(bottom, y);
      if (y < margin - 1 || y > margin + size.height) outside = true;
      if (x < margin - 2 || x > margin + size.width + 1) outside = true;
    }
  }
  return (bottom - top + 1, outside, data.buffer.asUint8List());
}

void main() {
  for (final style in WaveStyle.values) {
    testWidgets('${style.label} follows the level and stays inside', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final (quiet, _, _) = await _draw(style, 0);
        final (loud, outside, _) = await _draw(style, 1);
        expect(quiet, greaterThan(0), reason: 'visible while silent');
        expect(loud, greaterThan(quiet * 1.4));
        expect(outside, isFalse);
      });
    });
  }

  // These only go up and down, everything else also moves in its own way.
  const upAndDown = {
    WaveStyle.bars,
    WaveStyle.pixels,
    WaveStyle.towers,
    WaveStyle.cascade,
  };
  for (final style in WaveStyle.values) {
    testWidgets('${style.label} moves while the level stays the same', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final (_, _, before) = await _draw(style, 0.7);
        for (final seconds in const [0.3, 0.8, 1.7, 4.1]) {
          final (_, _, after) = await _draw(style, 0.7, seconds: seconds);
          expect(listEquals(before, after), upAndDown.contains(style));
          final (_, outside, _) = await _draw(style, 1, seconds: seconds);
          expect(outside, isFalse, reason: 'after $seconds s');
        }
      });
    });
  }

  test('peaks stay up for a moment and then fall', () {
    final levels = SmoothedLevels();
    void run(double seconds, double level) {
      for (var left = seconds; left > 0; left -= 0.02) {
        levels.advance(0.02, [level, level], attack: 28, release: 7);
      }
    }

    run(1, 1);
    run(0.4, 0);
    expect(levels.peakAt(0.5), greaterThan(levels.at(0.5) + 0.3));
    run(2, 0);
    expect(levels.peakAt(0.5), lessThan(0.01));
  });

  test('remembers what the levels were a moment ago', () {
    final levels = SmoothedLevels();
    expect(levels.before(0.2), isEmpty);
    for (var i = 0; i < 20; i++) {
      levels.advance(0.02, const [1, 1], attack: 28, release: 7);
    }
    final loud = levels.at(0.5);
    for (var i = 0; i < 10; i++) {
      levels.advance(0.02, const [0, 0], attack: 28, release: 7);
    }
    expect(levels.before(0.2).first, closeTo(loud, 0.15));
    expect(levels.at(0.5), lessThan(loud * 0.5));
  });

  for (final size in const [Size(360, 330), Size(940, 590)]) {
    testWidgets('picking style and colors at $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final controller = FakeController(
        EqualizerController(
          frequencies: List.filled(10, 1000),
          maxGain: 12,
          settings: SettingsStore.inMemory(),
          apply: (_) async {},
        ),
      );
      // Moving waves would keep pumpAndSettle waiting forever.
      controller.state.value = fakeState(paused: true);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                height: 60,
                child: Visualizer(controller: controller),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.palette_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Ocean'));
      expect(controller.visualizer.palette, WavePalette.ocean);
      // Still open after picking a color, also reaches the last style.
      await tester.ensureVisible(find.text('Helix'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Helix'));
      await tester.pumpAndSettle();
      expect(controller.visualizer.style, WaveStyle.helix);
    });
  }

  test('look is saved, unknown names fall back to the defaults', () async {
    final store = SettingsStore.inMemory();
    VisualizerSettings(store)
      ..style = WaveStyle.halftone
      ..palette = WavePalette.neon;
    final restored = VisualizerSettings(store);
    expect(restored.style, WaveStyle.halftone);
    expect(restored.palette, WavePalette.neon);

    await store.saveWave(style: 'gone', palette: 'gone');
    final fallback = VisualizerSettings(store);
    expect(fallback.style, WaveStyle.bars);
    expect(fallback.palette, WavePalette.rainbow);
  });
}
