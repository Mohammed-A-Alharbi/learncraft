import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

// Windows only: hides the title bar and covers the monitor, then restores.

final class _Rect extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;
}

final class _MonitorInfo extends Struct {
  @Uint32()
  external int cbSize;
  external _Rect rcMonitor;
  external _Rect rcWork;
  @Uint32()
  external int dwFlags;
}

const _gwlStyle = -16;
// Title bar and resize border only: the window stays a normal window.
const _wsCaption = 0x00C00000, _wsThickFrame = 0x00040000;
const _swpNoZOrder = 0x0004, _swpNoOwnerZOrder = 0x0200, _swpFrameChanged = 0x0020, _swpNoActivate = 0x0010, _swpShowWindow = 0x0040;
const _swMaximize = 3, _swRestore = 9;

DynamicLibrary? _lib;
DynamicLibrary get _user32 => _lib ??= DynamicLibrary.open('user32.dll');

final _foreground = _user32.lookupFunction<IntPtr Function(), int Function()>('GetForegroundWindow');
final _getLong = _user32.lookupFunction<IntPtr Function(IntPtr, Int32), int Function(int, int)>('GetWindowLongPtrW');
final _setLong = _user32.lookupFunction<IntPtr Function(IntPtr, Int32, IntPtr), int Function(int, int, int)>('SetWindowLongPtrW');
final _getRect = _user32.lookupFunction<Int32 Function(IntPtr, Pointer<_Rect>), int Function(int, Pointer<_Rect>)>('GetWindowRect');
final _monitorFrom = _user32.lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>('MonitorFromWindow');
final _monitorInfo = _user32.lookupFunction<Int32 Function(IntPtr, Pointer<_MonitorInfo>), int Function(int, Pointer<_MonitorInfo>)>('GetMonitorInfoW');
final _setPos = _user32.lookupFunction<Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32), int Function(int, int, int, int, int, int, int)>('SetWindowPos');
final _isZoomed = _user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsZoomed');
final _show = _user32.lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>('ShowWindow');

int? _hwnd;
int _style = 0;
bool _maximized = false;
(int, int, int, int)? _bounds;

bool setFullscreen(bool on) {
  if (!Platform.isWindows) return false;
  if (on) {
    if (_hwnd != null) return true;
    final hwnd = _foreground();
    if (hwnd == 0) return false;
    _style = _getLong(hwnd, _gwlStyle);
    _maximized = _isZoomed(hwnd) != 0;
    // A maximized window ignores new bounds: restore it first.
    if (_maximized) _show(hwnd, _swRestore);
    final rect = calloc<_Rect>();
    final info = calloc<_MonitorInfo>()..ref.cbSize = sizeOf<_MonitorInfo>();
    try {
      _getRect(hwnd, rect);
      _bounds = (rect.ref.left, rect.ref.top, rect.ref.right - rect.ref.left, rect.ref.bottom - rect.ref.top);
      final monitor = _monitorFrom(hwnd, 2);
      if (_monitorInfo(monitor, info) == 0) return false;
      _setLong(hwnd, _gwlStyle, _style & ~(_wsCaption | _wsThickFrame));
      final m = info.ref.rcMonitor;
      // One pixel taller than the screen: a window that matches the monitor
      // exactly is switched to Windows' full-screen presentation, which
      // leaves Flutter's surface white.
      _setPos(hwnd, 0, m.left, m.top, m.right - m.left, m.bottom - m.top + 1, _swpNoOwnerZOrder | _swpFrameChanged | _swpShowWindow);
      _hwnd = hwnd;
      return true;
    } finally {
      calloc.free(rect);
      calloc.free(info);
    }
  }
  final hwnd = _hwnd;
  if (hwnd == null) return false;
  _hwnd = null;
  _setLong(hwnd, _gwlStyle, _style);
  final b = _bounds;
  if (b != null) {
    _setPos(hwnd, 0, b.$1, b.$2, b.$3, b.$4, _swpNoZOrder | _swpNoOwnerZOrder | _swpFrameChanged | _swpNoActivate);
  }
  if (_maximized) _show(hwnd, _swMaximize);
  return false;
}
