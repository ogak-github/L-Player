import 'dart:math';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../player/player_controller.dart';
import '../src/rust/api/player.dart';
import 'audio_levels_animation.dart';
import 'controls_bar.dart';
import 'cover_art.dart';

/// Fills the small borderless window: cover, title, main buttons and a seek bar
/// that moves with the music. Drag it anywhere to move the window, right click
/// for the window menu (always on top, close, ...).
class MiniPlayerView extends StatelessWidget {
  const MiniPlayerView({
    super.key,
    required this.controller,
    required this.onExpand,
  });

  /// Same as `kMiniWindowHeight` in `linux/runner/mini_window.h`.
  static const height = 104.0;

  final PlayerController controller;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        // The window takes a moment to shrink, don't stretch until then.
        constraints: const BoxConstraints(maxHeight: height),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => windowManager.startDragging(),
          onSecondaryTapUp: (_) => windowManager.popUpWindowMenu(),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surfaceContainer,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 10, 13, 9),
              // The window has a fixed size, so has the text. No button may keep
              // the focus, Space would press it instead of pausing.
              child: MediaQuery.withNoTextScaling(
                child: ExcludeFocus(
                  child: Column(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            SizedBox.square(
                              dimension: 48,
                              child: CoverArt(
                                controller: controller,
                                radius: 8,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: _Info(controller: controller)),
                            const SizedBox(width: 8),
                            _Buttons(
                              controller: controller,
                              onExpand: onExpand,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 22,
                        child: _SeekBars(controller: controller),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([controller.state, controller.playlist]),
      builder: (context, _) {
        final state = controller.state.value;
        final item = controller.playlist.current;
        // Tags belong to the last music file, videos don't have any.
        final music = controller.musicMode.value ? state?.music : null;
        final playing = state != null && !state.idle;
        final duration = playing ? state.duration : 0.0;

        Widget line(String text, double size, Color color) => Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: size, height: 1.25, color: color),
        );

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            line(
              music?.title ?? item?.title ?? 'L-Player',
              14,
              colors.onSurface,
            ),
            if (music?.artist case final artist?)
              line(artist, 12, colors.onSurfaceVariant),
            line(
              '${formatTime(playing ? state.position : 0)} / '
              '${duration > 0 ? formatTime(duration) : '--:--'}',
              12,
              colors.onSurfaceVariant,
            ),
          ],
        );
      },
    );
  }
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.controller, required this.onExpand});

  final PlayerController controller;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // No tooltips: they can't leave the window and would cover all of it.
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: colors.onSurfaceVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _button(Icons.skip_previous_rounded, 'Previous', controller.previous),
          const SizedBox(width: 4),
          ValueListenableBuilder<PlayerState?>(
            valueListenable: controller.state,
            builder: (context, state, _) {
              final playing = state != null && !state.idle && !state.paused;
              return IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  fixedSize: const Size.square(40),
                  minimumSize: Size.zero,
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                iconSize: 24,
                icon: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  semanticLabel: playing ? 'Pause' : 'Play',
                ),
                onPressed: controller.playPause,
              );
            },
          ),
          const SizedBox(width: 4),
          _button(Icons.skip_next_rounded, 'Next', controller.next),
          const SizedBox(width: 10),
          _button(
            Icons.open_in_full_rounded,
            'Back to the full player',
            onExpand,
            size: 17,
          ),
        ],
      ),
    );
  }

  Widget _button(
    IconData icon,
    String label,
    VoidCallback onPressed, {
    double size = 22,
  }) => IconButton(
    style: IconButton.styleFrom(
      fixedSize: const Size.square(34),
      minimumSize: Size.zero,
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    iconSize: size,
    icon: Icon(icon, semanticLabel: label),
    onPressed: onPressed,
  );
}

/// Bars that move with the music, the part of the song already played is
/// brighter. Click or drag to seek.
class _SeekBars extends StatefulWidget {
  const _SeekBars({required this.controller});

  final PlayerController controller;

  @override
  State<_SeekBars> createState() => _SeekBarsState();
}

class _SeekBarsState extends State<_SeekBars> {
  /// Where the user is dragging to, 0..=1.
  double? _dragging;

  PlayerController get _controller => widget.controller;

  double get _duration {
    final state = _controller.state.value;
    return state == null || state.idle ? 0 : state.duration;
  }

  void _seek(double fraction) {
    final duration = _duration;
    if (duration > 0) _controller.seekTo(fraction * duration);
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return LayoutBuilder(
      builder: (context, constraints) {
        double fractionAt(Offset position) =>
            (position.dx / constraints.maxWidth).clamp(0.0, 1.0);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => _seek(fractionAt(details.localPosition)),
          onHorizontalDragUpdate: (details) =>
              setState(() => _dragging = fractionAt(details.localPosition)),
          onHorizontalDragEnd: (_) {
            if (_dragging case final fraction?) _seek(fraction);
            setState(() => _dragging = null);
          },
          onHorizontalDragCancel: () => setState(() => _dragging = null),
          child: AudioLevelsAnimation(
            controller: _controller,
            builder: (context, levels) => ValueListenableBuilder<PlayerState?>(
              valueListenable: _controller.state,
              builder: (context, state, _) {
                final duration = _duration;
                final played = duration > 0 ? state!.position / duration : 0.0;
                return CustomPaint(
                  size: Size.infinite,
                  painter: _SeekBarsPainter(
                    levels: levels,
                    played: _dragging ?? played,
                    color: color,
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _SeekBarsPainter extends CustomPainter {
  const _SeekBarsPainter({
    required this.levels,
    required this.played,
    required this.color,
  }) : super(repaint: levels);

  static const _count = 58;

  final SmoothedLevels levels;

  /// How much of the song was already played, 0..=1.
  final double played;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final slot = size.width / _count;
    final width = slot * 0.55;
    final playedPaint = Paint()..color = color;
    final restPaint = Paint()..color = color.withValues(alpha: 0.35);
    for (var i = 0; i < _count; i++) {
      final level = levels.at(i / (_count - 1));
      final height = max(width, level * size.height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            i * slot + (slot - width) / 2,
            size.height - height,
            width,
            height,
          ),
          Radius.circular(width / 2),
        ),
        i < (played * _count).floor() ? playedPaint : restPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_SeekBarsPainter old) =>
      old.levels != levels || old.played != played || old.color != color;
}
