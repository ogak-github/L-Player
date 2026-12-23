import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Switches the window between the full player and the small borderless one.
/// The window itself is handled by `linux/runner/my_application.cc`, which
/// also puts the button for it in the title bar.
class MiniPlayerController extends ChangeNotifier {
  MiniPlayerController({required this.onToggleRequested}) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'toggleMiniPlayer') onToggleRequested();
    });
  }

  static const _channel = MethodChannel('lplayer/window');

  /// The button in the title bar was clicked.
  final VoidCallback onToggleRequested;

  var _active = false;
  bool get active => _active;

  Future<void> toggle() => _set(!_active);

  Future<void> _set(bool active) async {
    if (!Platform.isLinux || active == _active) return;
    _active = active;
    notifyListeners();
    try {
      await _channel.invokeMethod<void>('setMiniPlayer', active);
    } on Exception catch (e) {
      debugPrint('Cannot switch the mini player: $e');
      _active = !active;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
