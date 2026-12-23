import 'dart:math';

import 'package:flutter/material.dart';

import '../player/player_controller.dart';
import 'cover_art.dart';
import 'equalizer_view.dart';
import 'lyrics_view.dart';
import 'visualizer.dart';

/// Shown instead of the video for audio files: cover art, lyrics, tags, spectrum
/// bars and equalizer. The equalizer always sits right below the bars, everything else
/// moves around to fit the available space.
class MusicView extends StatelessWidget {
  const MusicView({
    super.key,
    required this.controller,
    this.controlsOverlap = false,
  });

  final PlayerController controller;

  /// True when the controls float over the bottom of this view.
  final bool controlsOverlap;

  /// Smallest height the compact layout fits in, below that it scrolls.
  static const _minHeight = 330.0;

  /// Stops the content from getting lost on huge screens.
  static const _maxContentWidth = 1400.0;

  /// Embedded covers are often small and get blurry when they are scaled up.
  static const _maxCover = 240.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              colors.primary.withValues(alpha: 0.16),
              colors.surfaceContainerLowest,
            ),
            colors.surfaceContainerLowest,
          ],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // The controls wrap onto more lines when they are narrow.
          final inset = !controlsOverlap
              ? 0.0
              : constraints.maxWidth >= 960
              ? 116.0
              : 196.0;
          final size = Size(
            min(constraints.maxWidth, _maxContentWidth),
            constraints.maxHeight - inset,
          );
          final fits = size.height >= _minHeight;
          final content = SizedBox(
            width: size.width,
            height: fits ? size.height : _minHeight,
            child: _buildContent(size),
          );
          return Padding(
            padding: EdgeInsets.only(bottom: inset),
            child: Center(
              child: fits ? content : SingleChildScrollView(child: content),
            ),
          );
        },
      ),
    );
  }

  Widget _buildContent(Size size) {
    final landscape = size.width >= size.height * 1.1;
    if (landscape && size.width >= 720 && size.height >= 400) {
      return _buildWide(size);
    }
    if (size.height >= 640) {
      return size.width >= 520 ? _buildHalf(size) : _buildTall(size);
    }
    return _buildCompact(size);
  }

  Widget get _visualizer => Visualizer(controller: controller);
  Widget get _lyrics => LyricsView(controller: controller);
  Widget get _equalizer => EqualizerView(equalizer: controller.equalizer);

  /// Cover and lyrics on the left, everything else next to them. Both sides use
  /// the full height, so they start and end at the same line.
  Widget _buildWide(Size size) {
    final padding = size.width >= 1000 ? 40.0 : 24.0;
    final width = size.width * 0.42;
    final height = size.height - padding * 2;
    final cover = min(height * 0.4, _maxCover);
    return Padding(
      padding: EdgeInsets.all(padding),
      child: Row(
        children: [
          SizedBox(
            width: width,
            child: Column(
              children: [
                SizedBox.square(
                  dimension: cover,
                  child: CoverArt(controller: controller),
                ),
                const SizedBox(height: 16),
                Expanded(child: _lyrics),
              ],
            ),
          ),
          SizedBox(width: padding),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Tags(controller: controller, large: size.height >= 480),
                const SizedBox(height: 16),
                Expanded(child: _visualizer),
                const SizedBox(height: 16),
                SizedBox(height: max(height * 0.38, 160), child: _equalizer),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// For windows on half of the screen: cover and tags on the left, lyrics next
  /// to them, everything else below.
  Widget _buildHalf(Size size) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: min(size.width * 0.36, _maxCover),
                  child: Column(
                    children: [
                      // Gets smaller when the tags need the height.
                      Flexible(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: CoverArt(controller: controller),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _Tags(
                        controller: controller,
                        large: true,
                        centered: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(child: _lyrics),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(height: size.height * 0.18, child: _visualizer),
          const SizedBox(height: 16),
          SizedBox(height: 190, child: _equalizer),
        ],
      ),
    );
  }

  /// Everything stacked and centered, the lyrics take what is left.
  Widget _buildTall(Size size) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: min(80 + (size.height - 640) * 0.3, _maxCover),
            child: CoverArt(controller: controller),
          ),
          const SizedBox(height: 12),
          Expanded(child: _lyrics),
          const SizedBox(height: 12),
          _Tags(controller: controller, large: true, centered: true),
          const SizedBox(height: 16),
          SizedBox(height: size.height * 0.14, child: _visualizer),
          const SizedBox(height: 16),
          SizedBox(height: 190, child: _equalizer),
        ],
      ),
    );
  }

  /// Small cover beside the tags, for when height is scarce.
  Widget _buildCompact(Size size) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 80,
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 80,
                  child: CoverArt(controller: controller),
                ),
                const SizedBox(width: 12),
                Expanded(
                  // Large system fonts may need more than the cover's height.
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.centerLeft,
                      minHeight: 0,
                      maxHeight: double.infinity,
                      child: _Tags(controller: controller, large: false),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Lower than this there is no room for lyrics.
          if (size.height >= 400) ...[
            const SizedBox(height: 12),
            SizedBox(height: 44 + (size.height - 400) * 0.6, child: _lyrics),
          ],
          const SizedBox(height: 12),
          Expanded(child: _visualizer),
          const SizedBox(height: 12),
          SizedBox(height: 160, child: _equalizer),
        ],
      ),
    );
  }
}

class _Tags extends StatelessWidget {
  const _Tags({
    required this.controller,
    required this.large,
    this.centered = false,
  });

  final PlayerController controller;
  final bool large;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([controller.state, controller.playlist]),
      builder: (context, _) {
        final music = controller.state.value?.music;
        final title = music?.title ?? controller.playlist.current?.title ?? '';
        final details = [
          ?music?.date,
          ?music?.genre,
          ?controller.audioTracks
              .where((track) => track.selected)
              .firstOrNull
              ?.codec
              ?.toUpperCase(),
        ].join(' · ');

        Widget line(String text, TextStyle? style, {int maxLines = 1}) => Text(
          text,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: style,
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: centered
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            line(
              title,
              (large
                      ? theme.textTheme.headlineSmall
                      : theme.textTheme.titleMedium)
                  ?.copyWith(fontWeight: FontWeight.w600),
              maxLines: large ? 2 : 1,
            ),
            if (music?.artist case final artist?)
              line(
                artist,
                (large
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.bodyMedium)
                    ?.copyWith(color: colors.primary),
              ),
            if (music?.album case final album?)
              line(
                album,
                theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            if (details.isNotEmpty)
              line(
                details,
                theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
          ],
        );
      },
    );
  }
}
