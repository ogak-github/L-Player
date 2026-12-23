import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_info.dart';
import '../player/player_controller.dart';
import '../player/rendering_settings.dart';
import 'player_shortcut.dart';

/// Rendering engine, keyboard shortcuts and info about the app.
class SettingsDialog extends StatelessWidget {
  const SettingsDialog({
    super.key,
    required this.controller,
    required this.shortcuts,
    required this.hasKeyboard,
  });

  final PlayerController controller;
  final List<PlayerShortcut> shortcuts;

  /// The shortcuts are only listed for users who can press them.
  final ValueListenable<bool> hasKeyboard;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Settings'),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (controller.rendering.selectable) ...[
              const _SectionTitle('Rendering engine'),
              _RenderingSection(controller.rendering),
              const SizedBox(height: 24),
            ],
            ValueListenableBuilder<bool>(
              valueListenable: hasKeyboard,
              builder: (context, hasKeyboard, _) => hasKeyboard
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _SectionTitle('Keyboard shortcuts'),
                        for (final shortcut in shortcuts)
                          _ShortcutRow(shortcut),
                        const SizedBox(height: 24),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
            const _SectionTitle('About'),
            _AboutSection(controller),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}

class _RenderingSection extends StatelessWidget {
  const _RenderingSection(this.rendering);

  final RenderingSettings rendering;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: rendering,
      builder: (context, _) {
        final enabled = !rendering.forcedSoftware;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RadioGroup<bool>(
              groupValue: rendering.forcedSoftware || rendering.software,
              onChanged: (software) {
                if (software != null) rendering.software = software;
              },
              child: Column(
                children: [
                  RadioListTile<bool>(
                    value: false,
                    enabled: enabled,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto'),
                    subtitle: const Text(
                      'Uses the GPU, or software if that does not work',
                    ),
                  ),
                  RadioListTile<bool>(
                    value: true,
                    enabled: enabled,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Software'),
                    subtitle: const Text(
                      'Uses more CPU, try it when video looks broken',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text('In use now: ${rendering.activeName}'),
            if (rendering.forcedSoftware)
              const _Hint('Set by LPLAYER_RENDERER=sw')
            else if (rendering.needsRestart)
              const _Hint('Restart the app to apply the change'),
          ],
        );
      },
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(
      text,
      style: TextStyle(color: Theme.of(context).colorScheme.tertiary),
    ),
  );
}

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow(this.shortcut);

  final PlayerShortcut shortcut;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(shortcut.description)),
          const SizedBox(width: 12),
          Container(
            constraints: const BoxConstraints(minWidth: 32),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(shortcut.keys, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}

class _AboutSection extends StatefulWidget {
  const _AboutSection(this.controller);

  final PlayerController controller;

  @override
  State<_AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends State<_AboutSection> {
  var _copied = false;

  late final _info = [
    '$appName $appVersion',
    widget.controller.mpvVersion,
    'Rendering: ${widget.controller.rendering.activeName}',
    'System: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
  ].join('\n');

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _info));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_info),
        const SizedBox(height: 8),
        // For bug reports.
        OutlinedButton.icon(
          onPressed: _copy,
          icon: Icon(_copied ? Icons.check : Icons.copy, size: 18),
          label: Text(_copied ? 'Copied' : 'Copy info'),
        ),
      ],
    );
  }
}
