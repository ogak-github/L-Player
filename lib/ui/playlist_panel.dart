import 'dart:math';

import 'package:flutter/material.dart';

import '../player/player_controller.dart';
import '../player/playlist.dart';
import 'controls_bar.dart';

class PlaylistPanel extends StatefulWidget {
  const PlaylistPanel({super.key, required this.controller});

  final PlayerController controller;

  @override
  State<PlaylistPanel> createState() => PlaylistPanelState();
}

class PlaylistPanelState extends State<PlaylistPanel> {
  final _listKey = GlobalKey();
  final _scrollController = ScrollController();

  /// Two lines of text, grows with the system font size.
  double get _itemExtent => max(48, MediaQuery.textScalerOf(context).scale(44));

  PlaylistController get _playlist => widget.controller.playlist;

  /// Playlist item under [globalPosition], used to attach a dropped subtitle
  /// to the item it was dropped on.
  MediaItem? itemAt(Offset globalPosition) {
    final box = _listKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final local = box.globalToLocal(globalPosition);
    if (!(Offset.zero & box.size).contains(local)) return null;
    final offset = _scrollController.hasClients
        ? _scrollController.offset
        : 0.0;
    final index = ((local.dy + offset) / _itemExtent).floor();
    final items = _playlist.items;
    return index >= 0 && index < items.length ? items[index] : null;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _addUrl() async {
    final url = await showDialog<String>(
      context: context,
      builder: (context) => const _AddUrlDialog(),
    );
    if (url != null && url.trim().isNotEmpty) {
      await widget.controller.addUrl(url);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _playlist,
      builder: (context, _) {
        final items = _playlist.items;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Playlist (${items.length})',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  PopupMenuButton<VoidCallback>(
                    tooltip: 'Add to playlist',
                    icon: const Icon(Icons.add_rounded),
                    onSelected: (action) => action(),
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: widget.controller.pickFiles,
                        child: const ListTile(
                          leading: Icon(Icons.file_open_outlined),
                          title: Text('Files…'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        value: widget.controller.pickFolder,
                        child: const ListTile(
                          leading: Icon(Icons.folder_open_outlined),
                          title: Text('Folder…'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        value: _addUrl,
                        child: const ListTile(
                          leading: Icon(Icons.link_rounded),
                          title: Text('URL…'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    tooltip: 'Clear playlist',
                    icon: const Icon(Icons.delete_sweep_outlined),
                    onPressed: items.isEmpty
                        ? null
                        : () async {
                            await widget.controller.stop();
                            _playlist.clear();
                          },
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: items.isEmpty
                  ? const _EmptyPlaylist()
                  : ReorderableListView.builder(
                      key: _listKey,
                      scrollController: _scrollController,
                      itemExtent: _itemExtent,
                      buildDefaultDragHandles: false,
                      itemCount: items.length,
                      onReorderItem: _playlist.reorder,
                      itemBuilder: (context, index) => _PlaylistTile(
                        key: ValueKey(items[index].id),
                        index: index,
                        item: items[index],
                        controller: widget.controller,
                      ),
                    ),
            ),
            if (items.isNotEmpty) ...[
              const Divider(height: 1),
              _Footer(playlist: _playlist),
            ],
          ],
        );
      },
    );
  }
}

/// Total playtime of the list.
class _Footer extends StatelessWidget {
  const _Footer({required this.playlist});

  final PlaylistController playlist;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final unknown = playlist.unknownDurations;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(
            Icons.schedule_rounded,
            size: 16,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              // Streams may never tell, don't pretend the total is complete.
              unknown == 0
                  ? 'Total playtime'
                  : 'Total playtime ($unknown unknown)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatTime(playlist.totalDuration),
            style: theme.textTheme.labelLarge?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({
    super.key,
    required this.index,
    required this.item,
    required this.controller,
  });

  final int index;
  final MediaItem item;
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isCurrent = controller.playlist.currentId == item.id;
    final color = isCurrent ? colors.primary : colors.onSurface;
    final muted = isCurrent
        ? colors.primary.withValues(alpha: 0.8)
        : colors.onSurfaceVariant;
    final music = item.music;
    final details = [
      if (item.isUrl) 'Stream',
      ?music?.artist,
      ?music?.album,
      // Something to tell files without tags apart.
      if (!item.isUrl && music?.artist == null && music?.album == null)
        extensionOf(item.uri).toUpperCase(),
      if (item.subtitles.isNotEmpty)
        '${item.subtitles.length} subtitle${item.subtitles.length > 1 ? 's' : ''}',
    ].join(' · ');

    return Semantics(
      selected: isCurrent,
      child: Material(
        color: isCurrent
            ? colors.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        child: InkWell(
          onTap: () => controller.playItem(item),
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: index,
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      size: 18,
                      color: muted.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ),
              Icon(
                isCurrent
                    ? Icons.graphic_eq_rounded
                    : item.isUrl
                    ? Icons.link_rounded
                    : item.isAudio
                    ? Icons.music_note_rounded
                    : Icons.movie_outlined,
                size: 18,
                color: muted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: color,
                        height: 1.3,
                        fontWeight: isCurrent ? FontWeight.w600 : null,
                      ),
                    ),
                    Text(
                      details,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (item.duration case final duration?)
                Text(
                  formatTime(duration),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              IconButton(
                tooltip: 'Remove',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 16, color: muted),
                onPressed: () => controller.remove(item),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyPlaylist extends StatelessWidget {
  const _EmptyPlaylist();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.5);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.playlist_add_rounded, size: 48, color: color),
            const SizedBox(height: 8),
            Text(
              'Drag and drop files or folders here,\nor use the + button.',
              textAlign: TextAlign.center,
              style: TextStyle(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddUrlDialog extends StatefulWidget {
  const _AddUrlDialog();

  @override
  State<_AddUrlDialog> createState() => _AddUrlDialogState();
}

class _AddUrlDialogState extends State<_AddUrlDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_text.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Play from URL'),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: _text,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'https://example.com/video.mp4',
          ),
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }
}
