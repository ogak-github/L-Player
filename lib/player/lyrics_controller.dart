import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../src/rust/api/player.dart';
import 'lrclib.dart';
import 'lyrics.dart';
import 'playlist.dart';
import 'settings_store.dart';

/// [text] is LRC or plain text, null for instrumental songs.
typedef FoundLyrics = ({String? text, bool instrumental});

/// What is needed to find the lyrics of a file.
class Song {
  const Song({
    required this.uri,
    required this.duration,
    this.title,
    this.artist,
  });

  /// Files without tags are often named `Artist - Title`.
  factory Song.of(String uri, MusicInfo music, double duration) {
    var (title, artist) = (music.title, music.artist);
    if (!looksLikeUrl(uri) && (title == null || artist == null)) {
      final name = _withoutExtension(fileNameOf(uri))
          // Track number.
          .replaceFirst(RegExp(r'^\d{1,3}\s*[.-]\s*'), '');
      final dash = name.indexOf(' - ');
      if (dash > 0) {
        artist ??= name.substring(0, dash).trim();
        title ??= name.substring(dash + 3).trim();
      }
    }
    return Song(uri: uri, duration: duration, title: title, artist: artist);
  }

  final String uri;

  /// In seconds, 0 when unknown.
  final double duration;
  final String? title;
  final String? artist;

  /// Whether enough is known to search for it.
  bool get searchable =>
      (title ?? '').isNotEmpty && (artist ?? '').isNotEmpty && duration > 0;

  /// Readable, so the user can find and fix a downloaded file.
  String get _cacheName {
    final name = '$artist - $title'.replaceAll(
      RegExp(r'[/\\:*?"<>|\x00-\x1f]'),
      '_',
    );
    // File systems allow 255 bytes, a character takes up to three.
    final short = name.length > 75 ? name.substring(0, 75) : name;
    return '$short (${duration.round()}).lrc';
  }
}

String _withoutExtension(String path) {
  final dot = path.lastIndexOf('.');
  return dot <= path.lastIndexOf('/') + 1 ? path : path.substring(0, dot);
}

enum LyricsStatus {
  /// No song, or [LyricsController.lyrics] has them.
  ready,
  loading,
  notFound,
  instrumental,

  /// Only the internet could have them, but the user turned that off.
  turnedOff,

  /// The lyrics server can't be reached at all.
  noInternet,

  /// The lyrics server answers with an error, or not in time.
  serverError,
}

/// Finds the lyrics of the current song: next to the file, in earlier
/// downloads, then online.
class LyricsController extends ChangeNotifier {
  LyricsController(this._settings, {this.search = searchLrclib, String? folder})
    : _folder = folder;

  final SettingsStore _settings;
  final Future<FoundLyrics?> Function(Song song) search;

  /// Keeps downloads, null to not keep them.
  final String? _folder;

  Song? _song;

  /// Changes with every song, answers for an earlier one are ignored.
  var _request = 0;

  Lyrics? _lyrics;
  Lyrics? get lyrics => _lyrics;

  var _status = LyricsStatus.ready;
  LyricsStatus get status => _status;

  var _delay = 0.0;

  /// Seconds the lyrics are shown later than they say, kept per file.
  double get delay => _delay;
  set delay(double value) {
    final song = _song;
    if (song == null || value == _delay) return;
    _delay = value;
    notifyListeners();
    _settings.saveLyricsDelay(song.uri, value);
  }

  bool get online => _settings.onlineLyrics;
  set online(bool value) {
    if (value == online) return;
    _settings.saveOnlineLyrics(value);
    notifyListeners();
    final song = _song;
    if (song != null && _lyrics == null) load(song);
  }

  /// Searches again after it failed.
  Future<void> retry() async {
    final song = _song;
    if (song != null) await load(song);
  }

  void clear() {
    _request++;
    _song = null;
    _delay = 0;
    _show(LyricsStatus.ready);
  }

  Future<void> load(Song song) async {
    final request = ++_request;
    _song = song;
    _delay = _settings.lyricsDelay(song.uri);
    _show(LyricsStatus.loading);

    final (status, lyrics) = await _find(song);
    if (request == _request) _show(status, lyrics);
  }

  void _show(LyricsStatus status, [Lyrics? lyrics]) {
    _status = status;
    _lyrics = lyrics;
    notifyListeners();
  }

  Future<(LyricsStatus, Lyrics?)> _find(Song song) async {
    if (!looksLikeUrl(song.uri)) {
      final lyrics = await _read('${_withoutExtension(song.uri)}.lrc');
      if (lyrics != null) return (LyricsStatus.ready, lyrics);
    }
    if (!song.searchable) return (LyricsStatus.notFound, null);

    final cached = _folder == null ? null : '$_folder/${song._cacheName}';
    if (cached != null) {
      final lyrics = await _read(cached);
      if (lyrics != null) return (LyricsStatus.ready, lyrics);
    }
    if (!online) return (LyricsStatus.turnedOff, null);

    try {
      final found = await search(song);
      final text = found?.text;
      final lyrics = text == null ? null : Lyrics.parse(text);
      if (lyrics != null) {
        if (cached != null) await _write(cached, text!);
        return (LyricsStatus.ready, lyrics);
      }
      return (
        found?.instrumental ?? false
            ? LyricsStatus.instrumental
            : LyricsStatus.notFound,
        null,
      );
    } on SocketException catch (e) {
      debugPrint('Cannot reach the lyrics server: $e');
      return (LyricsStatus.noInternet, null);
    } on Exception catch (e) {
      debugPrint('Cannot search lyrics: $e');
      return (LyricsStatus.serverError, null);
    }
  }

  static Future<Lyrics?> _read(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      // Old files are not always UTF-8, better a few odd letters than nothing.
      return Lyrics.parse(
        utf8.decode(await file.readAsBytes(), allowMalformed: true),
      );
    } on FileSystemException catch (e) {
      debugPrint('Cannot read lyrics: $e');
      return null;
    }
  }

  static Future<void> _write(String path, String text) async {
    try {
      final file = File(path);
      await file.parent.create(recursive: true);
      await file.writeAsString(text);
    } on FileSystemException catch (e) {
      debugPrint('Cannot save lyrics: $e');
    }
  }

  @override
  void dispose() {
    _request++;
    super.dispose();
  }
}
