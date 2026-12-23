import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lplayer/player/equalizer_controller.dart';
import 'package:lplayer/player/equalizer_presets.dart';
import 'package:lplayer/player/settings_store.dart';
import 'package:lplayer/src/rust/api/player.dart';
import 'package:lplayer/ui/equalizer_view.dart';
import 'package:lplayer/ui/music_view.dart';
import 'package:lplayer/ui/visualizer.dart';

import 'fake_controller.dart';

void main() {
  late FakeController controller;
  late List<List<double>> applied;

  Future<void> pump(
    WidgetTester tester,
    Size size, {
    bool controlsOverlap = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    applied = [];
    controller = FakeController(
      EqualizerController(
        frequencies: const [
          31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000, //
        ],
        maxGain: 12,
        settings: SettingsStore.inMemory(),
        apply: (gains) async => applied.add(gains),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MusicView(
            controller: controller,
            controlsOverlap: controlsOverlap,
          ),
        ),
      ),
    );
  }

  // Overflowing layouts fail these tests by themselves.
  for (final size in const [
    Size(1920, 1080),
    Size(1280, 590),
    Size(940, 590),
    Size(720, 400),
    Size(560, 340),
    Size(360, 330),
    Size(360, 200),
    Size(420, 800),
    Size(800, 1200),
  ]) {
    for (final overlap in [false, true]) {
      testWidgets('equalizer is right below the bars at $size, '
          'controls overlap: $overlap', (tester) async {
        await pump(tester, size, controlsOverlap: overlap);
        final bars = tester.getRect(find.byType(Visualizer));
        final equalizer = tester.getRect(find.byType(EqualizerView));
        expect(bars.height, greaterThan(20));
        expect(equalizer.top, inInclusiveRange(bars.bottom, bars.bottom + 20));
        expect(equalizer.left, bars.left);
        expect(equalizer.width, bars.width);
      });
    }
  }

  testWidgets('dragging a band changes its gain, reset is flat again', (
    tester,
  ) async {
    await pump(tester, const Size(940, 590));
    // Upwards is louder.
    await tester.drag(find.byType(Slider).at(2), const Offset(0, -40));
    await tester.pump();
    expect(controller.equalizer.gains[2], greaterThan(0));
    expect(applied.last, controller.equalizer.gains);

    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(controller.equalizer.isFlat, isTrue);
    expect(applied.last, everyElement(0));
  });

  testWidgets('picking a preset, moving a band and going back to custom', (
    tester,
  ) async {
    await pump(tester, const Size(360, 330));
    // Moving bars would keep pumpAndSettle waiting forever.
    controller.state.value = fakeState(paused: true);
    final equalizer = controller.equalizer;
    expect(find.text('Flat'), findsOneWidget);

    await tester.tap(find.text('Flat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alternative').last);
    await tester.pumpAndSettle();
    expect(equalizer.preset, 'Alternative');
    expect(applied.last, equalizerPresets['Alternative']);

    await tester.drag(find.byType(Slider).at(4), const Offset(0, -30));
    await tester.pumpAndSettle();
    expect(find.text('Custom'), findsOneWidget);
    final custom = equalizer.gains;

    await equalizer.select('Rock');
    expect(equalizer.preset, 'Rock');
    await equalizer.select(null);
    expect(equalizer.gains, custom);
  });

  for (final name in equalizerPresets.keys) {
    testWidgets('header fits with preset $name', (tester) async {
      await pump(tester, const Size(360, 330));
      await controller.equalizer.select(name);
      await tester.pump();
      expect(find.text(name), findsOneWidget);
    });
  }

  test('presets are valid and unique', () {
    final seen = <String>{};
    for (final MapEntry(key: name, value: gains) in equalizerPresets.entries) {
      expect(gains, hasLength(10), reason: name);
      // The sliders move in half dB steps up to 12 dB.
      expect(gains.every((g) => g.abs() <= 12 && g * 2 % 1 == 0), isTrue);
      expect(seen.add(gains.join(',')), isTrue, reason: '$name is a duplicate');
    }
  });

  test('custom gains survive a restart while a preset is selected', () async {
    final settings = SettingsStore.inMemory();
    EqualizerController create() => EqualizerController(
      frequencies: List.filled(10, 1000),
      maxGain: 12,
      settings: settings,
      apply: (_) async {},
    );
    final first = create();
    await first.setGain(3, 7);
    final custom = first.gains;
    await first.select('Jazz');

    final second = create();
    expect(second.preset, 'Jazz');
    await second.select(null);
    expect(second.gains, custom);
  });

  testWidgets('bars stop animating once paused', (tester) async {
    await pump(tester, const Size(940, 590));
    controller.levels.add(
      AudioLevels(position: 0.5, bands: Float32List(24)..fillRange(0, 24, 0.8)),
    );
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.hasRunningAnimations, isTrue);
    controller.state.value = fakeState(paused: true);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });
}
