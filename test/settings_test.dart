import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lplayer/app_info.dart';
import 'package:lplayer/player/equalizer_controller.dart';
import 'package:lplayer/player/keyboard_detector.dart';
import 'package:lplayer/player/rendering_settings.dart';
import 'package:lplayer/player/settings_store.dart';
import 'package:lplayer/ui/player_shortcut.dart';
import 'package:lplayer/ui/settings_dialog.dart';

import 'fake_controller.dart';

void main() {
  late SettingsStore store;
  late ValueNotifier<bool> hasKeyboard;

  setUp(() {
    store = SettingsStore.inMemory();
    hasKeyboard = ValueNotifier(true);
  });

  RenderingSettings rendering({bool selectable = true, bool forced = false}) =>
      RenderingSettings(
        store,
        gpuActive: true,
        selectable: selectable,
        forcedSoftware: forced,
      );

  Future<void> show(WidgetTester tester, RenderingSettings rendering) =>
      tester.pumpWidget(
        MaterialApp(
          home: SettingsDialog(
            controller: FakeController(
              EqualizerController(
                frequencies: List.filled(10, 1000),
                maxGain: 12,
                settings: store,
                apply: (_) async {},
              ),
              rendering: rendering,
            ),
            shortcuts: [
              PlayerShortcut(
                const SingleActivator(LogicalKeyboardKey.space),
                'Space',
                'Play / pause',
                () {},
              ),
            ],
            hasKeyboard: hasKeyboard,
          ),
        ),
      );

  test('app version matches the pubspec', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version: ([^+\s]+)',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);
    expect(appVersion, version);
  });

  testWidgets('saves the renderer and asks for a restart', (tester) async {
    await show(tester, rendering());
    expect(find.text('In use now: GPU (OpenGL ES)'), findsOneWidget);
    expect(find.textContaining('Restart'), findsNothing);

    await tester.tap(find.text('Software'));
    await tester.pump();
    expect(store.softwareRendering, isTrue);
    expect(find.textContaining('Restart'), findsOneWidget);

    await tester.tap(find.text('Auto'));
    await tester.pump();
    expect(store.softwareRendering, isFalse);
    expect(find.textContaining('Restart'), findsNothing);
  });

  testWidgets('the environment variable locks the choice', (tester) async {
    await show(tester, rendering(forced: true));
    await tester.tap(find.text('Auto'));
    await tester.tap(find.text('Software'));
    await tester.pump();
    expect(store.softwareRendering, isFalse);
    expect(find.textContaining('LPLAYER_RENDERER'), findsOneWidget);
  });

  testWidgets('hides what the device has no use for', (tester) async {
    hasKeyboard.value = false;
    await show(tester, rendering(selectable: false));
    expect(find.text('Rendering engine'), findsNothing);
    expect(find.text('Keyboard shortcuts'), findsNothing);
    expect(find.text('About'), findsOneWidget);

    hasKeyboard.value = true;
    await tester.pump();
    expect(find.text('Play / pause'), findsOneWidget);
  });

  testWidgets('phones get a keyboard with the first key press', (tester) async {
    final detector = KeyboardDetector();
    addTearDown(detector.dispose);
    expect(detector.value, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeUp);
    expect(detector.value, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    expect(detector.value, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('desktops always have a keyboard', (tester) async {
    final detector = KeyboardDetector();
    addTearDown(detector.dispose);
    expect(detector.value, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
