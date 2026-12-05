import 'lc_fullscreen_stub.dart' if (dart.library.ffi) 'lc_fullscreen_native.dart' as impl;

/// Real full screen for focus mode (Windows); elsewhere a no-op.
abstract final class LcFullscreen {
  /// Turns full screen on or off; returns whether it is on afterwards.
  static bool set(bool on) {
    try {
      return impl.setFullscreen(on);
    } catch (_) {
      return false;
    }
  }
}
