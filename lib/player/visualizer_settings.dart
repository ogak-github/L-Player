import 'package:flutter/foundation.dart';

import 'settings_store.dart';

/// Shapes the visualizer can draw. The names are saved, so don't rename them.
enum WaveStyle {
  bars('Bars'),
  pulse('Pulse'),
  spikes('Spikes'),
  echo('Echo'),
  thorns('Thorns'),
  harmonic('Harmonic'),
  skyline('Skyline'),
  ripples('Ripples'),
  lava('Lava'),
  needles('Needles'),
  buzz('Buzz'),
  strings('Strings'),
  tides('Tides'),
  petals('Petals'),
  pixels('Pixels'),
  mosaic('Mosaic');

  const WaveStyle(this.label);

  final String label;
}

/// Colors of the visualizer. The names are saved, so don't rename them.
enum WavePalette {
  rainbow('Rainbow'),
  sunset('Sunset'),
  ocean('Ocean'),
  aurora('Aurora'),
  neon('Neon'),
  candy('Candy'),
  fire('Fire'),
  level('Level'),
  theme('Theme');

  const WavePalette(this.label);

  final String label;
}

/// What the visualizer looks like, saved between runs.
class VisualizerSettings extends ChangeNotifier {
  VisualizerSettings(this._settings)
    : _style =
          WaveStyle.values.asNameMap()[_settings.waveStyle] ?? WaveStyle.bars,
      _palette =
          WavePalette.values.asNameMap()[_settings.wavePalette] ??
          WavePalette.rainbow;

  final SettingsStore _settings;

  WaveStyle _style;
  WaveStyle get style => _style;
  set style(WaveStyle value) {
    if (value == _style) return;
    _style = value;
    _changed();
  }

  WavePalette _palette;
  WavePalette get palette => _palette;
  set palette(WavePalette value) {
    if (value == _palette) return;
    _palette = value;
    _changed();
  }

  void _changed() {
    notifyListeners();
    _settings.saveWave(style: _style.name, palette: _palette.name);
  }
}
