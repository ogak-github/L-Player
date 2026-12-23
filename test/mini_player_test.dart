import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lplayer/player/equalizer_controller.dart';
import 'package:lplayer/player/mini_player_controller.dart';
import 'package:lplayer/player/settings_store.dart';
import 'package:lplayer/player/title_bar.dart';
import 'package:lplayer/src/rust/api/player.dart';
import 'package:lplayer/ui/audio_levels_animation.dart';
import 'package:lplayer/ui/mini_player_view.dart';

import 'fake_controller.dart';

void main() {
  late FakeController controller;
  late int expanded;

  Future<void> pump(WidgetTester tester, List<String> files) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, MiniPlayerView.height);
    addTearDown(tester.view.reset);
    expanded = 0;
    controller = FakeController(
      EqualizerController(
        frequencies: List.filled(10, 1000),
        maxGain: 12,
        settings: SettingsStore.inMemory(),
        apply: (_) async {},
      ),
    );
    controller.playlist.currentId = controller.playlist.addAll(files).first.id;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MiniPlayerView(
            controller: controller,
            onExpand: () => expanded++,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('shows the song and its buttons work', (tester) async {
    await pump(tester, ['/music/a.mp3']);
    expect(find.textContaining('A rather long song title'), findsOneWidget);
    expect(find.text('Artist'), findsOneWidget);
    expect(find.text('0:01 / 1:40'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.skip_previous_rounded));
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.tap(find.byIcon(Icons.skip_next_rounded));
    expect(controller.calls, ['previous', 'playPause', 'next']);
    await tester.tap(find.byIcon(Icons.open_in_full_rounded));
    expect(expanded, 1);
  });

  testWidgets('clicking and dragging the bars seeks', (tester) async {
    await pump(tester, ['/music/a.mp3']);
    await tester.tapAt(const Offset(220, 84));
    expect(controller.calls, ['seekTo 50']);
    await tester.dragFrom(const Offset(50, 84), const Offset(170, 0));
    expect(controller.calls.last, 'seekTo 50');
    expect(controller.calls, hasLength(2));
  });

  testWidgets('bars move with the music and rest while paused', (tester) async {
    await pump(tester, ['/music/a.mp3']);
    controller.levels.add(
      AudioLevels(position: 0.5, bands: Float32List(24)..fillRange(0, 24, 1)),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.hasRunningAnimations, isTrue);
    // Loudest bars reach the full height of the seek bar.
    expect(
      find.descendant(
        of: find.byType(AudioLevelsAnimation),
        matching: find.byType(CustomPaint),
      ),
      paints..something((method, arguments) {
        if (method != #drawRRect) return false;
        return (arguments.first as RRect).height > 20;
      }),
    );

    controller.state.value = fakeState(paused: true);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  test('switches the window and handles the title bar button', () async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('lplayer/window');
    final messenger = binding.defaultBinaryMessenger;
    final sent = <Object?>[];
    var fail = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (fail) throw PlatformException(code: 'x');
      sent.add(call.arguments);
      return null;
    });
    final mini = MiniPlayerController();
    var settingsOpened = 0;
    final titleBar = TitleBar(
      onToggleMiniPlayer: mini.toggle,
      onOpenSettings: () => settingsOpened++,
    );
    Future<void> click(String method) {
      final done = Completer<void>();
      unawaited(
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method)),
          (_) => done.complete(),
        ),
      );
      return done.future;
    }

    await click('openSettings');
    expect(settingsOpened, 1);
    expect(mini.active, isFalse);
    await click('toggleMiniPlayer');
    expect(mini.active, isTrue);
    await mini.toggle();
    expect(sent, [true, false]);

    // The window couldn't change, so neither does the UI.
    fail = true;
    await mini.toggle();
    expect(mini.active, isFalse);
    titleBar.dispose();
    mini.dispose();
  });
}
