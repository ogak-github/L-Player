import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lplayer/player/equalizer_controller.dart';
import 'package:lplayer/player/fullscreen_controller.dart';
import 'package:lplayer/player/settings_store.dart';
import 'package:lplayer/ui/controls_bar.dart';
import 'package:lplayer/ui/music_view.dart';
import 'package:lplayer/ui/playlist_panel.dart';

import 'fake_controller.dart';

void main() {
  late FakeController controller;

  setUp(() {
    controller = FakeController(
      EqualizerController(
        frequencies: List.filled(10, 1000),
        maxGain: 12,
        settings: SettingsStore.inMemory(),
        apply: (_) async {},
      ),
    )..state.value = fakeState(paused: true);
    controller.playlist.addAll(['/m/A song with a long name.mp3', '/m/b.mp3']);
  });

  Future<void> sweep(
    WidgetTester tester,
    Widget child, {
    required int to,
    double height = 700,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final failed = <int>[];
    for (var width = 240; width <= to; width += 10) {
      tester.view.physicalSize = Size(width.toDouble(), height);
      await tester.pumpWidget(
        MaterialApp(
          // An overflow is only reported once per widget, so start over.
          key: ValueKey(width),
          home: Scaffold(body: Center(child: child)),
        ),
      );
      if (tester.takeException() != null) failed.add(width);
    }
    expect(failed, isEmpty, reason: 'overflows at these widths');
  }

  testWidgets('controls fit at every width', (tester) async {
    final fullscreen = FullscreenController();
    addTearDown(fullscreen.dispose);
    await sweep(
      tester,
      ControlsBar(
        controller: controller,
        fullscreen: fullscreen,
        onTogglePlaylist: () {},
      ),
      to: 1200,
    );
  });

  for (final height in const [300.0, 420.0, 700.0]) {
    testWidgets('music view fits at every width, height $height', (
      tester,
    ) async {
      await sweep(
        tester,
        MusicView(controller: controller),
        to: 1000,
        height: height,
      );
    });
  }

  testWidgets('playlist fits at every width', (tester) async {
    await sweep(tester, PlaylistPanel(controller: controller), to: 600);
  });
}
