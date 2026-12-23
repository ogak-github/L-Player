import 'dart:math';

import 'package:flutter/material.dart';

import '../player/player_controller.dart';
import '../player/visualizer_settings.dart';
import 'audio_levels_animation.dart';
import 'wave_painter.dart';

/// Moves with the real audio, bass on the left and treble on the right like the
/// equalizer. Fills its parent. The button in the corner changes its look.
class Visualizer extends StatelessWidget {
  const Visualizer({super.key, required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final settings = controller.visualizer;
    return Stack(
      fit: StackFit.expand,
      children: [
        AudioLevelsAnimation(
          controller: controller,
          builder: (context, levels) => ListenableBuilder(
            listenable: settings,
            builder: (context, _) => CustomPaint(
              size: Size.infinite,
              painter: WavePainter(
                levels: levels,
                style: settings.style,
                palette: settings.palette,
                themeColor: color,
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: _LookButton(controller: controller),
        ),
      ],
    );
  }
}

/// Opens a panel with previews of all styles and colors, which move with the
/// music as well. It stays open so the user can try several.
class _LookButton extends StatelessWidget {
  const _LookButton({required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return MenuAnchor(
      style: const MenuStyle(
        padding: WidgetStatePropertyAll(EdgeInsets.all(12)),
      ),
      menuChildren: [_LookPanel(controller: controller)],
      builder: (context, menu, _) => ExcludeFocus(
        child: IconButton(
          tooltip: 'Wave style and colors',
          style: IconButton.styleFrom(
            backgroundColor: colors.surface.withValues(alpha: 0.5),
            foregroundColor: colors.onSurfaceVariant,
            fixedSize: const Size.square(28),
            minimumSize: Size.zero,
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          iconSize: 16,
          icon: const Icon(Icons.palette_outlined),
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        ),
      ),
    );
  }
}

class _LookPanel extends StatelessWidget {
  const _LookPanel({required this.controller});

  final PlayerController controller;

  VisualizerSettings get settings => controller.visualizer;

  static const _tileWidth = 88.0;
  static const _spacing = 6.0;

  /// Looks like a piece of music, for the previews while nothing plays.
  static final _sample = SmoothedLevels()
    ..values = [
      for (var i = 0; i < 24; i++)
        0.3 + 0.35 * (1 + sin(i * 1.9) * cos(i * 0.7)),
    ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // As many columns as the window has room for, at most four.
    final room = MediaQuery.sizeOf(context).width - 48;
    final columns = (room / (_tileWidth + _spacing)).floor().clamp(2, 4);

    return SizedBox(
      width: columns * (_tileWidth + _spacing) - _spacing,
      child: ExcludeFocus(
        child: AudioLevelsAnimation(
          controller: controller,
          builder: (context, live) => ListenableBuilder(
            listenable: Listenable.merge([settings, controller.state]),
            builder: (context, _) {
              final state = controller.state.value;
              final playing = state != null && !state.idle && !state.paused;
              final levels = playing ? live : _sample;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Colors', style: theme.textTheme.labelLarge),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final palette in WavePalette.values)
                        _swatch(palette, colors),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('Style', style: theme.textTheme.labelLarge),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: _spacing,
                    runSpacing: _spacing,
                    children: [
                      for (final style in WaveStyle.values)
                        _tile(style, levels, theme),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _swatch(WavePalette palette, ColorScheme colors) {
    final selected = palette == settings.palette;
    return Tooltip(
      message: palette.label,
      child: Semantics(
        button: true,
        selected: selected,
        label: palette.label,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => settings.palette = palette,
          child: Container(
            width: 30,
            height: 30,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                width: 2,
                color: selected ? colors.onSurface : Colors.transparent,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: paletteColors(palette, colors.primary),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile(WaveStyle style, SmoothedLevels levels, ThemeData theme) {
    final colors = theme.colorScheme;
    final selected = style == settings.style;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? colors.primary.withValues(alpha: 0.18)
            : colors.surfaceContainerHighest.withValues(alpha: 0.5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: selected ? colors.primary : Colors.transparent,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => settings.style = style,
          child: SizedBox(
            width: _tileWidth,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
              child: Column(
                children: [
                  CustomPaint(
                    size: const Size(_tileWidth - 16, 30),
                    painter: WavePainter(
                      levels: levels,
                      style: style,
                      palette: settings.palette,
                      themeColor: colors.primary,
                      scale: 0.4,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    style.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
