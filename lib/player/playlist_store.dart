import 'dart:async';

import 'json_file.dart';
import 'playlist.dart';

/// Keeps the playlist (files, order, subtitles, current item and shuffle) on
/// disk. Tags and durations are read again on every start, the files may have
/// changed.
class PlaylistStore {
  PlaylistStore(this._playlist, this._file) {
    _restore();
    _playlist.addListener(_onChanged);
  }

  static Future<PlaylistStore> open(PlaylistController playlist) async =>
      PlaylistStore(playlist, await JsonFile.open('playlist.json'));

  /// The playlist changes a lot while details come in, save at most this often.
  static const _saveDelay = Duration(milliseconds: 300);

  final PlaylistController _playlist;
  final JsonFile _file;
  Timer? _timer;

  void _restore() {
    final values = _file.values;
    if (values['items'] case final List<Object?> saved) {
      final items = [
        for (final item in saved)
          if (item case {'uri': final String uri})
            (
              uri: uri,
              subtitles: [
                if (item['subtitles'] case final List<Object?> subtitles)
                  ...subtitles.whereType<String>(),
              ],
            ),
      ];
      final current = values['current'];
      _playlist.restore(
        items,
        current: current is int ? current : null,
        shuffle: values['shuffle'] == true,
      );
    }
  }

  // Not restarted by further changes, a steady stream of them would keep it
  // from ever saving.
  void _onChanged() => _timer ??= Timer(_saveDelay, save);

  Future<void> save() {
    _timer?.cancel();
    _timer = null;
    final items = _playlist.items;
    final current = items.indexWhere((item) => item.id == _playlist.currentId);
    _file.values
      ..['items'] = [
        for (final item in items)
          {
            'uri': item.uri,
            if (item.subtitles.isNotEmpty) 'subtitles': [...item.subtitles],
          },
      ]
      ..['current'] = current < 0 ? null : current
      ..['shuffle'] = _playlist.shuffle;
    return _file.save();
  }

  /// Saves pending changes. Call before the playlist is disposed.
  void dispose() {
    _playlist.removeListener(_onChanged);
    if (_timer != null) save();
  }
}
