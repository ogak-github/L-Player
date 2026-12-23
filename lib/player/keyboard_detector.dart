import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// True when there is a keyboard to use shortcuts with. Flutter can't tell, so
/// desktops always count as having one, and phones and tablets do once a key
/// was pressed on it.
class KeyboardDetector extends ValueNotifier<bool> {
  KeyboardDetector() : super(_isDesktop) {
    if (!value) HardwareKeyboard.instance.addHandler(_onKey);
  }

  static bool get _isDesktop => switch (defaultTargetPlatform) {
    TargetPlatform.linux ||
    TargetPlatform.macOS ||
    TargetPlatform.windows => true,
    _ => false,
  };

  bool _onKey(KeyEvent event) {
    // USB codes from A to the arrow keys. Leaves out volume and power buttons,
    // and on-screen keyboards, which have no USB code.
    final code = event.physicalKey.usbHidUsage;
    if (code >= PhysicalKeyboardKey.keyA.usbHidUsage &&
        code <= PhysicalKeyboardKey.arrowUp.usbHidUsage) {
      HardwareKeyboard.instance.removeHandler(_onKey);
      value = true;
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }
}
