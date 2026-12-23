import 'package:flutter/foundation.dart';

import 'json_file.dart';

/// Settings that survive a restart.
class SettingsStore {
  SettingsStore._(this._file);

  /// Settings that are never written to disk, for tests.
  @visibleForTesting
  SettingsStore.inMemory() : this._(JsonFile.inMemory());

  static Future<SettingsStore> load() async =>
      SettingsStore._(await JsonFile.open('settings.json'));

  final JsonFile _file;
  Map<String, Object?> get _values => _file.values;

  static const _equalizerKey = 'equalizer';
  static const _customEqualizerKey = 'equalizerCustom';
  static const _waveStyleKey = 'waveStyle';
  static const _wavePaletteKey = 'wavePalette';

  /// Saved gains in dB, null when there are none for exactly [bands] bands.
  List<double>? equalizer(int bands) => _gains(_equalizerKey, bands);

  /// Like [equalizer], for the last gains the user set by hand.
  List<double>? customEqualizer(int bands) =>
      _gains(_customEqualizerKey, bands);

  List<double>? _gains(String key, int bands) {
    final saved = _values[key];
    if (saved is! List || saved.length != bands) return null;
    final gains = saved.whereType<num>().map((g) => g.toDouble()).toList();
    return gains.length == bands ? gains : null;
  }

  Future<void> saveEqualizer(List<double> gains, {List<double>? custom}) {
    _values[_equalizerKey] = gains;
    if (custom != null) _values[_customEqualizerKey] = custom;
    return _file.save();
  }

  String? get waveStyle => _string(_waveStyleKey);
  String? get wavePalette => _string(_wavePaletteKey);

  String? _string(String key) {
    final value = _values[key];
    return value is String ? value : null;
  }

  Future<void> saveWave({required String style, required String palette}) {
    _values[_waveStyleKey] = style;
    _values[_wavePaletteKey] = palette;
    return _file.save();
  }
}
