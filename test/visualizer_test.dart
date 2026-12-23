import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lplayer/player/equalizer_controller.dart';
import 'package:lplayer/player/settings_store.dart';
import 'package:lplayer/player/visualizer_settings.dart';
import 'package:lplayer/ui/audio_levels_animation.dart';
import 'package:lplayer/ui/visualizer.dart';
import 'package:lplayer/ui/wave_painter.dart';

import 'fake_controller.dart';

/// Height of what [style] draws, and whether anything is outside of its area.
Future<(int, bool)> _draw(WaveStyle style, double level) async {
  const size = Size(300, 80);
  const margin = 10.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..translate(margin, margin);
  WavePainter(
    levels: SmoothedLevels()..values = List.filled(24, level),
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
  return (bottom - top + 1, outside);
}

void main() {
  for (final style in WaveStyle.values) {
    testWidgets('${style.label} follows the level and stays inside', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final (quiet, _) = await _draw(style, 0);
        final (loud, outside) = await _draw(style, 1);
        expect(quiet, greaterThan(0), reason: 'visible while silent');
        expect(loud, greaterThan(quiet * 1.4));
        expect(outside, isFalse);
      });
    });
  }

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
      await tester.ensureVisible(find.text('Mosaic'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mosaic'));
      await tester.pumpAndSettle();
      expect(controller.visualizer.style, WaveStyle.mosaic);
    });
  }

  test('look is saved, unknown names fall back to the defaults', () async {
    final store = SettingsStore.inMemory();
    VisualizerSettings(store)
      ..style = WaveStyle.lava
      ..palette = WavePalette.neon;
    final restored = VisualizerSettings(store);
    expect(restored.style, WaveStyle.lava);
    expect(restored.palette, WavePalette.neon);

    await store.saveWave(style: 'gone', palette: 'gone');
    final fallback = VisualizerSettings(store);
    expect(fallback.style, WaveStyle.bars);
    expect(fallback.palette, WavePalette.rainbow);
  });
}
