import 'package:flutter_test/flutter_test.dart';
import 'package:lplayer/player/json_file.dart';
import 'package:lplayer/player/playlist.dart';
import 'package:lplayer/player/playlist_store.dart';
import 'package:lplayer/src/rust/api/player.dart';

void main() {
  test('playlist survives a restart', () async {
    final file = JsonFile.inMemory();
    final playlist = PlaylistController();
    final store = PlaylistStore(playlist, file);
    playlist.addAll(['/a.mp3', '/b.mp4', 'https://x.io/c.mp3', '/d.mp3']);
    playlist.reorder(3, 0);
    playlist.attachSubtitle(playlist.items[2].id, '/b.srt');
    playlist.currentId = playlist.items[2].id;
    playlist.shuffle = true;
    await store.save();

    final restored = PlaylistController();
    PlaylistStore(restored, file);
    expect(restored.items.map((item) => item.uri), [
      '/d.mp3',
      '/a.mp3',
      '/b.mp4',
      'https://x.io/c.mp3',
    ]);
    expect(restored.current!.uri, '/b.mp4');
    expect(restored.current!.subtitles, ['/b.srt']);
    expect(restored.shuffle, isTrue);

    // Shuffle goes on with everything else, each once.
    final visited = {restored.currentId};
    for (var next = restored.nextItem; next != null; next = restored.nextItem) {
      expect(visited.add(next.id), isTrue);
      restored.currentId = next.id;
    }
    expect(visited, hasLength(4));
  });

  test('changes are saved by themselves, a cleared list stays empty', () async {
    final file = JsonFile.inMemory();
    final playlist = PlaylistController();
    PlaylistStore(playlist, file);
    playlist.addAll(['/a.mp3']);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(file.values['items'], hasLength(1));
    playlist.clear();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(file.values['items'], isEmpty);
  });

  test('damaged values are ignored', () {
    final file = JsonFile.inMemory();
    file.values
      ..['items'] = [
        5,
        {'uri': 7},
        {
          'uri': '/a.mp3',
          'subtitles': [1, '/a.srt'],
        },
      ]
      ..['current'] = 99
      ..['shuffle'] = 'x';
    final playlist = PlaylistController();
    PlaylistStore(playlist, file);
    expect(playlist.items.single.subtitles, ['/a.srt']);
    expect(playlist.current, isNull);
    expect(playlist.shuffle, isFalse);
  });

  test('stays fast with a huge list', () {
    final playlist = PlaylistController();
    final uris = [for (var i = 0; i < 20000; i++) '/music/$i.mp3'];
    final watch = Stopwatch()..start();
    playlist.addAll(uris);
    for (var i = 0; i < 100; i++) {
      playlist.setDetails({
        for (final uri in uris.skip(i * 200).take(200))
          uri: (duration: 60, music: const MusicInfo()),
      });
    }
    expect(playlist.totalDuration, 20000 * 60);
    expect(watch.elapsedMilliseconds, lessThan(2000));
  });
}
