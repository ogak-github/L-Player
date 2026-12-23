/// One line of a song. [time] is in seconds, null when the lyrics don't tell
/// when it is sung.
typedef LyricLine = ({double? time, String text});

/// Lyrics of a song, with a time for every line or for none.
class Lyrics {
  const Lyrics._(this.lines, {required this.synced});

  /// Reads LRC (`[01:23.45]Text`). Text without any times is kept as plain
  /// lyrics. Null when there is nothing to show.
  static Lyrics? parse(String content) {
    final timed = <({double time, String text})>[];
    final plain = <String>[];
    var offset = 0.0;
    for (final raw in content.replaceFirst('\uFEFF', '').split(_lineBreak)) {
      var line = raw.trim();
      if (_offsetTag.firstMatch(line) case final tag?) {
        // Positive means the lyrics should show up earlier.
        offset = int.parse(tag[1]!) / 1000;
        continue;
      }
      if (_infoTag.hasMatch(line)) continue;
      // A line that is sung several times has several times in front.
      final times = <double>[];
      for (
        var match = _time.matchAsPrefix(line);
        match != null;
        match = _time.matchAsPrefix(line)
      ) {
        times.add(
          int.parse(match[1]!) * 60 +
              double.parse(match[2]!.replaceFirst(':', '.')),
        );
        line = line.substring(match.end).trimLeft();
      }
      final text = line.replaceAll(_wordTime, '').trim();
      plain.add(text);
      timed.addAll([for (final time in times) (time: time, text: text)]);
    }

    if (timed.any((line) => line.text.isNotEmpty)) {
      timed.sort((a, b) => a.time.compareTo(b.time));
      return Lyrics._([
        for (final (:time, :text) in timed) (time: time - offset, text: text),
      ], synced: true);
    }
    final text = plain.join('\n').trim();
    if (text.isEmpty) return null;
    return Lyrics._([
      for (final line in text.split('\n')) (time: null, text: line),
    ], synced: false);
  }

  static final _lineBreak = RegExp(r'\r\n|\r|\n');
  static final _time = RegExp(r'\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]');
  static final _wordTime = RegExp(r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>');
  static final _offsetTag = RegExp(
    r'^\[offset:\s*([+-]?\d{1,9})\s*\]$',
    caseSensitive: false,
  );

  /// `[ar:Artist]` and the like. Not every bracket, `[Chorus]` is text.
  static final _infoTag = RegExp(
    r'^\[(ar|al|ti|au|by|re|ve|length|lr|tool|#):.*\]$',
    caseSensitive: false,
  );

  final List<LyricLine> lines;
  final bool synced;

  /// Index of the line sung at [position], -1 before the first one and for
  /// plain lyrics.
  int lineAt(double position) {
    if (!synced) return -1;
    var low = 0;
    var high = lines.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (lines[middle].time! <= position) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low - 1;
  }
}
