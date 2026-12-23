import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Small JSON file with settings that survive a restart.
class SettingsStore {
  SettingsStore._(this._file, this._values);

  /// Null when the platform has no known place for it, settings then only last
  /// until the app closes.
  final File? _file;
  final Map<String, Object?> _values;

  /// Writes happen one after another so the newest values always win.
  Future<void> _pendingWrite = Future.value();

  /// Settings that are never written to disk, for tests.
  @visibleForTesting
  SettingsStore.inMemory() : this._(null, {});

  static const _equalizerKey = 'equalizer';
  static const _customEqualizerKey = 'equalizerCustom';
  static const _waveStyleKey = 'waveStyle';
  static const _wavePaletteKey = 'wavePalette';

  /// Never fails: a missing or broken file means default settings.
  static Future<SettingsStore> load() async {
    final path = _settingsPath();
    if (path == null) return SettingsStore._(null, {});
    final file = File(path);
    try {
      if (await file.exists()) {
        final values = jsonDecode(await file.readAsString());
        if (values is Map<String, Object?>) {
          return SettingsStore._(file, values);
        }
      }
    } on Exception catch (e) {
      debugPrint('Cannot read settings, using defaults: $e');
    }
    return SettingsStore._(file, {});
  }

  static String? _settingsPath() {
    final env = Platform.environment;
    final home = env['HOME'];
    String? directory;
    if (Platform.isLinux) {
      final config = env['XDG_CONFIG_HOME'];
      directory = config != null && config.isNotEmpty
          ? config
          : (home == null ? null : '$home/.config');
    } else if (Platform.isMacOS || Platform.isIOS) {
      directory = home == null ? null : '$home/Library/Application Support';
    } else if (Platform.isWindows) {
      directory = env['APPDATA'];
    }
    return directory == null ? null : '$directory/lplayer/settings.json';
  }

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
    return _write();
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
    return _write();
  }

  Future<void> _write() {
    final file = _file;
    if (file == null) return Future.value();
    final content = jsonEncode(_values);
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await file.parent.create(recursive: true);
        // Rename is atomic, a crash can't leave a half written file behind.
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(content, flush: true);
        await temp.rename(file.path);
      } on FileSystemException catch (e) {
        debugPrint('Cannot save settings: $e');
      }
    });
  }
}
