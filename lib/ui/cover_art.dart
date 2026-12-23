import 'package:flutter/material.dart';

import '../player/player_controller.dart';
import '../src/rust/api/player.dart';

/// Cover art, or a music note for files without one. mpv treats covers as
/// video, so they show up in the video texture.
class CoverArt extends StatelessWidget {
  const CoverArt({super.key, required this.controller, this.radius = 12});

  final PlayerController controller;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PlayerState?>(
      valueListenable: controller.state,
      builder: (context, state, _) {
        final width = state?.videoWidth ?? 0;
        final height = state?.videoHeight ?? 0;
        final hasCover =
            state != null && !state.idle && width > 0 && height > 0;
        return Center(
          child: AspectRatio(
            aspectRatio: hasCover ? width / height : 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: hasCover
                  ? Texture(
                      textureId: controller.textureId,
                      filterQuality: FilterQuality.medium,
                    )
                  : const _NoCover(),
            ),
          ),
        );
      },
    );
  }
}

class _NoCover extends StatelessWidget {
  const _NoCover();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.primaryContainer, colors.tertiaryContainer],
        ),
      ),
      child: FractionallySizedBox(
        widthFactor: 0.45,
        heightFactor: 0.45,
        child: FittedBox(
          child: Icon(
            Icons.music_note_rounded,
            color: colors.onPrimaryContainer.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }
}
