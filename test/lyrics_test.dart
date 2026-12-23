import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lplayer/player/equalizer_controller.dart';
import 'package:lplayer/player/lrclib.dart';
import 'package:lplayer/player/lyrics.dart';
import 'package:lplayer/player/lyrics_controller.dart';
import 'package:lplayer/player/settings_store.dart';
import 'package:lplayer/src/rust/api/player.dart';
import 'package:lplayer/ui/cover_art.dart';
import 'package:lplayer/ui/equalizer_view.dart';
import 'package:lplayer/ui/lyrics_view.dart';
import 'package:lplayer/ui/music_view.dart';

import 'fake_controller.dart';

void main() {
  group('parse', () {
    test('times, repeated lines, tags and word times', () {
      final lyrics = Lyrics.parse(
        '\uFEFF[ar:Artist]\r\n[00:10.50]One\r\n[00:05][01:00.250]Two\r\n'
        '[00:20.00]<00:20.00>Three <00:21.00>words\r\n[00:30.00]\r\n',
      )!;
      expect(lyrics.synced, isTrue);
      expect(lyrics.lines, [
        (time: 5.0, text: 'Two'),
        (time: 10.5, text: 'One'),
        (time: 20.0, text: 'Three words'),
        (time: 30.0, text: ''),
        (time: 60.25, text: 'Two'),
      ]);
      expect(lyrics.lineAt(4.9), -1);
      expect(lyrics.lineAt(5), 0);
      expect(lyrics.lineAt(19.9), 1);
      expect(lyrics.lineAt(500), 4);
    });

    test('positive offset shows lines earlier', () {
      final lyrics = Lyrics.parse('[offset:+500]\n[00:10.00]One')!;
      expect(lyrics.lines.single.time, 9.5);
    });

    test('plain text keeps its verses', () {
      final lyrics = Lyrics.parse('[Chorus]\nOne\n\nTwo\n')!;
      expect(lyrics.synced, isFalse);
      expect(lyrics.lines.map((l) => l.text), ['[Chorus]', 'One', '', 'Two']);
      expect(lyrics.lineAt(10), -1);
    });

    test('nothing to show', () {
      expect(Lyrics.parse(' \n[ar:Artist]\n'), isNull);
      expect(Lyrics.parse('[00:01.00]\n'), isNull);
    });
  });

  test('song from tags or file name', () {
    Song song(String uri, [MusicInfo music = const MusicInfo()]) =>
        Song.of(uri, music, 100);
    final named = song('/music/01 - Queen - Bohemian Rhapsody.mp3');
    expect((named.artist, named.title), ('Queen', 'Bohemian Rhapsody'));
    final tagged = song(
      '/music/a - b.mp3',
      const MusicInfo(title: 'Title', artist: 'Artist'),
    );
    expect((tagged.artist, tagged.title), ('Artist', 'Title'));
    expect(song('/music/track.mp3').searchable, isFalse);
    expect(song('https://host/a - b.mp3').searchable, isFalse);
  });

  test('result with times and the closest duration wins', () {
    Map<String, Object?> result(double duration, {String? synced}) => {
      'duration': duration,
      'syncedLyrics': synced,
      'plainLyrics': 'plain',
      'instrumental': false,
    };
    final found = pickResult([
      result(200),
      result(202, synced: 'near'),
      result(201, synced: 'nearest'),
      result(240, synced: 'live version'),
    ], 200);
    expect(found?.text, 'nearest');
    expect(pickResult([result(200)], 200)?.text, 'plain');
    expect(pickResult([result(240)], 200), isNull);
  });

  group('controller', () {
    late Directory folder;
    late SettingsStore settings;
    late List<Song> searches;
    late Future<FoundLyrics?> Function(Song) answer;

    setUp(() async {
      folder = await Directory.systemTemp.createTemp('lyrics_test');
      settings = SettingsStore.inMemory();
      searches = [];
      answer = (_) async => (text: '[00:01.00]Online', instrumental: false);
    });
    tearDown(() => folder.delete(recursive: true));

    LyricsController create() => LyricsController(
      settings,
      folder: '${folder.path}/cache',
      search: (song) {
        searches.add(song);
        return answer(song);
      },
    );
    Song song(String name) => Song(
      uri: '${folder.path}/$name.mp3',
      duration: 100,
      title: name,
      artist: 'AC/DC',
    );
    String? first(LyricsController c) => c.lyrics?.lines.first.text;

    test('file next to the song wins', () async {
      await File('${folder.path}/a.lrc').writeAsString('[00:01.00]Local');
      final controller = create();
      await controller.load(song('a'));
      expect(first(controller), 'Local');
      expect(searches, isEmpty);
    });

    test('downloads are kept, also for offline use', () async {
      await create().load(song('a'));
      final controller = create()..online = false;
      await controller.load(song('a'));
      expect(first(controller), 'Online');
      expect(searches, hasLength(1));
    });

    test('nothing is sent while turned off, turning on searches', () async {
      final controller = create()..online = false;
      await controller.load(song('a'));
      expect(controller.status, LyricsStatus.turnedOff);
      expect(searches, isEmpty);

      final found = Completer<void>();
      controller.addListener(() {
        if (controller.lyrics != null && !found.isCompleted) found.complete();
      });
      controller.online = true;
      await found.future;
      expect(searches, hasLength(1));
    });

    test('failed, not found and instrumental', () async {
      final controller = create();
      answer = (_) async => throw const SocketException('offline');
      await controller.load(song('a'));
      expect(controller.status, LyricsStatus.noInternet);
      answer = (_) async => throw const HttpException('500');
      await controller.load(song('a'));
      expect(controller.status, LyricsStatus.serverError);
      answer = (_) async => throw TimeoutException('slow');
      await controller.load(song('a'));
      expect(controller.status, LyricsStatus.serverError);
      answer = (_) async => null;
      await controller.load(song('a'));
      expect(controller.status, LyricsStatus.notFound);
      answer = (_) async => (text: null, instrumental: true);
      await controller.load(song('a'));
      expect(controller.status, LyricsStatus.instrumental);
    });

    test('late answer for the previous song is ignored', () async {
      final slow = Completer<FoundLyrics?>();
      final controller = create();
      answer = (song) => song.title == 'a'
          ? slow.future
          : Future.value((text: 'Second', instrumental: false));
      final firstLoad = controller.load(song('a'));
      await controller.load(song('b'));
      slow.complete((text: 'First', instrumental: false));
      await firstLoad;
      expect(first(controller), 'Second');
    });

    test('delay is kept per file', () async {
      final controller = create();
      await controller.load(song('a'));
      controller.delay = 1.5;
      await controller.load(song('b'));
      expect(controller.delay, 0);
      await controller.load(song('a'));
      expect(controller.delay, 1.5);
    });
  });

  group('view', () {
    late FakeController controller;

    Future<void> pump(WidgetTester tester, Size size, String text) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      controller = FakeController(
        EqualizerController(
          frequencies: List.filled(10, 1000),
          maxGain: 12,
          settings: SettingsStore.inMemory(),
          apply: (_) async {},
        ),
      )..state.value = fakeState(paused: true, position: 0);
      controller.found = (text: text, instrumental: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MusicView(controller: controller)),
        ),
      );
      // A URL, real file access never finishes in widget tests.
      await controller.lyrics.load(
        const Song(
          uri: 'https://host/a.mp3',
          duration: 100,
          title: 'a',
          artist: 'b',
        ),
      );
      await tester.pumpAndSettle();
    }

    final synced = [
      for (var i = 0; i < 40; i++)
        '[00:${'$i'.padLeft(2, '0')}.00]Line $i'
            '${i.isEven ? '' : ' that is long enough to wrap when it is narrow'}',
    ].join('\n');

    // Overflowing layouts fail these tests by themselves.
    for (final size in const [
      Size(1920, 1080),
      Size(1280, 590),
      Size(720, 400),
      Size(420, 640),
      Size(420, 800),
      Size(520, 640),
      Size(604, 841),
      Size(800, 1200),
      Size(420, 420),
    ]) {
      testWidgets('lyrics start at the top and follow the song at $size', (
        tester,
      ) async {
        await pump(tester, size, synced);
        final cover = tester.getRect(find.byType(CoverArt));
        final view = tester.getRect(find.byType(LyricsView));
        final half = size.width >= 520 && size.height > size.width;
        if (half) {
          // Tags below the cover, lyrics to the right of both.
          final title = tester.getRect(
            find.textContaining('A rather long song title'),
          );
          expect(title.top, greaterThanOrEqualTo(cover.bottom));
          expect(view.left, greaterThan(cover.right));
          expect(view.left, greaterThan(title.right));
          expect(view.top, closeTo(cover.top, 1));
        } else {
          expect(view.top, greaterThanOrEqualTo(cover.bottom));
        }
        expect(cover.height, inInclusiveRange(64, 240));
        expect(view.height, greaterThanOrEqualTo(40));
        if (size.width > size.height * 1.1) {
          expect(view.height, greaterThan(cover.height));
          // Both sides start and end at the same line.
          final title = find.textContaining('A rather long song title');
          final equalizer = tester.getRect(find.byType(EqualizerView));
          expect(tester.getRect(title).top, closeTo(cover.top, 1));
          expect(equalizer.bottom, closeTo(view.bottom, 1));
        }
        Rect lineRect(int line) =>
            tester.getRect(find.textContaining('Line $line').first);
        // No gap above the first line.
        expect(lineRect(0).top, inInclusiveRange(view.top, view.top + 40));
        for (final line in [20, 0, 39]) {
          controller.state.value = fakeState(
            paused: true,
            position: line + 0.5,
          );
          await tester.pumpAndSettle();
          final rect = lineRect(line);
          if (rect.height <= view.height) {
            expect(rect.top, greaterThanOrEqualTo(view.top), reason: '$line');
            expect(
              rect.bottom,
              lessThanOrEqualTo(view.bottom),
              reason: '$line',
            );
          } else {
            // Wrapped onto more lines than fit, its middle has to be visible.
            expect(rect.center.dy, inInclusiveRange(view.top, view.bottom));
          }
          if (line == 20) expect(rect.center.dy, closeTo(view.center.dy, 2));
        }
        expect(lineRect(39).bottom, greaterThan(view.bottom - 40));
      });
    }

    testWidgets('clicking a line seeks, including the delay', (tester) async {
      await pump(tester, const Size(1280, 800), synced);
      controller.lyrics.delay = 2;
      await tester.pumpAndSettle();
      await tester.tap(find.text('Line 2'));
      expect(controller.calls, ['seekTo 4']);
      await tester.pumpAndSettle();
    });

    testWidgets('scrolling by hand pauses following', (tester) async {
      await pump(tester, const Size(1280, 800), synced);
      final view = tester.getRect(find.byType(LyricsView));
      await tester.drag(find.byType(LyricsView), const Offset(0, -200));
      await tester.pump();
      controller.state.value = fakeState(paused: true, position: 20.5);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final line = find.text('Line 20');
      expect(tester.getCenter(line).dy, greaterThan(view.center.dy + 50));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(tester.getCenter(line).dy, closeTo(view.center.dy, 2));
    });

    for (final size in const [Size(1280, 800), Size(420, 420)]) {
      testWidgets('retry after a failed search at $size', (tester) async {
        await pump(tester, size, synced);
        controller.searchError = const SocketException('offline');
        await controller.lyrics.retry();
        await tester.pumpAndSettle();
        expect(
          find.text("Can't load lyrics\nNo internet connection"),
          findsOneWidget,
        );
        controller.searchError = const HttpException('500');
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(
          find.text("Can't load lyrics\nThe lyrics server has a problem"),
          findsOneWidget,
        );

        controller.searchError = null;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsNothing);
        expect(find.text('Line 0'), findsOneWidget);
      });
    }

    testWidgets('plain lyrics and the menu', (tester) async {
      await pump(tester, const Size(1280, 800), 'Plain one\n\nPlain two');
      expect(find.text('Plain two'), findsOneWidget);
      await tester.tap(find.byTooltip('Lyrics options'));
      await tester.pumpAndSettle();
      expect(find.text('Show 0.5 s later'), findsNothing);
      await tester.tap(find.text('Search online (lrclib.net)'));
      await tester.pumpAndSettle();
      expect(controller.lyrics.online, isFalse);
      expect(find.text('Plain two'), findsOneWidget);
    });
  });
}
