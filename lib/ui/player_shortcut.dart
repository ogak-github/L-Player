import 'package:flutter/widgets.dart';

/// A keyboard shortcut together with how the settings list it.
class PlayerShortcut {
  const PlayerShortcut(
    this.activator,
    this.keys,
    this.description,
    this.action,
  );

  final ShortcutActivator activator;

  /// The keys to press, as shown to the user.
  final String keys;
  final String description;
  final VoidCallback action;
}
