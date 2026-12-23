import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';

import 'package:flutter/foundation.dart';
import 'package:irondash_engine_context/irondash_engine_context.dart';

import '../src/rust/api/player.dart';
import 'equalizer_controller.dart';
import 'json_file.dart';
import 'lyrics_controller.dart';
import 'playlist.dart';
import 'playlist_store.dart';
import 'rendering_settings.dart';
import 'settings_store.dart';
import 'visualizer_settings.dart';

const seekSteps = [10.0, 5.0, 2.0, 1.0, 0.5];
const speedSteps = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0, 4.0];

/// Volume the mute button jumps to when the volume was dragged down to 0.
const _unmuteVolume = 50.0;

/// Glue between the Rust player and the playlist: auto advances on end of
/// file, routes dropped files and exposes simple actions to the UI.
class PlayerController extends ChangeNotifier {
  PlayerController._(this._player, SettingsStore settings) {
    equalizer = EqualizerController(
      frequencies: equalizerFrequencies(),
      maxGain: equalizerMaxGain(),
      settings: settings,
      apply: (gains) => _run(() => _player.setEqualizer(gains: gains)),
    );
    visualizer = VisualizerSettings(settings);
    rendering = RenderingSettings(settings, gpuActive: _player.gpuRendering);
    final folder = JsonFile.appFolder();
    lyrics = LyricsController(
      settings,
      folder: folder == null ? null : '$folder/lyrics',
    );
    _events = _player.events().listen(_onEvent);
    playlist.addListener(_updateMusicMode);
  }

  static Future<PlayerController> create() async {
    final engineHandle = await EngineContext.instance.getEngineHandle();
    final settings = await SettingsStore.load();
    final player = await createPlayer(
      engineHandle: engineHandle,
      softwareRendering: settings.softwareRendering,
    );
    final controller = PlayerController._(player, settings);
    await controller.equalizer.restore();
    controller._playlistStore = await PlaylistStore.open(controller.playlist);
    controller._probe(controller.playlist.items);
    return controller;
  }

  final LPlayer _player;
  late final StreamSubscription<PlayerEvent> _events;
  final playlist = PlaylistController();
  PlaylistStore? _playlistStore;
  late final EqualizerController equalizer;
  late final VisualizerSettings visualizer;
  late final LyricsController lyrics;
  late final RenderingSettings rendering;

  /// Loudness per frequency band while music plays, for the visualizer.
  late final Stream<AudioLevels> audioLevels = _player
      .audioLevels()
      .asBroadcastStream();

  /// Latest state from mpv, null until the first event arrives.
  final state = ValueNotifier<PlayerState?>(null);

  /// True while the current playlist item is music. Stays true between two
  /// songs and while stopped, so the music view doesn't flicker.
  ValueListenable<bool> get musicMode => _musicMode;
  final _musicMode = ValueNotifier(false);

  void _updateMusicMode() {
    _musicMode.value =
        playlist.current != null && (state.value?.isMusic ?? false);
  }

  Future<void> _probing = Future.value();
  var _disposed = false;

  final _messages = StreamController<String>.broadcast();

  /// Errors and hints to show to the user.
  Stream<String> get messages => _messages.stream;

  int get textureId => _player.textureId;

  /// Version of the loaded libmpv, e.g. "mpv 0.40.0".
  String get mpvVersion => _player.mpvVersion;

  double _seekStep = seekSteps.first;
  double get seekStep => _seekStep;
  set seekStep(double value) {
    _seekStep = value;
    notifyListeners();
  }

  void _onEvent(PlayerEvent event) {
    state.value = event.state;
    _updateMusicMode();
    switch (event.kind) {
      case PlayerEventKind.endOfFile:
        next();
      case PlayerEventKind.error:
        final title = playlist.current?.title ?? 'file';
        _messages.add(
          'Failed to play $title: ${event.message ?? 'unknown error'}',
        );
        next();
      case PlayerEventKind.fileLoaded:
        // Streams are not probed, their duration is known only now.
        final item = playlist.current;
        if (item != null && item.duration == null) {
          playlist.setDetails({
            item.uri: (duration: event.state.duration, music: null),
          });
        }
        if (item != null && event.state.isMusic) {
          lyrics.load(
            Song.of(item.uri, event.state.music, event.state.duration),
          );
        } else {
          lyrics.clear();
        }
      case PlayerEventKind.stateChanged:
        break;
    }
  }

  /// Runs a player call and reports failures instead of throwing.
  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      _messages.add(e.toString());
    }
  }

  Future<void> playItem(MediaItem item) async {
    playlist.currentId = item.id;
    await _run(() => _player.open(uri: item.uri, subtitles: item.subtitles));
  }

  /// Plays the next item, or stops at the end of the list.
  Future<void> next() async {
    final item = playlist.nextItem;
    if (item == null) {
      await stop();
      // Pressing play after the list finished starts over from the top.
      playlist.currentId = null;
      return;
    }
    await playItem(item);
  }

  Future<void> previous() async {
    // Like most players: restart the current file unless we are at its start.
    if ((state.value?.position ?? 0) > 3 && playlist.current != null) {
      await seekTo(0);
      return;
    }
    final item = playlist.previousItem;
    if (item != null) await playItem(item);
  }

  Future<void> playPause() async {
    final idle = state.value?.idle ?? true;
    if (!idle) return _run(_player.togglePause);
    final item = playlist.current ?? playlist.nextItem;
    if (item != null) await playItem(item);
  }

  Future<void> stop() => _run(_player.stop);

  Future<void> seekTo(double seconds) =>
      _run(() => _player.seekTo(seconds: seconds));

  Future<void> seekForward() => _run(() => _player.seekBy(seconds: _seekStep));

  Future<void> seekBackward() =>
      _run(() => _player.seekBy(seconds: -_seekStep));

  /// Moving the volume above 0 also unmutes, like most players do.
  Future<void> setVolume(double volume) => _run(() async {
    await _player.setVolume(volume: volume);
    if (volume > 0 && (state.value?.muted ?? false)) {
      await _player.setMuted(muted: false);
    }
  });

  /// mpv keeps the volume while muted, so unmuting brings it back as it was.
  Future<void> toggleMute() {
    final current = state.value;
    if (current == null) return Future.value();
    // Volume dragged down to 0 instead of muted: nothing to restore, so bring
    // some sound back.
    if (!current.muted && current.volume <= 0) {
      return setVolume(_unmuteVolume);
    }
    return _run(() => _player.setMuted(muted: !current.muted));
  }

  Future<void> setSpeed(double speed) =>
      _run(() => _player.setSpeed(speed: speed));

  Future<void> faster() {
    final speed = state.value?.speed ?? 1;
    final next = speedSteps.firstWhere(
      (s) => s > speed + 0.001,
      orElse: () => speedSteps.last,
    );
    return setSpeed(next);
  }

  Future<void> slower() {
    final speed = state.value?.speed ?? 1;
    final next = speedSteps.lastWhere(
      (s) => s < speed - 0.001,
      orElse: () => speedSteps.first,
    );
    return setSpeed(next);
  }

  List<MediaTrack> _tracks(TrackKind kind) => [
    for (final track in state.value?.tracks ?? const <MediaTrack>[])
      if (track.kind == kind) track,
  ];

  List<MediaTrack> get audioTracks => _tracks(TrackKind.audio);
  List<MediaTrack> get subtitleTracks => _tracks(TrackKind.subtitle);

  /// [id] null turns audio off.
  Future<void> selectAudioTrack(int? id) =>
      _run(() => _player.selectAudioTrack(id: id));

  /// [id] null turns subtitles off.
  Future<void> selectSubtitleTrack(int? id) => _run(() async {
    await _player.selectSubtitleTrack(id: id);
    // Picking a track should show it even if subtitles were toggled off.
    if (id != null) await _player.setSubtitlesVisible(visible: true);
  });

  Future<void> toggleSubtitles() {
    final visible = state.value?.subtitlesVisible ?? true;
    return _run(() => _player.setSubtitlesVisible(visible: !visible));
  }

  void toggleShuffle() => playlist.shuffle = !playlist.shuffle;

  /// Adds dropped files. Media goes to the playlist; subtitles are attached to
  /// [target] if given, otherwise to the item with a matching name, otherwise
  /// to the current item.
  Future<void> addPaths(List<String> dropped, {MediaItem? target}) async {
    final paths = await _expandFolders(dropped);
    final wasEmpty = playlist.isEmpty;
    final added = playlist.addAll(
      paths.where((p) => isMedia(p) || looksLikeUrl(p)),
    );

    _probe(added);

    for (final subtitle in paths.where(isSubtitle)) {
      final item =
          target ?? playlist.itemMatchingSubtitle(subtitle) ?? playlist.current;
      if (item == null) {
        _messages.add(
          'Add a video first, then drop ${fileNameOf(subtitle)} on it',
        );
        continue;
      }
      await attachSubtitle(item, subtitle);
    }

    final ignored = paths.where(
      (p) => !isMedia(p) && !isSubtitle(p) && !looksLikeUrl(p),
    );
    if (ignored.isNotEmpty) {
      _messages.add('Unsupported file: ${ignored.map(fileNameOf).join(', ')}');
    }

    // Start right away when the list was empty and nothing is playing.
    if (wasEmpty && added.isNotEmpty && (state.value?.idle ?? true)) {
      await playItem(added.first);
    }
  }

  /// Reads durations and tags of [items] in the background, one batch after
  /// another.
  void _probe(Iterable<MediaItem> items) {
    final paths = {
      for (final item in items)
        if (!item.isUrl) item.uri,
    };
    if (paths.isEmpty) return;
    _probing = _probing.then((_) async {
      // Updating the list for every single file would be slow for big lists.
      final found = <String, ({double duration, MusicInfo? music})>{};
      final sinceUpdate = Stopwatch()..start();
      // Nobody is interested anymore once the files were removed.
      bool wanted() => !_disposed && playlist.containsAnyOf(paths);
      if (!wanted()) return;
      try {
        await for (final details in probeMedia(paths: paths.toList())) {
          found[details.path] = (
            duration: details.duration,
            music: details.music,
          );
          if (sinceUpdate.elapsedMilliseconds < 100) continue;
          // Leaving the loop also stops the reader.
          if (!wanted()) return;
          playlist.setDetails(found);
          found.clear();
          sinceUpdate.reset();
        }
      } catch (e) {
        // The playlist works without details.
        debugPrint('Cannot read media details: $e');
      }
      if (!_disposed) playlist.setDetails(found);
    });
  }

  Future<void> addUrl(String url) => addPaths([url.trim()]);

  Future<void> pickFiles() async {
    final files = await openFiles(
      acceptedTypeGroups: [
        XTypeGroup(
          label: 'Media and subtitles',
          extensions: [
            ...videoExtensions,
            ...audioExtensions,
            ...subtitleExtensions,
          ],
        ),
        const XTypeGroup(label: 'All files'),
      ],
    );
    await addPaths([for (final file in files) file.path]);
  }

  Future<void> pickFolder() async {
    final folder = await getDirectoryPath();
    if (folder != null) await addPaths([folder]);
  }

  /// Lets the user pick subtitle files for the current item.
  Future<void> pickSubtitles() async {
    final item = playlist.current;
    if (item == null) {
      _messages.add('Play something first, then load its subtitles');
      return;
    }
    final files = await openFiles(
      acceptedTypeGroups: [
        XTypeGroup(label: 'Subtitles', extensions: subtitleExtensions.toList()),
      ],
    );
    for (final file in files) {
      await attachSubtitle(item, file.path);
    }
  }

  /// Replaces folders with the media and subtitle files inside them.
  Future<List<String>> _expandFolders(List<String> paths) async {
    final result = <String>[];
    for (final path in paths) {
      if (looksLikeUrl(path) || !await FileSystemEntity.isDirectory(path)) {
        result.add(path);
        continue;
      }
      try {
        final files = await Directory(path)
            .list(recursive: true)
            .where((entry) => entry is File)
            .map((entry) => entry.path)
            .where((p) => isMedia(p) || isSubtitle(p))
            .toList();
        result.addAll(files..sort());
      } on FileSystemException catch (e) {
        _messages.add('Cannot read folder $path: ${e.message}');
      }
    }
    return result;
  }

  Future<void> attachSubtitle(MediaItem item, String path) async {
    playlist.attachSubtitle(item.id, path);
    final playing = !(state.value?.idle ?? true);
    if (playing && playlist.currentId == item.id) {
      await _run(() => _player.addSubtitle(path: path));
    }
    _messages.add('Subtitle ${fileNameOf(path)} added to ${item.title}');
  }

  Future<void> remove(MediaItem item) async {
    if (playlist.currentId == item.id) await stop();
    playlist.remove(item.id);
  }

  @override
  void dispose() {
    _disposed = true;
    _events.cancel();
    _messages.close();
    state.dispose();
    _musicMode.dispose();
    equalizer.dispose();
    visualizer.dispose();
    lyrics.dispose();
    rendering.dispose();
    _playlistStore?.dispose();
    playlist.dispose();
    _player.dispose();
    super.dispose();
  }
}
