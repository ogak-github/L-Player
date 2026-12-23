import 'dart:convert';
import 'dart:io';

import 'lyrics_controller.dart';

/// How far the duration may be off, in seconds. More is likely another version
/// of the song, with other times.
const _maxDifference = 3.0;

const _timeout = Duration(seconds: 15);

/// Searches lrclib.net, a free lyrics database that needs no account. Null when
/// it doesn't know the song, throws when it can't be reached.
Future<FoundLyrics?> searchLrclib(Song song) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final query = {'track_name': song.title!, 'artist_name': song.artist!};
    final exact = await _get(client, '/api/get', {
      ...query,
      'duration': '${song.duration.round()}',
    });
    final match = exact is Map<String, Object?> ? exact : null;
    if (match != null && (_text(match, 'syncedLyrics') != null)) {
      return _read(match);
    }
    // Finds different spellings, and entries with times when the exact one has
    // none.
    final results = await _get(client, '/api/search', query);
    return pickResult([
      ?match,
      if (results is List) ...results.whereType<Map<String, Object?>>(),
    ], song.duration);
  } finally {
    client.close(force: true);
  }
}

/// Best of [results] for a song of [duration] seconds: with times if possible,
/// then the closest duration.
FoundLyrics? pickResult(List<Map<String, Object?>> results, double duration) {
  double difference(Map<String, Object?> result) =>
      switch (result['duration']) {
        final num found => (found - duration).abs().toDouble(),
        _ => double.infinity,
      };
  int rank(Map<String, Object?> result) => _text(result, 'syncedLyrics') != null
      ? 0
      : _text(result, 'plainLyrics') != null
      ? 1
      : 2;

  final fitting =
      results.where((result) => difference(result) <= _maxDifference).toList()
        ..sort((a, b) {
          final byRank = rank(a).compareTo(rank(b));
          return byRank != 0 ? byRank : difference(a).compareTo(difference(b));
        });
  return fitting.isEmpty ? null : _read(fitting.first);
}

FoundLyrics? _read(Map<String, Object?> result) {
  final text = _text(result, 'syncedLyrics') ?? _text(result, 'plainLyrics');
  final instrumental = result['instrumental'] == true;
  if (text == null && !instrumental) return null;
  return (text: text, instrumental: instrumental);
}

String? _text(Map<String, Object?> result, String key) {
  final value = result[key];
  return value is String && value.trim().isNotEmpty ? value : null;
}

/// Decoded answer, null for "not found".
Future<Object?> _get(
  HttpClient client,
  String path,
  Map<String, String> query,
) async {
  Future<Object?> load() async {
    final request = await client.getUrl(Uri.https('lrclib.net', path, query));
    final response = await request.close();
    if (response.statusCode == HttpStatus.notFound) return null;
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('lrclib.net answered ${response.statusCode}');
    }
    return jsonDecode(await response.transform(utf8.decoder).join());
  }

  return load().timeout(_timeout);
}
