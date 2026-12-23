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
  static const _onlineLyricsKey = 'onlineLyrics';
  static const _lyricsDelaysKey = 'lyricsDelays';
  static const _softwareRenderingKey = 'softwareRendering';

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

  /// Whether lyrics may be searched on the internet.
  bool get onlineLyrics => _values[_onlineLyricsKey] != false;

  Future<void> saveOnlineLyrics(bool value) {
    _values[_onlineLyricsKey] = value;
    return _file.save();
  }

  /// Whether video is rendered without the GPU, read when the app starts.
  bool get softwareRendering => _values[_softwareRenderingKey] == true;

  Future<void> saveSoftwareRendering(bool value) {
    _values[_softwareRenderingKey] = value;
    return _file.save();
  }

  /// Seconds the lyrics of the file [uri] are shown later than they say.
  double lyricsDelay(String uri) {
    final delays = _values[_lyricsDelaysKey];
    final delay = delays is Map ? delays[uri] : null;
    return delay is num ? delay.toDouble() : 0;
  }

  Future<void> saveLyricsDelay(String uri, double delay) {
    final saved = _values[_lyricsDelaysKey];
    final delays = <String, Object?>{
      if (saved is Map<String, Object?>) ...saved,
    };
    if (delay == 0) {
      delays.remove(uri);
    } else {
      delays[uri] = delay;
    }
    _values[_lyricsDelaysKey] = delays;
    return _file.save();
  }
}
