import 'dart:io';

import 'package:flutter/foundation.dart';

import 'settings_store.dart';

/// How video gets rendered. A change is saved right away but only used by the
/// next start, mpv can't swap its renderer while it runs.
class RenderingSettings extends ChangeNotifier {
  RenderingSettings(
    this._settings, {
    required this.gpuActive,
    bool? selectable,
    bool? forcedSoftware,
  }) : _software = _settings.softwareRendering,
       _startedWith = _settings.softwareRendering,
       selectable = selectable ?? Platform.isLinux,
       forcedSoftware =
           forcedSoftware ?? Platform.environment['LPLAYER_RENDERER'] == 'sw';

  final SettingsStore _settings;

  /// What is used right now. Can be false without the user asking for it, when
  /// the GPU doesn't work.
  final bool gpuActive;

  /// Only Linux has a GPU renderer to choose.
  final bool selectable;

  /// `LPLAYER_RENDERER=sw` wins over the choice of the user.
  final bool forcedSoftware;

  final bool _startedWith;

  bool _software;
  bool get software => _software;
  set software(bool value) {
    if (value == _software) return;
    _software = value;
    notifyListeners();
    _settings.saveSoftwareRendering(value);
  }

  bool get needsRestart => !forcedSoftware && _software != _startedWith;

  String get activeName => gpuActive ? 'GPU (OpenGL ES)' : 'Software (CPU)';
}
