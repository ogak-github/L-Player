import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../player/fullscreen_controller.dart';
import '../player/keyboard_detector.dart';
import '../player/mini_player_controller.dart';
import '../player/player_controller.dart';
import '../player/title_bar.dart';
import 'controls_bar.dart';
import 'fullscreen_view.dart';
import 'mini_player_view.dart';
import 'player_shortcut.dart';
import 'playlist_panel.dart';
import 'settings_dialog.dart';
import 'video_view.dart';

/// Creates the native player once, then shows [PlayerPage].
class PlayerLoader extends StatefulWidget {
  const PlayerLoader({super.key});

  @override
  State<PlayerLoader> createState() => _PlayerLoaderState();
}

class _PlayerLoaderState extends State<PlayerLoader> {
  late final Future<PlayerController> _controller = PlayerController.create();

  @override
  void dispose() {
    _controller.then((controller) => controller.dispose(), onError: (_) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PlayerController>(
      future: _controller,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Failed to start the player:\n${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }
        final controller = snapshot.data;
        if (controller == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return PlayerPage(controller: controller);
      },
    );
  }
}

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.controller});

  final PlayerController controller;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  final _playlistKey = GlobalKey<PlaylistPanelState>();
  final _fullscreen = FullscreenController();
  final _mini = MiniPlayerController();
  final _hasKeyboard = KeyboardDetector();
  late final TitleBar _titleBar;
  final _focusNode = FocusNode(debugLabel: 'player');
  late final StreamSubscription<String> _messages;
  var _dragging = false;
  var _showPlaylist = true;
  var _settingsOpen = false;

  static const _playlistWidth = 340.0;

  void _togglePlaylist() => setState(() => _showPlaylist = !_showPlaylist);

  void _toggleFullscreen() {
    if (!_mini.active) _fullscreen.toggle();
  }

  void _toggleMini() {
    // The settings don't fit into the mini player.
    if (!_fullscreen.isFullscreen && !_settingsOpen) _mini.toggle();
  }

  Future<void> _openSettings() async {
    // The title bar can still be clicked while the dialog is open.
    if (_settingsOpen || _mini.active) return;
    _settingsOpen = true;
    await showDialog<void>(
      context: context,
      builder: (context) => SettingsDialog(
        controller: _controller,
        shortcuts: _shortcuts,
        hasKeyboard: _hasKeyboard,
      ),
    );
    _settingsOpen = false;
  }

  PlayerController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _titleBar = TitleBar(
      onToggleMiniPlayer: _toggleMini,
      onOpenSettings: _openSettings,
    );
    // The fullscreen button moves in the tree and loses focus, keep keyboard
    // shortcuts (Esc in particular) working by refocusing the page.
    _fullscreen.addListener(_focusNode.requestFocus);
    _mini.addListener(_focusNode.requestFocus);
    _messages = _controller.messages.listen((message) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    });
  }

  @override
  void dispose() {
    _messages.cancel();
    _titleBar.dispose();
    _hasKeyboard.dispose();
    _fullscreen.dispose();
    _mini.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _onDrop(DropDoneDetails details) async {
    setState(() => _dragging = false);
    final target = _playlistKey.currentState?.itemAt(details.globalPosition);
    await _controller.addPaths(
      details.files.map((file) => file.path).toList(),
      target: target,
    );
  }

  void _changeVolume(double delta) {
    final volume = _controller.state.value?.volume ?? 100;
    _controller.setVolume((volume + delta).clamp(0.0, 100.0));
  }

  /// Also listed in the settings, in this order.
  List<PlayerShortcut> get _shortcuts => [
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.space),
      'Space',
      'Play / pause',
      _controller.playPause,
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.arrowRight),
      '→',
      'Seek forward',
      _controller.seekForward,
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.arrowLeft),
      '←',
      'Seek back',
      _controller.seekBackward,
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.arrowUp),
      '↑',
      'Volume up',
      () => _changeVolume(5),
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.arrowDown),
      '↓',
      'Volume down',
      () => _changeVolume(-5),
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.bracketRight),
      ']',
      'Faster',
      _controller.faster,
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.bracketLeft),
      '[',
      'Slower',
      _controller.slower,
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.keyN),
      'N',
      'Next',
      _controller.next,
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.keyP),
      'P',
      'Previous',
      _controller.previous,
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.keyS),
      'S',
      'Subtitles on / off',
      _controller.toggleSubtitles,
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.keyF),
      'F',
      'Fullscreen on / off',
      _toggleFullscreen,
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.escape),
      'Esc',
      'Exit fullscreen',
      _fullscreen.exit,
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.keyL),
      'L',
      'Show / hide playlist',
      _togglePlaylist,
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.keyM),
      'M',
      'Mini player on / off',
      _toggleMini,
    ),
    PlayerShortcut(
      const SingleActivator(LogicalKeyboardKey.comma, control: true),
      'Ctrl+,',
      'Settings',
      _openSettings,
    ),
    PlayerShortcut(
      const CharacterActivator('?'),
      '?',
      'Show this list',
      _openSettings,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final video = VideoView(controller: _controller);
    final controls = ControlsBar(
      controller: _controller,
      fullscreen: _fullscreen,
      playlistVisible: _showPlaylist,
      onTogglePlaylist: _togglePlaylist,
    );
    final playlist = PlaylistPanel(key: _playlistKey, controller: _controller);

    return CallbackShortcuts(
      bindings: {for (final s in _shortcuts) s.activator: s.action},
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        child: ListenableBuilder(
          listenable: Listenable.merge([_fullscreen, _mini]),
          builder: (context, _) {
            // Also while the window is still growing back, the full player
            // doesn't fit in there.
            final mini =
                _mini.active ||
                MediaQuery.sizeOf(context).height < MiniPlayerView.height * 2;
            return Scaffold(
              // The mini player has round corners.
              backgroundColor: mini ? Colors.transparent : null,
              body: DropTarget(
                onDragEntered: (_) => setState(() => _dragging = true),
                onDragExited: (_) => setState(() => _dragging = false),
                onDragDone: _onDrop,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (mini)
                      MiniPlayerView(
                        controller: _controller,
                        onExpand: _toggleMini,
                      )
                    else
                      _fullscreen.isFullscreen
                          // Fullscreen: video only, controls float on top.
                          ? FullscreenView(
                              video: VideoView(
                                controller: _controller,
                                controlsOverlap: true,
                              ),
                              controls: ControlsBar(
                                controller: _controller,
                                fullscreen: _fullscreen,
                                transparent: true,
                              ),
                            )
                          : _buildLayout(video, controls, playlist),
                    if (_dragging) const _DropOverlay(),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLayout(Widget video, Widget controls, Widget playlist) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Column(
                  children: [
                    Expanded(child: video),
                    controls,
                  ],
                ),
              ),
              // Slides the panel out instead of rebuilding it, so it keeps
              // its scroll position.
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                width: _showPlaylist ? _playlistWidth + 1 : 0,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: _playlistWidth + 1,
                    maxWidth: _playlistWidth + 1,
                    child: Row(
                      children: [
                        const VerticalDivider(width: 1),
                        SizedBox(width: _playlistWidth, child: playlist),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        return SafeArea(
          child: ValueListenableBuilder<bool>(
            valueListenable: _controller.musicMode,
            builder: (context, isMusic, _) => Column(
              children: [
                if (!_showPlaylist)
                  Expanded(child: video)
                else if (isMusic)
                  // The equalizer needs more height than a 16:9 box has.
                  Expanded(flex: 3, child: video)
                else
                  AspectRatio(aspectRatio: 16 / 9, child: video),
                controls,
                if (_showPlaylist)
                  Expanded(flex: isMusic ? 2 : 1, child: playlist),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DropOverlay extends StatelessWidget {
  const _DropOverlay();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          margin: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: 0.08),
            border: Border.all(color: colors.primary, width: 2),
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Text(
            'Drop to add to the playlist\n'
            'Drop a subtitle on a playlist item to attach it',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.primary, fontSize: 16),
          ),
        ),
      ),
    );
  }
}
