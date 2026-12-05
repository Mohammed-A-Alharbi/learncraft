import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'palette.dart';
import 'tokens.dart';

bool get _touch => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

/// Haptics on touch devices only (docs/DESIGN.md §7).
abstract final class Haptic {
  static void select() {
    if (_touch) HapticFeedback.selectionClick();
  }

  static void primary() {
    if (_touch) HapticFeedback.mediumImpact();
  }

  static void light() {
    if (_touch) HapticFeedback.lightImpact();
  }
}

/// Wraps anything tappable: a quiet hover tint with a pointer, a slightly
/// deeper tint while pressed, click cursor, keyboard activation and a
/// visible focus ring. Right-click, a long press and the menu key
/// (or Shift+F10) all run [onLongPress], the item's context menu.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.label, this.radius = K.rCard, this.selected});
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final String? label;
  final double radius;
  final bool? selected;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false, _hover = false, _focus = false;
  bool get _enabled => widget.onTap != null || widget.onLongPress != null;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tint = !_enabled ? 0 : (_down ? (p.isDark ? 34 : 20) : (_hover ? (p.isDark ? 20 : 11) : 0));
    Widget child = AnimatedContainer(
      duration: K.press,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.radius + 2),
        border: Border.all(color: _focus ? p.accent.withAlpha(160) : Colors.transparent, width: 1.5),
      ),
      padding: const EdgeInsets.all(1),
      foregroundDecoration: BoxDecoration(color: p.ink.withAlpha(tint), borderRadius: BorderRadius.circular(widget.radius)),
      child: widget.child,
    );
    if (!_enabled) return child;
    return Semantics(
      button: true,
      label: widget.label,
      selected: widget.selected,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        // The menu key / Shift+F10 do what holding does (docs/DESIGN.md §8.4).
        shortcuts: widget.onLongPress == null
            ? const {}
            : const {SingleActivator(LogicalKeyboardKey.contextMenu): _SecondaryIntent(), SingleActivator(LogicalKeyboardKey.f10, shift: true): _SecondaryIntent()},
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
          _SecondaryIntent: CallbackAction<_SecondaryIntent>(
            onInvoke: (_) {
              widget.onLongPress?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _down = true),
          onTapUp: (_) => setState(() => _down = false),
          onTapCancel: () => setState(() => _down = false),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          // Right-click (web, laptop) = holding on a phone (docs/DESIGN.md §8.4).
          onSecondaryTap: widget.onLongPress,
          child: child,
        ),
      ),
    );
  }
}

/// The keyboard's menu key on a focused control: same as a long press.
class _SecondaryIntent extends Intent {
  const _SecondaryIntent();
}

/// Rounded `surface` card with the neutral shadow; the default container.
class Soft extends StatelessWidget {
  const Soft({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: K.s18, vertical: K.s22),
    this.radius = K.rCard,
    this.gradient,
    this.color,
    this.onTap,
    this.onLongPress,
    this.label,
    this.margin = EdgeInsets.zero,
  });
  final Widget child;
  final EdgeInsetsGeometry padding, margin;
  final double radius;
  final List<Color>? gradient;
  final Color? color;
  final VoidCallback? onTap, onLongPress;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final card = AnimatedContainer(
      duration: K.state,
      curve: K.ease,
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? p.surface) : null,
        gradient: gradient == null ? null : K.grad(gradient!),
        borderRadius: BorderRadius.circular(radius),
        border: gradient == null && color == null ? K.hairline(p) : null,
      ),
      child: gradient == null
          ? child
          : IconTheme.merge(
              data: IconThemeData(color: Palette.on(gradient![1])),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: Palette.on(gradient![1])),
                child: child,
              ),
            ),
    );
    return Padding(
      padding: margin,
      child: onTap == null && onLongPress == null ? card : Pressable(onTap: onTap, onLongPress: onLongPress, label: label, radius: radius, child: card),
    );
  }
}

/// Icon button (44 default): a ghost square that tints on hover. Pass
/// [color] for a filled one, [gradient] for an accent one.
class RoundIcon extends StatelessWidget {
  const RoundIcon({super.key, required this.icon, required this.tooltip, this.onTap, this.size = 44, this.color, this.iconColor, this.gradient, this.iconSize});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final double? iconSize;
  final Color? color, iconColor;
  final List<Color>? gradient;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final disabled = onTap == null;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Pressable(
        onTap: onTap,
        label: tooltip,
        radius: K.rButton,
        child: AnimatedContainer(
          duration: K.state,
          curve: K.ease,
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(K.rButton),
            color: gradient == null ? (color ?? Colors.transparent) : null,
            gradient: gradient == null ? null : K.grad(gradient!),
            boxShadow: gradient == null ? null : K.glow(gradient!),
          ),
          child: Semantics(
            label: disabled ? tooltip : null,
            child: Icon(icon, size: iconSize ?? size * .45, color: (iconColor ?? (gradient != null ? Colors.white : p.mute)).withAlpha(disabled ? 110 : 255)),
          ),
        ),
      ),
    );
  }
}

/// Icon tile: a faint tint of the colour behind an icon in that colour.
class GradientChip extends StatelessWidget {
  const GradientChip({super.key, required this.icon, required this.gradient, this.size = 48});
  final IconData icon;
  final List<Color> gradient;
  final double size;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: gradient[1].withAlpha(p.isDark ? 50 : 30), borderRadius: BorderRadius.circular(size / 4.5)),
      child: Icon(icon, color: p.isDark ? gradient[0] : gradient[1], size: size * .52),
    );
  }
}

/// Selection without checkboxes: selected = gradient fill + white icon +
/// coloured shadow; unselected = `surface` + `ink` icon (docs/DESIGN.md §6).
class SelectCircle extends StatelessWidget {
  const SelectCircle({super.key, required this.selected, required this.tooltip, required this.onTap, this.icon, this.child, this.gradient, this.size = 46});
  final bool selected;
  final String tooltip;
  final VoidCallback? onTap;
  final IconData? icon;
  final Widget? child;
  final List<Color>? gradient;
  final double size;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final g = gradient;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Pressable(
        onTap: onTap,
        label: tooltip,
        selected: selected,
        radius: size / 2,
        child: AnimatedContainer(
          duration: K.state,
          curve: Curves.easeOutBack,
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? (g == null ? p.ink : null) : p.surface,
            gradient: selected && g != null ? K.grad(g) : null,
            boxShadow: selected ? (g == null ? K.shadow(p) : K.glow(g)) : K.shadow(p),
          ),
          alignment: Alignment.center,
          child: IconTheme.merge(
            data: IconThemeData(color: selected ? (g == null ? p.onInk : Palette.on(g[1])) : p.ink, size: size * .48),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: selected ? (g == null ? p.onInk : Palette.on(g[1])) : p.ink, fontWeight: FontWeight.w700),
              child: child ?? Icon(icon),
            ),
          ),
        ),
      ),
    );
  }
}

/// Primary action: full width (max 420), height 56, `ink`, one icon.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.icon, required this.tooltip, required this.onTap, this.busy = false, this.gradient, this.label});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool busy;

  /// Short word shown next to the icon ("Save", "Sign in").
  final String? label;
  final List<Color>? gradient;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = onTap != null && !busy;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: K.formWidth),
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: Pressable(
          label: tooltip,
          radius: K.rButton,
          onTap: enabled
              ? () {
                  Haptic.primary();
                  onTap!();
                }
              : null,
          child: AnimatedContainer(
            duration: K.state,
            height: 44,
            width: double.infinity,
            decoration: BoxDecoration(
              color: gradient == null ? p.ink.withAlpha(enabled || busy ? 255 : 120) : null,
              gradient: gradient == null ? null : K.grad(gradient!),
              borderRadius: BorderRadius.circular(K.rButton),
              boxShadow: gradient == null ? K.shadow(p) : K.glow(gradient!),
            ),
            alignment: Alignment.center,
            child: AnimatedSwitcher(
              duration: K.state,
              child: busy
                  ? SizedBox.square(
                      key: const ValueKey('busy'),
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4, color: gradient == null ? p.onInk : Palette.on(gradient![1])),
                    )
                  : Row(
                      key: const ValueKey('icon'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, color: gradient == null ? p.onInk : Palette.on(gradient![1])),
                        if (label != null) ...[
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              label!,
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: gradient == null ? p.onInk : Palette.on(gradient![1])),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Empty state: a large muted icon in a `surface` circle and, when given,
/// one short line saying what goes here or what to do next.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, this.label, this.size = 96});
  final IconData icon;
  final String? label;
  final double size;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: K.s40, horizontal: K.s22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(color: p.surface, shape: BoxShape.circle, boxShadow: K.shadow(p)),
              child: Icon(icon, size: size * .42, color: p.mute),
            ),
            if (label != null) ...[
              const SizedBox(height: K.s18),
              Text(
                label!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: p.mute, height: 1.35),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Centres and caps page content, with breakpoint padding and room for the
/// floating bottom nav. Replaces app bars and page headings.
class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.child, this.maxWidth = K.dashWidth});
  final Widget child;
  final double maxWidth;
  @override
  Widget build(BuildContext context) {
    final g = context.gutter;
    final media = MediaQuery.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth + g * 2),
        child: MediaQuery(
          data: media.copyWith(padding: media.padding.copyWith(bottom: context.navBottomSpace)),
          child: Padding(padding: EdgeInsets.fromLTRB(g, context.topGutter, g, 0), child: child),
        ),
      ),
    );
  }
}

/// Bottom padding a scroll view needs to clear the floating nav.
double navClearance(BuildContext context) => context.sideNav || context.edgeNav ? K.s40 : K.navSpace + K.s14;

/// Sheets: bottom sheet on compact, centred floating card elsewhere.
Future<T?> showSoftSheet<T>(BuildContext context, WidgetBuilder builder, {double maxWidth = 480, Palette? palette}) {
  // [palette] lets a service paint its sheets in its own theme.
  final p = palette ?? context.palette;
  if (context.bp == Bp.compact) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: p.surface,
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: builder(context),
      ),
    );
  }
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: p.ink.withAlpha(60),
    transitionDuration: K.state,
    transitionBuilder: (context, a, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: K.ease),
      child: ScaleTransition(
        scale: Tween(begin: .97, end: 1.0).animate(CurvedAnimation(parent: a, curve: K.ease)),
        child: child,
      ),
    ),
    pageBuilder: (context, _, _) => SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: MediaQuery.sizeOf(context).height * .9),
          child: Material(
            color: p.surface,
            borderRadius: BorderRadius.circular(K.rSheet),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.only(top: K.s12),
              child: builder(context),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Confirmation sheet (replaces AlertDialog): icon, a question, what will
/// happen, and two worded buttons. [label] like "Delete this task" gives the
/// defaults: title "Delete this task?", button "Delete".
Future<bool> confirmSoft(
  BuildContext context, {
  required IconData icon,
  required String label,
  String? title,
  String? message,
  String? confirmLabel,
  List<Color>? gradient,
  String cancelLabel = 'Cancel',
  bool? destructive,
  Palette? palette,
  Widget Function(Widget child)? wrap,
}) async {
  // Translated callers (Arabic) say so; English labels are detected.
  final isDestructive = destructive ?? (label.toLowerCase().startsWith('delete') || label.toLowerCase().startsWith('remove'));
  final heading = title ?? '$label?';
  final detail = message ?? (isDestructive ? "This can't be undone." : null);
  final action = confirmLabel ?? label.split(' ').first;
  final result = await showSoftSheet<bool>(
    palette: palette,
    context,
    (context) => (wrap ?? (c) => c)(
      Builder(
        builder: (context) {
          final p = context.palette;
          final g = gradient ?? (isDestructive ? p.error : p.info);
          return Padding(
            padding: const EdgeInsets.fromLTRB(K.s26, K.s12, K.s26, K.s26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: GradientChip(icon: icon, gradient: g, size: 56),
                ),
                const SizedBox(height: K.s18),
                Text(
                  heading,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.ink),
                ),
                if (detail != null) ...[
                  const SizedBox(height: K.s6),
                  Text(
                    detail,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: p.mute),
                  ),
                ],
                const SizedBox(height: K.s26),
                Row(
                  children: [
                    Expanded(
                      child: _SheetButton(label: cancelLabel, onTap: () => Navigator.pop(context, false)),
                    ),
                    const SizedBox(width: K.s12),
                    Expanded(
                      child: _SheetButton(
                        label: action,
                        tooltip: label,
                        gradient: g,
                        onTap: () {
                          Haptic.primary();
                          Navigator.pop(context, true);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    ),
    maxWidth: 400,
  );
  return result ?? false;
}

class _SheetButton extends StatelessWidget {
  const _SheetButton({required this.label, required this.onTap, this.tooltip, this.gradient});
  final String label;
  final String? tooltip;
  final VoidCallback onTap;
  final List<Color>? gradient;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final g = gradient;
    return Tooltip(
      message: tooltip ?? label,
      excludeFromSemantics: true,
      child: Pressable(
        onTap: onTap,
        label: tooltip ?? label,
        radius: K.rButton,
        child: Container(
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: g == null ? p.field : null, gradient: g == null ? null : K.grad(g), borderRadius: BorderRadius.circular(K.rButton), boxShadow: g == null ? null : K.glow(g)),
          child: Text(
            label,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: g == null ? p.ink : Palette.on(g[1])),
          ),
        ),
      ),
    );
  }
}

/// Hero number, w800, scales down instead of overflowing.
class HeroNumber extends StatelessWidget {
  const HeroNumber(this.value, {super.key, this.size = 44, this.color});
  final String value;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Text(
      value,
      maxLines: 1,
      style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, height: 1.05, color: color ?? context.palette.ink),
    ),
  );
}

/// Arch card (signature hero shape): tall top corners, softer bottom.
class ArchCard extends StatelessWidget {
  const ArchCard({super.key, required this.gradient, required this.child, this.padding = const EdgeInsets.fromLTRB(K.s26, K.s40, K.s26, K.s26), this.top = 96});
  final List<Color> gradient;
  final Widget child;
  final EdgeInsets padding;
  final double top;
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      gradient: K.grad(gradient),
      borderRadius: BorderRadius.vertical(top: Radius.circular(top), bottom: const Radius.circular(K.rCard + 4)),
      boxShadow: K.glow(gradient),
    ),
    child: IconTheme.merge(
      data: IconThemeData(color: Palette.on(gradient[1])),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: Palette.on(gradient[1])),
        child: child,
      ),
    ),
  );
}

/// Small muted section label. Use where an icon alone would leave the user
/// guessing; keep it to one or two words.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.padding});
  final String text;
  final EdgeInsetsGeometry? padding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding ?? const EdgeInsets.only(bottom: K.s12),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: .4, color: context.palette.mute),
      ),
    ),
  );
}

/// An icon control with a short name underneath (services, pickers).
class Captioned extends StatelessWidget {
  const Captioned({super.key, required this.child, required this.label, this.width = 76});
  final Widget child;
  final String label;
  final double width;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        const SizedBox(height: K.s6),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.palette.ink),
        ),
      ],
    ),
  );
}

/// The multicolour Google "G", drawn so no image asset is needed.
class GoogleLogo extends StatelessWidget {
  const GoogleLogo({super.key, this.size = 20});
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Google',
    child: CustomPaint(size: Size.square(size), painter: _GooglePainter()),
  );
}

class _GooglePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = s * .2;
    final rect = Rect.fromCircle(center: Offset(s / 2, s / 2), radius: s / 2 - stroke / 2);
    Paint arc(int color) => Paint()
      ..color = Color(color)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    const deg = 3.14159265 / 180;
    // Brand colours of the Google mark.
    canvas.drawArc(rect, -40 * deg, -100 * deg, false, arc(0xFFEA4335));
    canvas.drawArc(rect, -140 * deg, -90 * deg, false, arc(0xFFFBBC05));
    canvas.drawArc(rect, 130 * deg, -95 * deg, false, arc(0xFF34A853));
    canvas.drawArc(rect, 35 * deg, -35 * deg, false, arc(0xFF4285F4));
    canvas.drawRect(Rect.fromLTWH(s / 2, s / 2 - stroke / 2, s / 2 - stroke / 4, stroke), Paint()..color = const Color(0xFF4285F4));
  }

  @override
  bool shouldRepaint(_GooglePainter old) => false;
}

/// Sideways scrolling for content wider than its column: tables, code,
/// maths, plugin output. A scrollbar shows whenever there is more to see
/// (grab it with the mouse); Shift + wheel, a trackpad swipe or a finger
/// scroll it too. [gap] keeps the bar off the content.
class HScroll extends StatefulWidget {
  const HScroll({super.key, required this.child, this.padding = EdgeInsets.zero, this.gap = 10});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double gap;
  @override
  State<HScroll> createState() => _HScrollState();
}

class _HScrollState extends State<HScroll> {
  final _controller = ScrollController();
  bool _overflows = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _onMetrics(ScrollMetricsNotification n) {
    final overflows = n.metrics.maxScrollExtent > 0;
    if (overflows != _overflows) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _overflows = overflows);
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
    onNotification: _onMetrics,
    child: Scrollbar(
      controller: _controller,
      thumbVisibility: !_touch,
      interactive: true,
      child: SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: widget.padding.add(EdgeInsets.only(bottom: _overflows ? widget.gap : 0)),
        child: widget.child,
      ),
    ),
  );
}
