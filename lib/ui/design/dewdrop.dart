import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'components.dart';
import 'palette.dart';
import 'tokens.dart';

enum DewKind { success, error, info, warning, highlight }

/// Badge dots left on nav destinations by absorbed Dewdrops. A dot stays until
/// the user visits that destination.
class NavBadges extends ChangeNotifier {
  final Set<int> _tabs = {};
  bool has(int tab) => _tabs.contains(tab);
  void add(int tab) {
    if (_tabs.add(tab)) notifyListeners();
  }

  void clear(int tab) {
    if (_tabs.remove(tab)) notifyListeners();
  }
}

/// The only notification UI (docs/DESIGN.md §8): a drop falls, blooms into a
/// pill with an icon and its message in words (plus a count when several
/// stack), then is absorbed into its nav tab.
abstract final class Dewdrop {
  static final badges = NavBadges();

  /// Nav destination keys registered by the Shell, by tab index.
  static final Map<int, GlobalKey> navTargets = {};

  static _DewdropViewState? _active;
  static OverlayEntry? _entry;

  static void show(
    BuildContext context, {
    required DewKind kind,
    required IconData icon,
    required String semantics,
    String? value,
    int? target,
    VoidCallback? onTap,
    // Paints the drop in another palette (a service's own theme).
    Palette? palette,
  }) {
    final active = _active;
    if (active != null && active.mounted && active.canStack) {
      active.stack(value);
      return;
    }
    _entry?.remove();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _wrap(
        palette,
        _DewdropView(
          kind: kind,
          icon: icon,
          value: value,
          target: target,
          onTap: onTap,
          semantics: semantics,
          onDone: () {
            if (_entry == entry) _entry = null;
            entry.remove();
          },
        ),
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }
}

Widget _wrap(Palette? palette, Widget child) => palette == null ? child : PaletteScope(palette: palette, child: child);

class _DewdropView extends StatefulWidget {
  const _DewdropView({required this.kind, required this.icon, required this.semantics, required this.onDone, this.value, this.target, this.onTap});
  final DewKind kind;
  final IconData icon;
  final String semantics;
  final String? value;
  final int? target;
  final VoidCallback? onTap;
  final VoidCallback onDone;
  @override
  State<_DewdropView> createState() => _DewdropViewState();
}

class _DewdropViewState extends State<_DewdropView> with TickerProviderStateMixin {
  // Phase boundaries in milliseconds.
  static const fall = 380.0, land = 520.0, bloom = 960.0;
  late final double total = widget.kind == DewKind.error ? 3800 : 2800;
  late final double holdEnd = total - 500;
  late final _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: total.round()),
  );
  late final _float = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  int _count = 1;
  String? _value;
  bool _hapticDone = false;
  Offset? _targetCenter;

  bool get canStack => _ms < holdEnd;
  double get _ms => _c.value * total;

  @override
  void initState() {
    super.initState();
    Dewdrop._active = this;
    _value = widget.value;
    _c.addListener(_tick);
    _c.forward().whenComplete(_finish);
  }

  void _tick() {
    if (!_hapticDone && _ms >= fall) {
      _hapticDone = true;
      Haptic.light();
    }
    if (_ms >= holdEnd && _targetCenter == null && widget.target != null) {
      final box = Dewdrop.navTargets[widget.target]?.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.attached) {
        _targetCenter = box.localToGlobal(box.size.center(Offset.zero));
      }
    }
  }

  void _finish() {
    if (!mounted) return;
    if (widget.target != null) Dewdrop.badges.add(widget.target!);
    if (Dewdrop._active == this) Dewdrop._active = null;
    widget.onDone();
  }

  /// Another drop during the hold: ripple, bump the count, hold again.
  void stack(String? value) {
    setState(() {
      _count++;
      _value = value ?? '$_count';
    });
    if (_ms > bloom) _c.forward(from: bloom / total);
  }

  void _pause(bool paused) {
    if (paused && _ms > bloom && _ms < holdEnd) {
      _c.stop();
    } else if (!paused && !_c.isAnimating && _ms < total) {
      _c.forward().whenComplete(_finish);
    }
  }

  void _dismiss() {
    if (_ms < holdEnd) _c.forward(from: holdEnd / total);
  }

  @override
  void dispose() {
    if (Dewdrop._active == this) Dewdrop._active = null;
    _c.dispose();
    _float.dispose();
    super.dispose();
  }

  double _phase(double from, double to, [Curve curve = Curves.linear]) => curve.transform(((_ms - from) / (to - from)).clamp(0, 1));

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final g = switch (widget.kind) {
      DewKind.success => p.success,
      DewKind.error => p.error,
      DewKind.info => p.info,
      DewKind.warning => p.warning,
      DewKind.highlight => p.highlight,
    };
    final media = MediaQuery.of(context);
    final size = media.size;
    final side = context.sideNav;
    final contentLeft = side ? K.nav + K.navEdge : 0.0;
    final anchor = Offset(contentLeft + (size.width - contentLeft) / 2, media.padding.top + 38);
    final reduce = context.reduceMotion;
    final maxW = math.min(side ? 460.0 : 360.0, size.width - 32);
    final label = _label;
    // Text width decides the pill: icon (48) + gaps + text, up to two lines.
    final painter = TextPainter(
      text: TextSpan(text: label, style: _labelStyle(p)),
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      maxLines: 2,
    )..layout(maxWidth: maxW - 48 - 26);
    final pillW = label.isEmpty ? 48.0 : math.min(maxW, 48.0 + 12 + painter.width + 18);
    final pillH = painter.computeLineMetrics().length > 1 ? 64.0 : 48.0;
    painter.dispose();

    return AnimatedBuilder(
      animation: Listenable.merge([_c, _float]),
      builder: (context, _) {
        final ms = _ms;
        // Geometry of the drop/pill for the current phase.
        double w = 12, h = 12, opacity = 1, contentOpacity = 0;
        var center = anchor;
        if (reduce) {
          w = pillW;
          h = pillH;
          opacity = ms < 150
              ? ms / 150
              : ms > total - 150
              ? (total - ms) / 150
              : 1;
          contentOpacity = 1;
        } else if (ms < fall) {
          final t = _phase(0, fall, Curves.easeInQuad);
          center = Offset(anchor.dx, -20 + (anchor.dy + 20) * t);
          h = 12 * (1 + .35 * t);
          w = 12 * (1 - .12 * t);
        } else if (ms < land) {
          final t = _phase(fall, land);
          final squash = math.sin(t * math.pi);
          w = 12 * (1 + .25 * squash);
          h = 12 * (1 - .3 * squash);
        } else if (ms < holdEnd) {
          final t = _phase(land, bloom, Curves.easeOutBack);
          w = 12 + (pillW - 12) * t;
          h = 12 + (pillH - 12) * t;
          contentOpacity = _phase(land + 150, bloom);
          if (ms > bloom) {
            center = anchor.translate(0, 2 * math.sin(_float.value * 2 * math.pi));
          }
          if (widget.kind == DewKind.error && ms > bloom && ms < bloom + 300) {
            final s = _phase(bloom, bloom + 300);
            center = center.translate(6 * math.sin(s * 2 * math.pi), 0);
          }
        } else {
          final t = _phase(holdEnd, total);
          final shrink = (t / .4).clamp(0.0, 1.0);
          w = pillW + (12 - pillW) * Curves.easeOutCubic.transform(shrink);
          h = pillH + (12 - pillH) * Curves.easeOutCubic.transform(shrink);
          contentOpacity = 1 - (t / .2).clamp(0.0, 1.0);
          final travel = ((t - .4) / .6).clamp(0.0, 1.0);
          final eased = Curves.easeInOutCubic.transform(travel);
          final end = _targetCenter ?? anchor.translate(0, -anchor.dy - 30);
          final control = Offset((anchor.dx + end.dx) / 2 + (end.dy > anchor.dy ? 80 : 0), math.min(anchor.dy, end.dy) - 40);
          center = _bezier(anchor, control, end, eased);
          if (_targetCenter == null) opacity = 1 - travel;
        }
        final ripple = !reduce && ms > fall && ms < fall + 600 ? _phase(fall, fall + 600) : null;
        final pill = w > 30;
        return Positioned.fill(
          child: IgnorePointer(
            ignoring: !pill,
            child: Stack(
              children: [
                if (ripple != null)
                  Positioned(
                    left: anchor.dx - 60,
                    top: anchor.dy - 60,
                    child: CustomPaint(size: const Size(120, 120), painter: _RipplePainter(ripple, g[1])),
                  ),
                Positioned(
                  left: center.dx - w / 2,
                  top: center.dy - h / 2,
                  width: w,
                  height: h,
                  child: Opacity(
                    opacity: opacity.clamp(0, 1),
                    child: Semantics(
                      liveRegion: true,
                      label: widget.semantics,
                      child: MouseRegion(
                        onEnter: (_) => _pause(true),
                        onExit: (_) => _pause(false),
                        child: GestureDetector(
                          onTapDown: (_) => _pause(true),
                          onTapCancel: () => _pause(false),
                          onTap: () {
                            _pause(false);
                            widget.onTap?.call();
                            _dismiss();
                          },
                          onVerticalDragEnd: (d) {
                            if ((d.primaryVelocity ?? 0) < 0) _dismiss();
                          },
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: pill ? p.surface : p.ink, borderRadius: BorderRadius.circular(h / 2), boxShadow: pill ? K.glow(g) : null),
                            child: pill ? Opacity(opacity: contentOpacity.clamp(0, 1), child: _content(p, g, h, label, pillW)) : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The message in words; a count joins it when drops stack.
  String get _label {
    final text = widget.semantics.trim();
    if (_count > 1) return text.isEmpty ? '$_value' : '$text · ${_value ?? _count}';
    if (_value != null && text.isEmpty) return _value!;
    if (_value != null) return '$text · $_value';
    return text;
  }

  TextStyle _labelStyle(Palette p) => TextStyle(color: p.ink, fontWeight: FontWeight.w700, fontSize: 14.5, height: 1.25);

  Widget _content(Palette p, List<Color> g, double h, String label, double pillW) => ClipRRect(
    borderRadius: BorderRadius.circular(h / 2),
    child: OverflowBox(
      maxWidth: double.infinity,
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(gradient: K.grad(g), shape: BoxShape.circle),
              child: Icon(widget.icon, color: Palette.on(g[1]), size: 20),
            ),
            if (label.isNotEmpty) ...[
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: math.max(0, pillW - 48 - 26)),
                child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: _labelStyle(p)),
              ),
              const SizedBox(width: 12),
            ],
          ],
        ),
      ),
    ),
  );

  static Offset _bezier(Offset a, Offset c, Offset b, double t) {
    final u = 1 - t;
    return a * (u * u) + c * (2 * u * t) + b * (t * t);
  }
}

class _RipplePainter extends CustomPainter {
  _RipplePainter(this.t, this.color);
  final double t;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(
      size.center(Offset.zero),
      6 + 54 * Curves.easeOutCubic.transform(t),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withAlpha(((1 - t) * 200).round()),
    );
  }

  @override
  bool shouldRepaint(_RipplePainter old) => old.t != t || old.color != color;
}
