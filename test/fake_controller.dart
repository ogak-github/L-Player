import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:lplayer/player/equalizer_controller.dart';
import 'package:lplayer/player/lyrics_controller.dart';
import 'package:lplayer/player/player_controller.dart';
import 'package:lplayer/player/playlist.dart';
import 'package:lplayer/player/rendering_settings.dart';
import 'package:lplayer/player/settings_store.dart';
import 'package:lplayer/player/visualizer_settings.dart';
import 'package:lplayer/src/rust/api/player.dart';

/// Only what the music and mini player views use, the real one needs the native library.
class FakeController implements PlayerController {
  FakeController(this.equalizer, {RenderingSettings? rendering})
    : rendering =
          rendering ??
          RenderingSettings(SettingsStore.inMemory(), gpuActive: true);

  @override
  final EqualizerController equalizer;
  @override
  final visualizer = VisualizerSettings(SettingsStore.inMemory());

  @override
  final RenderingSettings rendering;
  @override
  String get mpvVersion => 'mpv 0.40.0';

  /// What the online search finds.
  FoundLyrics? found;

  /// Makes the online search fail.
  Exception? searchError;
  @override
  late final lyrics = LyricsController(
    SettingsStore.inMemory(),
    search: (_) async => searchError == null ? found : throw searchError!,
  );
  @override
  final playlist = PlaylistController();
  @override
  final state = ValueNotifier<PlayerState?>(fakeState(paused: false));
  final levels = StreamController<AudioLevels>.broadcast();
  @override
  Stream<AudioLevels> get audioLevels => levels.stream;
  @override
  List<MediaTrack> get audioTracks => const [];

  @override
  final musicMode = ValueNotifier(true);

  @override
  List<MediaTrack> get subtitleTracks => const [];
  @override
  double seekStep = seekSteps.first;
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}

  /// Names of the actions the UI called.
  final calls = <String>[];
  @override
  Future<void> playPause() async => calls.add('playPause');
  @override
  Future<void> next() async => calls.add('next');
  @override
  Future<void> previous() async => calls.add('previous');
  @override
  Future<void> seekTo(double seconds) async =>
      calls.add('seekTo ${seconds.round()}');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PlayerState fakeState({required bool paused, double position = 1}) =>
    PlayerState(
      position: position,
      duration: 100,
      paused: paused,
      idle: false,
      buffering: false,
      volume: 100,
      muted: false,
      speed: 1,
      subtitlesVisible: true,
      videoWidth: 0,
      videoHeight: 0,
      title: '',
      tracks: const [],
      isMusic: true,
      music: const MusicInfo(
        title:
            'A rather long song title that has to wrap or be cut off somewhere',
        artist: 'Artist',
        album: 'Album',
        date: '2020',
        genre: 'Pop',
      ),
    );
