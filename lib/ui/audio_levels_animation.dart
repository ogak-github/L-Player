import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../player/player_controller.dart';
import '../src/rust/api/player.dart';

/// Turns the measured loudness of the music into a smooth animation in sync
/// with what is audible. Doesn't use the CPU while nothing plays.
class AudioLevelsAnimation extends StatefulWidget {
  const AudioLevelsAnimation({
    super.key,
    required this.controller,
    required this.builder,
  });

  final PlayerController controller;

  /// Only called on rebuilds, painters listen to the levels themselves.
  final Widget Function(BuildContext context, SmoothedLevels levels) builder;

  @override
  State<AudioLevelsAnimation> createState() => _AudioLevelsAnimationState();
}

class _AudioLevelsAnimationState extends State<AudioLevelsAnimation>
    with SingleTickerProviderStateMixin {
  /// How fast bars rise and fall, per second.
  static const _attack = 45.0;
  static const _release = 12.0;

  /// More queued frames than this means something is off (normal is ~15).
  static const _maxQueued = 200;

  late final Ticker _ticker = createTicker(_onTick);
  late final StreamSubscription<AudioLevels> _subscription;
  final _levels = SmoothedLevels();

  /// Levels arrive a bit before they are audible, they wait here.
  final _queue = Queue<AudioLevels>();
  List<double> _target = const [];

  /// mpv reports the position only now and then, in between it is estimated
  /// from the time since the last report.
  double _reportedPosition = 0;
  final _sinceReport = Stopwatch()..start();
  var _wasPlaying = false;
  Duration _lastTick = Duration.zero;

  PlayerController get _controller => widget.controller;

  bool get _playing {
    final state = _controller.state.value;
    return state != null && !state.idle && !state.paused && !state.buffering;
  }

  @override
  void initState() {
    super.initState();
    _subscription = _controller.audioLevels.listen(_onLevels);
    _controller.state.addListener(_onState);
    _onState();
  }

  @override
  void dispose() {
    _controller.state.removeListener(_onState);
    _subscription.cancel();
    _ticker.dispose();
    _levels.dispose();
    super.dispose();
  }

  void _onLevels(AudioLevels levels) {
    // Going back in time means a seek or a new song, what is queued is stale.
    if ((_queue.isNotEmpty && levels.position < _queue.last.position) ||
        _queue.length >= _maxQueued) {
      _queue.clear();
    }
    _queue.add(levels);
  }

  void _onState() {
    final position = _controller.state.value?.position ?? 0;
    final playing = _playing;
    // The clock keeps running while paused, so restart it on resume too.
    if (position != _reportedPosition || playing != _wasPlaying) {
      _reportedPosition = position;
      _sinceReport.reset();
    }
    _wasPlaying = playing;
    if (playing && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final seconds =
        (elapsed - _lastTick).inMicroseconds / Duration.microsecondsPerSecond;
    _lastTick = elapsed;

    final playing = _playing;
    if (playing) {
      final speed = _controller.state.value?.speed ?? 1;
      final waited =
          _sinceReport.elapsedMicroseconds / Duration.microsecondsPerSecond;
      // Capped so a stalled player doesn't make the bars run ahead.
      final position = _reportedPosition + min(waited, 1.0) * speed;
      while (_queue.isNotEmpty && _queue.first.position <= position) {
        _target = _queue.removeFirst().bands;
      }
    } else {
      _target = const [];
    }

    final loudest = _levels.advance(
      seconds,
      _target,
      attack: _attack,
      release: _release,
    );
    // Paused and settled: stop using the CPU until playback resumes.
    if (!playing && loudest < 0.002) _ticker.stop();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: widget.builder(context, _levels));
}

/// Smoothed levels of the bands, repaints the bars on every change. Also keeps
/// what painters need for motion of their own: a clock, peaks and the past.
class SmoothedLevels extends ChangeNotifier {
  /// How far [before] can look back, in seconds.
  static const _memory = 0.5;

  /// How fast peaks speed up while falling, per second squared.
  static const _gravity = 1.6;

  List<double> values = const [];

  /// Drives sideways motion. Almost stands still while the music is quiet, and
  /// every beat gives it a push.
  double get time => _time;
  double _time = 0;

  double _clock = 0;
  final _past = ListQueue<(double, List<double>)>();
  List<double> _peaks = const [];
  List<double> _fallSpeeds = const [];

  /// Level at [x] from 0 (bass) to 1 (treble), blends neighbouring bands.
  double at(double x) => blend(values, x);

  /// Highest recent level at [x], falls down slower than the level itself.
  double peakAt(double x) => max(at(x), blend(_peaks, x));

  /// The [values] from [seconds] ago, or the oldest ones known.
  List<double> before(double seconds) {
    var result = _past.isEmpty ? values : _past.first.$2;
    for (final (clock, levels) in _past) {
      if (clock > _clock - seconds) break;
      result = levels;
    }
    return result;
  }

  static double blend(List<double> values, double x) {
    if (values.isEmpty) return 0;
    final position = x.clamp(0.0, 1.0) * (values.length - 1);
    final index = position.floor();
    final next = min(index + 1, values.length - 1);
    return values[index] + (values[next] - values[index]) * (position - index);
  }

  /// Moves the levels towards [target] (empty means silence) and returns the
  /// loudest one, including peaks that are still falling.
  double advance(
    double seconds,
    List<double> target, {
    required double attack,
    required double release,
  }) {
    if (values.length != target.length && target.isNotEmpty) {
      values = List.filled(target.length, 0.0);
    }
    if (_peaks.length != values.length) {
      _peaks = List.of(values);
      _fallSpeeds = List.filled(values.length, 0.0);
      _past.clear();
    }
    var loudest = 0.0;
    var sum = 0.0;
    var rise = 0.0;
    for (var i = 0; i < values.length; i++) {
      final goal = target.isEmpty ? 0.0 : target[i];
      final rate = goal > values[i] ? attack : release;
      final change = (goal - values[i]) * (1 - exp(-rate * seconds));
      values[i] += change;
      rise += max(0, change);
      sum += values[i];
      _fallSpeeds[i] += _gravity * seconds;
      _peaks[i] -= _fallSpeeds[i] * seconds;
      if (_peaks[i] <= values[i]) {
        _peaks[i] = values[i];
        _fallSpeeds[i] = 0;
      }
      loudest = max(loudest, _peaks[i]);
    }
    _clock += seconds;
    if (values.isNotEmpty) {
      _time +=
          seconds * (0.1 + sum / values.length) + 0.4 * rise / values.length;
      _past.add((_clock, List.of(values)));
      while (_past.first.$1 < _clock - _memory) {
        _past.removeFirst();
      }
    }
    notifyListeners();
    return loudest;
  }
}
