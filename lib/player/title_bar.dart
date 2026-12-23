import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Clicks on our own buttons in the title bar, which are added by
/// `linux/runner/my_application.cc`.
class TitleBar {
  TitleBar({
    required VoidCallback onToggleMiniPlayer,
    required VoidCallback onOpenSettings,
  }) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'toggleMiniPlayer':
          onToggleMiniPlayer();
        case 'openSettings':
          onOpenSettings();
      }
    });
  }

  static const _channel = MethodChannel('lplayer/window');

  void dispose() => _channel.setMethodCallHandler(null);
}
