import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lplayer/player/equalizer_controller.dart';
import 'package:lplayer/player/playlist.dart';
import 'package:lplayer/player/settings_store.dart';
import 'package:lplayer/src/rust/api/player.dart';
import 'package:lplayer/ui/playlist_panel.dart';

import 'fake_controller.dart';

void main() {
  late FakeController controller;

  Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
    controller = FakeController(
      EqualizerController(
        frequencies: List.filled(10, 1000),
        maxGain: 12,
        settings: SettingsStore.inMemory(),
        apply: (_) async {},
      ),
    );
    controller.playlist.addAll([
      '/m/01 Sudah.m4a',
      '/v/Movie.2020.mkv',
      'https://example.com/live.mp3',
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 340,
                child: PlaylistPanel(controller: controller),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void addDetails() {
    controller.playlist
      ..setDetails(
        '/m/01 Sudah.m4a',
        duration: 245,
        music: const MusicInfo(title: 'Sudah', artist: 'Ari', album: 'Hits'),
      )
      ..setDetails(
        '/v/Movie.2020.mkv',
        duration: 3600,
        music: const MusicInfo(),
      );
  }

  testWidgets('shows file names until the details are read', (tester) async {
    await pump(tester);
    expect(find.text('01 Sudah'), findsOneWidget);
    expect(find.text('M4A'), findsOneWidget);
    expect(find.text('Movie.2020'), findsOneWidget);
    expect(find.text('Total playtime (3 unknown)'), findsOneWidget);

    addDetails();
    await tester.pump();
    expect(find.text('Sudah'), findsOneWidget);
    expect(find.text('Ari · Hits'), findsOneWidget);
    expect(find.text('4:05'), findsOneWidget);
    expect(find.text('Total playtime (1 unknown)'), findsOneWidget);
    expect(find.text('1:04:05'), findsOneWidget);
  });

  testWidgets('total follows the list, no footer when empty', (tester) async {
    await pump(tester);
    addDetails();
    final items = controller.playlist.items;
    controller.playlist
      ..remove(items[1].id)
      ..remove(items[2].id);
    await tester.pump();
    expect(find.text('Total playtime'), findsOneWidget);
    expect(find.text('4:05'), findsNWidgets(2));
    controller.playlist.clear();
    await tester.pump();
    expect(find.textContaining('Total playtime'), findsNothing);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('finds the item under a dropped subtitle at text scale '
        '$scale', (tester) async {
      await pump(tester, textScale: scale);
      final panel = tester.state<PlaylistPanelState>(
        find.byType(PlaylistPanel),
      );
      for (final MediaItem item in controller.playlist.items) {
        final position = tester.getCenter(find.text(item.displayTitle));
        expect(panel.itemAt(position), item);
      }
    });
  }
}
