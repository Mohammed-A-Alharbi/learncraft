import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'palette.dart';
import 'tokens.dart';

/// One row of a context menu. [LcMenuItem.divider] separates groups,
/// [LcMenuItem.header] names one.
class LcMenuItem {
  const LcMenuItem(this.id, this.label, {this.icon, this.shortcut, this.destructive = false, this.enabled = true, this.checked = false}) : _kind = 0;
  const LcMenuItem.divider() : id = '', label = '', icon = null, shortcut = null, destructive = false, enabled = false, checked = false, _kind = 1;
  const LcMenuItem.header(this.label) : id = '', icon = null, shortcut = null, destructive = false, enabled = false, checked = false, _kind = 2;

  final String id, label;
  final IconData? icon;

  /// Keyboard hint shown at the end of the row ("Ctrl+N").
  final String? shortcut;
  final bool destructive, enabled, checked;
  final int _kind;
  bool get isDivider => _kind == 1;
  bool get isHeader => _kind == 2;
}

/// Shows a context menu and returns the chosen item's id.
///
/// With a pointer position [at] (right-click, the menu key) it is a compact
/// menu at that spot; without one (a long press on a touch screen) it is a
/// bottom sheet with large rows. [title] heads the sheet.
Future<String?> showContextMenu(BuildContext context, {Offset? at, required List<LcMenuItem> items, String? title}) {
  final p = context.palette;
  if (at == null) {
    return showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: K.s12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(K.s22, 0, K.s22, K.s6),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.mute, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              for (final item in items)
                if (item.isDivider)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: K.s6),
                    child: Divider(),
                  )
                else if (item.isHeader)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(K.s22, K.s12, K.s22, K.s6),
                    child: Text(
                      item.label,
                      style: TextStyle(color: p.mute, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  )
                else
                  ListTile(
                    enabled: item.enabled,
                    minTileHeight: 52,
                    contentPadding: const EdgeInsets.symmetric(horizontal: K.s22),
                    leading: item.icon == null ? null : Icon(item.icon, size: 22, color: item.destructive ? p.error[1] : p.mute),
                    trailing: item.checked ? Icon(Icons.check_rounded, size: 20, color: p.ink) : null,
                    title: Text(item.label, style: TextStyle(fontSize: 16, color: item.destructive ? p.error[1] : p.ink)),
                    onTap: () => Navigator.pop(sheet, item.id),
                  ),
            ],
          ),
        ),
      ),
    );
  }
  return showMenu<String>(
    context: context,
    position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
    constraints: const BoxConstraints(minWidth: 200, maxWidth: 300),
    items: [
      for (final item in items)
        if (item.isDivider)
          const PopupMenuDivider(height: 9)
        else if (item.isHeader)
          PopupMenuItem<String>(
            enabled: false,
            height: 28,
            child: Text(
              item.label,
              style: TextStyle(color: p.mute, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          )
        else
          PopupMenuItem<String>(
            value: item.id,
            enabled: item.enabled,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: K.s12),
            child: Row(
              children: [
                SizedBox(width: 26, child: item.icon == null ? null : Icon(item.icon, size: 17, color: item.destructive ? p.error[1] : p.mute)),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: !item.enabled ? p.mute : (item.destructive ? p.error[1] : p.ink)),
                  ),
                ),
                if (item.checked) Icon(Icons.check_rounded, size: 16, color: p.ink),
                if (item.shortcut != null) ...[const SizedBox(width: K.s12), Text(item.shortcut!, style: TextStyle(fontSize: 12, color: p.mute))],
              ],
            ),
          ),
    ],
  );
}

/// Gives [child] a context menu, opened the usual way on every device:
/// right-click with a mouse or trackpad, a long press on a touch screen,
/// and the menu key or Shift+F10 when something inside has keyboard focus.
/// [onMenu] gets the pointer position, or null for a touch long press (show
/// a sheet then, see [showContextMenu]).
class ContextMenuRegion extends StatelessWidget {
  const ContextMenuRegion({super.key, required this.child, required this.onMenu, this.enabled = true, this.longPress = true});
  final Widget child;
  final ValueChanged<Offset?> onMenu;
  final bool enabled;

  /// False when a long press means something else here (dragging); the
  /// owner then opens the menu itself.
  final bool longPress;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    void fromKeyboard() {
      final box = context.findRenderObject() as RenderBox?;
      onMenu(box == null ? null : box.localToGlobal(box.size.centerLeft(Offset.zero)) + const Offset(24, 0));
    }

    // A long press with a mouse or pen still gets the compact menu.
    var kind = PointerDeviceKind.touch;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.contextMenu): fromKeyboard, const SingleActivator(LogicalKeyboardKey.f10, shift: true): fromKeyboard},
      child: Listener(
        onPointerDown: (e) => kind = e.kind,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onSecondaryTapUp: (d) => onMenu(d.globalPosition),
          onLongPressStart: longPress ? (d) => onMenu(kind == PointerDeviceKind.touch ? null : d.globalPosition) : null,
          child: child,
        ),
      ),
    );
  }
}
