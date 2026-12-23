import 'package:flutter/material.dart';

import '../player/equalizer_controller.dart';
import '../player/equalizer_presets.dart';

/// e.g. "250" or "16k".
String _formatFrequency(double hz) =>
    hz >= 1000 ? '${(hz / 1000).round()}k' : '${hz.round()}';

/// e.g. "+3.5", "-12" or "0".
String _formatGain(double gain) {
  final text = gain == gain.roundToDouble()
      ? '${gain.toInt()}'
      : gain.toStringAsFixed(1);
  return gain > 0 ? '+$text' : text;
}

/// Graphic equalizer with one vertical slider per band. Fills its parent.
class EqualizerView extends StatelessWidget {
  const EqualizerView({super.key, required this.equalizer});

  final EqualizerController equalizer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerHigh.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        // Sliders keep the focus after a drag and would then swallow the arrow
        // keys, which seek and change the volume everywhere else.
        child: ExcludeFocus(
          child: ListenableBuilder(
            listenable: equalizer,
            builder: (context, _) {
              final gains = equalizer.gains;
              return Column(
                children: [
                  SizedBox(
                    height: 32,
                    child: LayoutBuilder(
                      builder: (context, constraints) => Row(
                        children: [
                          const SizedBox(width: 8),
                          Icon(
                            Icons.equalizer_rounded,
                            size: 18,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          // The icon has to do when there is no room.
                          if (constraints.maxWidth >= 290)
                            Text(
                              'Equalizer',
                              style: theme.textTheme.labelLarge,
                            ),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: _PresetMenu(equalizer: equalizer),
                            ),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: equalizer.isFlat
                                ? null
                                : equalizer.reset,
                            child: const Text('Reset'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (band, gain) in gains.indexed)
                          Expanded(
                            child: _Band(
                              frequency: equalizer.frequencies[band],
                              gain: gain,
                              maxGain: equalizer.maxGain,
                              onChanged: (value) =>
                                  equalizer.setGain(band, value),
                              onChangeEnd: equalizer.save,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Shows the current preset, or "Custom" once a band was moved by hand.
class _PresetMenu extends StatelessWidget {
  const _PresetMenu({required this.equalizer});

  static const _custom = 'Custom';

  final EqualizerController equalizer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = equalizer.preset ?? _custom;
    return PopupMenuButton<String>(
      tooltip: 'Equalizer preset',
      initialValue: selected,
      constraints: const BoxConstraints(minWidth: 200, maxHeight: 420),
      onSelected: (name) => equalizer.select(name == _custom ? null : name),
      itemBuilder: (context) => [
        CheckedPopupMenuItem(
          value: _custom,
          // Nothing to go back to before the first change by hand.
          enabled: equalizer.hasCustom,
          checked: selected == _custom,
          child: const Text(_custom),
        ),
        for (final name in equalizerPresets.keys)
          CheckedPopupMenuItem(
            value: name,
            checked: selected == name,
            child: Text(name),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                selected,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            Icon(
              Icons.arrow_drop_down_rounded,
              size: 20,
              color: theme.colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }
}

class _Band extends StatelessWidget {
  const _Band({
    required this.frequency,
    required this.gain,
    required this.maxGain,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final double frequency;
  final double gain;
  final double maxGain;
  final ValueChanged<double> onChanged;
  final VoidCallback onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        _label(
          _formatGain(gain),
          gain == 0 ? colors.onSurfaceVariant : colors.primary,
        ),
        Expanded(
          child: RotatedBox(
            quarterTurns: 3,
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 3,
                // Both sides look the same, the middle is neutral.
                activeTrackColor: colors.outlineVariant,
                inactiveTrackColor: colors.outlineVariant,
                thumbColor: gain == 0
                    ? colors.onSurfaceVariant
                    : colors.primary,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                tickMarkShape: SliderTickMarkShape.noTickMark,
                showValueIndicator: ShowValueIndicator.never,
              ),
              child: Slider(
                value: gain,
                min: -maxGain,
                max: maxGain,
                // Half dB steps, which also makes 0 easy to hit.
                divisions: (maxGain * 4).round(),
                semanticFormatterCallback: (value) =>
                    '${_formatFrequency(frequency)} hertz, '
                    '${_formatGain(value)} decibel',
                onChanged: onChanged,
                onChangeEnd: (_) => onChangeEnd(),
              ),
            ),
          ),
        ),
        _label(_formatFrequency(frequency), colors.onSurfaceVariant),
      ],
    );
  }

  /// Shrinks instead of overflowing, narrow windows leave ~30 px per band.
  Widget _label(String text, Color color) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, style: TextStyle(fontSize: 11, color: color)),
  );
}
