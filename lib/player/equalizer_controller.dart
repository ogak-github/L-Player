import 'package:flutter/foundation.dart';

import 'equalizer_presets.dart';
import 'settings_store.dart';

/// Gains of the graphic equalizer. Flat by default, the user's changes are
/// saved and come back on the next start.
class EqualizerController extends ChangeNotifier {
  EqualizerController({
    required this.frequencies,
    required this.maxGain,
    required SettingsStore settings,
    required Future<void> Function(List<double> gains) apply,
  }) : _settings = settings,
       _apply = apply {
    List<double>? clamped(List<double>? gains) =>
        gains?.map((gain) => gain.clamp(-maxGain, maxGain)).toList();

    final bands = frequencies.length;
    _gains = clamped(settings.equalizer(bands)) ?? List.filled(bands, 0.0);
    _custom = clamped(settings.customEqualizer(bands));
    if (preset == null) _custom = _gains;
  }

  /// Center frequency of every band in Hz.
  final List<double> frequencies;

  /// Largest boost or cut in dB.
  final double maxGain;

  final SettingsStore _settings;

  /// Hands the gains to the player.
  final Future<void> Function(List<double> gains) _apply;

  late List<double> _gains;

  /// Last gains set by hand, so trying a preset doesn't lose them.
  List<double>? _custom;

  List<double> get gains => List.unmodifiable(_gains);
  bool get isFlat => _gains.every((gain) => gain == 0);

  bool get hasCustom => _custom != null;

  /// Name of the preset with exactly the current gains, null when the user
  /// changed something by hand.
  String? get preset {
    for (final MapEntry(key: name, value: gains) in equalizerPresets.entries) {
      if (listEquals(gains, _gains)) return name;
    }
    return null;
  }

  /// Switches to a preset, or back to the user's own gains with null.
  Future<void> select(String? preset) async {
    final gains = preset == null ? _custom : equalizerPresets[preset];
    if (gains == null) return;
    await _set(gains);
    await save();
  }

  /// Sends the restored gains to the player, call once before playing.
  Future<void> restore() => _apply(gains);

  /// Audible right away. Call [save] once the user lets go of the slider.
  Future<void> setGain(int band, double gain) {
    // Build a new list, the old one may still be on its way to the player.
    final gains = [..._gains]..[band] = gain.clamp(-maxGain, maxGain);
    final applied = _set(gains);
    if (preset == null) _custom = gains;
    return applied;
  }

  Future<void> save() => _settings.saveEqualizer(gains, custom: _custom);

  Future<void> reset() => select('Flat');

  Future<void> _set(List<double> gains) {
    if (listEquals(gains, _gains)) return Future.value();
    _gains = gains;
    notifyListeners();
    return _apply(gains);
  }
}
