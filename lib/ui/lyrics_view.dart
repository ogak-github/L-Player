import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../player/lyrics.dart';
import '../player/lyrics_controller.dart';
import '../player/player_controller.dart';

/// Lyrics of the current song. Lines with times follow the music and seek when
/// clicked, others are scrolled by hand. Fills its parent.
class LyricsView extends StatelessWidget {
  const LyricsView({super.key, required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.lyrics,
      builder: (context, _) {
        final lyrics = controller.lyrics.lyrics;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (lyrics != null)
              _Lines(
                // Another song starts at the top again.
                key: ObjectKey(lyrics),
                controller: controller,
                lyrics: lyrics,
                delay: controller.lyrics.delay,
              )
            else
              _Message(controller.lyrics),
            Positioned(
              top: 0,
              right: 0,
              child: _MenuButton(lyrics: controller.lyrics),
            ),
          ],
        );
      },
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.lyrics);

  final LyricsController lyrics;

  /// Lower than this the button goes beside the text.
  static const _minStackedHeight = 100.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = lyrics.status;
    final colors = theme.colorScheme;
    // Why loading failed, trying again may help then.
    final problem = switch (status) {
      LyricsStatus.noInternet => 'No internet connection',
      LyricsStatus.serverError => 'The lyrics server has a problem',
      _ => null,
    };
    final text = Text.rich(
      TextSpan(
        text: switch (status) {
          LyricsStatus.ready => '',
          LyricsStatus.loading => 'Looking for lyrics…',
          LyricsStatus.notFound => 'No lyrics found',
          LyricsStatus.instrumental => 'Instrumental',
          LyricsStatus.turnedOff => 'Online lyrics are turned off',
          LyricsStatus.noInternet ||
          LyricsStatus.serverError => "Can't load lyrics",
        },
        style: problem == null ? null : TextStyle(color: colors.onSurface),
        children: [
          if (problem != null)
            TextSpan(
              text: '\n$problem',
              style: TextStyle(
                color: colors.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ),
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: colors.onSurfaceVariant.withValues(alpha: 0.7),
      ),
    );
    return Padding(
      // Clear of the menu button.
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: LayoutBuilder(
        builder: (context, constraints) => Flex(
          direction: constraints.maxHeight >= _minStackedHeight
              ? Axis.vertical
              : Axis.horizontal,
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 4,
          children: [
            Flexible(child: text),
            if (problem != null)
              // Keeps the keyboard shortcuts working after a click.
              ExcludeFocus(
                child: TextButton.icon(
                  onPressed: lyrics.retry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Lines extends StatefulWidget {
  const _Lines({
    super.key,
    required this.controller,
    required this.lyrics,
    required this.delay,
  });

  final PlayerController controller;
  final Lyrics lyrics;
  final double delay;

  @override
  State<_Lines> createState() => _LinesState();
}

class _LinesState extends State<_Lines> {
  /// How long to leave the user alone after scrolling by hand.
  static const _followAgainAfter = Duration(seconds: 4);

  final _scroll = ScrollController();
  late final _keys = [for (final _ in widget.lyrics.lines) GlobalKey()];
  late int _current = _findCurrent();
  Timer? _browsing;
  double? _height;

  int _findCurrent() => widget.lyrics.lineAt(
    (widget.controller.state.value?.position ?? 0) - widget.delay,
  );

  @override
  void initState() {
    super.initState();
    widget.controller.state.addListener(_update);
  }

  @override
  void didUpdateWidget(_Lines old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.state.removeListener(_update);
      widget.controller.state.addListener(_update);
    }
    // Already building, no setState needed.
    final current = _findCurrent();
    if (current != _current) {
      _current = current;
      _followAfterLayout();
    }
  }

  @override
  void dispose() {
    widget.controller.state.removeListener(_update);
    _browsing?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _update() {
    final current = _findCurrent();
    if (current == _current) return;
    setState(() => _current = current);
    _followAfterLayout();
  }

  void _followAfterLayout({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow(animate: animate);
    });
  }

  /// Centers the current line, as far as the ends of the list allow.
  void _follow({bool animate = true}) {
    if (!widget.lyrics.synced || _browsing != null || !_scroll.hasClients) {
      return;
    }
    final line = _keys[_current < 0 ? 0 : _current].currentContext
        ?.findRenderObject();
    if (line == null) return;
    // Only this list, `Scrollable.ensureVisible` would move its parents too.
    _scroll.position.ensureVisible(
      line,
      alignment: 0.5,
      duration: animate ? const Duration(milliseconds: 300) : Duration.zero,
      curve: Curves.easeOutCubic,
    );
  }

  bool _onUserScroll(UserScrollNotification notification) {
    if (notification.direction != ScrollDirection.idle) {
      _browsing?.cancel();
      _browsing = Timer(_followAgainAfter, () {
        _browsing = null;
        _follow();
      });
    }
    return true;
  }

  void _seek(double time) {
    _browsing?.cancel();
    _browsing = null;
    final target = time + widget.delay;
    widget.controller.seekTo(target < 0 ? 0 : target);
    _follow();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        if (height != _height) {
          _height = height;
          _followAfterLayout(animate: false);
        }
        final fade = min(32.0, height * 0.18);
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [
              Colors.transparent,
              Colors.black,
              Colors.black,
              Colors.transparent,
            ],
            stops: [0, fade / height, 1 - fade / height, 1],
          ).createShader(rect),
          child: NotificationListener<UserScrollNotification>(
            onNotification: _onUserScroll,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: _scroll,
                // Keeps the first and last line out of the fade, and the text
                // clear of the menu button.
                padding: EdgeInsets.symmetric(horizontal: 32, vertical: fade),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, line) in widget.lyrics.lines.indexed)
                      _line(context, index, line),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _line(BuildContext context, int index, LyricLine line) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final current = index == _current;
    final time = line.time;
    final text = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 200),
        textAlign: TextAlign.center,
        // The same size and weight for all lines, so none wraps differently
        // once it is sung.
        style: theme.textTheme.titleMedium!.copyWith(
          color: current
              ? colors.primary
              : colors.onSurface.withValues(alpha: time == null ? 0.85 : 0.5),
        ),
        // Without words the music plays alone.
        child: Text(time != null && line.text.isEmpty ? '♪' : line.text),
      ),
    );
    return KeyedSubtree(
      key: _keys[index],
      child: time == null
          ? text
          : MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _seek(time),
                child: text,
              ),
            ),
    );
  }
}

/// Timing of the lyrics and whether to search online.
class _MenuButton extends StatelessWidget {
  const _MenuButton({required this.lyrics});

  final LyricsController lyrics;

  static const _step = 0.5;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final delay = lyrics.delay;
    return MenuAnchor(
      menuChildren: [
        if (lyrics.lyrics?.synced ?? false) ...[
          MenuItemButton(
            closeOnActivate: false,
            leadingIcon: const Icon(Icons.fast_rewind_rounded),
            onPressed: () => lyrics.delay = delay - _step,
            child: const Text('Show 0.5 s earlier'),
          ),
          MenuItemButton(
            closeOnActivate: false,
            leadingIcon: const Icon(Icons.fast_forward_rounded),
            onPressed: () => lyrics.delay = delay + _step,
            child: const Text('Show 0.5 s later'),
          ),
          MenuItemButton(
            closeOnActivate: false,
            leadingIcon: const Icon(Icons.restart_alt_rounded),
            onPressed: delay == 0 ? null : () => lyrics.delay = 0,
            child: Text(
              'Reset timing (${delay > 0 ? '+' : ''}${delay.toStringAsFixed(1)} s)',
            ),
          ),
          const Divider(height: 1),
        ],
        CheckboxMenuButton(
          value: lyrics.online,
          closeOnActivate: false,
          onChanged: (value) => lyrics.online = value ?? false,
          child: const Text('Search online (lrclib.net)'),
        ),
      ],
      builder: (context, menu, _) => ExcludeFocus(
        child: IconButton(
          tooltip: 'Lyrics options',
          style: IconButton.styleFrom(
            backgroundColor: colors.surface.withValues(alpha: 0.5),
            foregroundColor: colors.onSurfaceVariant,
            fixedSize: const Size.square(28),
            minimumSize: Size.zero,
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          iconSize: 16,
          icon: const Icon(Icons.lyrics_outlined),
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        ),
      ),
    );
  }
}
