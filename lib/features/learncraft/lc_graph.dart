import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';

import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import '../calendar/calendar_fields.dart' show SoftPill;
import 'lc_models.dart';
import 'lc_store.dart';
import 'lc_text.dart';

/// Pages as dots and links as lines, laid out by a small force simulation.
/// Hover a dot to light up its links and neighbours; drag it and the pages
/// tied to it follow; click to open. Scroll to zoom, drag the background to
/// move around.
class LcGraphView extends StatefulWidget {
  const LcGraphView({super.key, required this.onOpen, this.track});
  final ValueChanged<String> onOpen;
  final String? track;
  @override
  State<LcGraphView> createState() => _LcGraphViewState();
}

class _Node {
  _Node(this.page, this.pos);
  final LcPage page;
  Offset pos;
  Offset vel = Offset.zero;
  int degree = 0;
  bool held = false;
  double get radius => 5 + math.min(math.sqrt(degree) * 3.2, 11);
}

class _LcGraphViewState extends State<LcGraphView> with SingleTickerProviderStateMixin {
  late String? _track = widget.track;
  final _nodes = <String, _Node>{};
  final _edges = <(String, String)>[];
  final _neighbours = <String, Set<String>>{};
  final _view = TransformationController();
  late final Ticker _ticker = createTicker((_) => _step());
  double _heat = 0;
  String? _hover, _drag;
  String _signature = '';
  Size _size = Size.zero;
  bool _fitted = false;

  @override
  void dispose() {
    _ticker.dispose();
    _view.dispose();
    super.dispose();
  }

  void _build(List<LcPage> pages) {
    final sig = '$_track|${pages.map((p) => '${p.id}:${p.title}:${p.links.join(',')}').join(';')}';
    if (sig == _signature) return;
    final fresh = _signature.isEmpty || !_signature.startsWith('$_track|');
    _signature = sig;
    final keep = {..._nodes};
    _nodes.clear();
    _edges.clear();
    _neighbours.clear();
    // Start on a spiral so the layout is the same each time and nothing overlaps.
    for (final (i, p) in pages.indexed) {
      final a = i * 2.39996, r = 28.0 * math.sqrt(i + 1);
      _nodes[p.id] = keep[p.id] ?? _Node(p, Offset(math.cos(a) * r, math.sin(a) * r));
      _nodes[p.id]!.degree = 0;
    }
    // Links by title; a title used in several spaces prefers the same space.
    final byKey = <String, List<LcPage>>{};
    for (final p in pages) {
      (byKey[p.key] ??= []).add(p);
    }
    final seen = <String>{};
    for (final p in pages) {
      for (final l in p.links) {
        final options = byKey[l];
        if (options == null) continue;
        final to = (options.where((x) => x.track == p.track).firstOrNull ?? options.first).id;
        if (to == p.id) continue;
        final key = p.id.compareTo(to) < 0 ? '${p.id}|$to' : '$to|${p.id}';
        if (!seen.add(key)) continue; // a↔b once
        _edges.add((p.id, to));
        _nodes[p.id]!.degree++;
        _nodes[to]!.degree++;
        (_neighbours[p.id] ??= {}).add(to);
        (_neighbours[to] ??= {}).add(p.id);
      }
    }
    if (fresh) _fitted = false;
    _reheat(fresh ? 1 : .5);
  }

  void _reheat([double heat = .6]) {
    _heat = math.max(_heat, heat);
    if (!_ticker.isActive) _ticker.start();
  }

  void _step() {
    if (!mounted) return;
    final nodes = _nodes.values.toList();
    final n = nodes.length;
    const repulse = 5200.0, spring = .045, length = 95.0, maxSpeed = 14.0;
    final forces = List.filled(n, Offset.zero);
    for (var i = 0; i < n; i++) {
      forces[i] -= nodes[i].pos * .012; // gentle pull to the centre
      for (var j = i + 1; j < n; j++) {
        var d = nodes[i].pos - nodes[j].pos;
        if (d.distanceSquared < .01) d = Offset(math.cos(i + j * 1.0), math.sin(i + j * 1.0));
        final dist2 = math.max(d.distanceSquared, 64.0);
        if (dist2 > 600 * 600) continue;
        final f = d / math.sqrt(dist2) * (repulse / dist2);
        forces[i] += f;
        forces[j] -= f;
      }
    }
    final index = {for (final (i, x) in nodes.indexed) x.page.id: i};
    for (final (a, b) in _edges) {
      final ia = index[a]!, ib = index[b]!;
      final d = nodes[ib].pos - nodes[ia].pos;
      final dist = math.max(d.distance, 1.0);
      final f = d / dist * ((dist - length) * spring);
      forces[ia] += f;
      forces[ib] -= f;
    }
    var moved = 0.0;
    for (var i = 0; i < n; i++) {
      final node = nodes[i];
      if (node.held) {
        node.vel = Offset.zero;
        continue;
      }
      var v = (node.vel + forces[i] * _heat) * .78;
      if (v.distance > maxSpeed) v = v / v.distance * maxSpeed;
      if (!v.dx.isFinite || !v.dy.isFinite) v = Offset.zero;
      node.vel = v;
      node.pos += v;
      moved = math.max(moved, v.distance);
    }
    // Cool down unless a dot is being dragged.
    if (_drag == null) _heat *= .985;
    if (!_fitted && (_heat < .35 || moved < .3)) _fit();
    setState(() {});
    if (_drag == null && (_heat < .02 || moved < .05)) _ticker.stop();
  }

  /// Zooms and centres so every page is in view.
  void _fit() {
    if (_nodes.isEmpty || _size.isEmpty) return;
    _fitted = true;
    var r = Rect.fromCircle(center: _nodes.values.first.pos, radius: 1);
    for (final n in _nodes.values) {
      r = r.expandToInclude(Rect.fromCircle(center: n.pos, radius: 1));
    }
    r = r.inflate(70);
    final scale = math.min(_size.width / r.width, _size.height / r.height).clamp(.25, 1.6);
    final center = Offset(_size.width / 2, _size.height / 2);
    // Graph point g is drawn at center + g; map r.center to the middle.
    final m = Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-center.dx - r.center.dx, -center.dy - r.center.dy, 0, 1);
    _view.value = m;
  }

  double get _scale => _view.value.getMaxScaleOnAxis();

  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    final pages = w.lcPages.where((x) => x.daily == null && (_track == null || x.track == _track)).toList();
    _build(pages);
    final tracks = {for (final tr in w.lcTracks) tr.id: tr};
    final focus = _drag ?? _hover;
    final near = focus == null ? const <String>{} : (_neighbours[focus] ?? const <String>{});
    final accent = p.gradients[1][1];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            SoftPill(label: t('All spaces'), tooltip: t('All spaces'), selected: _track == null, gradient: p.gradients[1], onTap: () => setState(() => _track = null)),
            for (final tr in w.lcTracks) SoftPill(label: tr.name, tooltip: tr.name, selected: _track == tr.id, gradient: p.gradients[tr.tone], onTap: () => setState(() => _track = tr.id)),
          ],
        ),
        const SizedBox(height: K.s14),
        Row(
          children: [
            Expanded(
              child: Text(
                focus != null && _nodes[focus] != null
                    ? t('{p}: {n} linked', {'p': _nodes[focus]!.page.title, 'n': near.length})
                    : t('{n} pages · {l} links · drag a dot to pull its links', {'n': pages.length, 'l': _edges.length}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.mute, fontSize: 13),
              ),
            ),
            IconButton(tooltip: t('Fit to view'), icon: const Icon(Icons.fit_screen_outlined, size: 20), onPressed: _fit),
            IconButton(
              tooltip: t('Rearrange'),
              icon: const Icon(Icons.scatter_plot_outlined, size: 20),
              onPressed: () {
                _fitted = false;
                _reheat(1);
              },
            ),
          ],
        ),
        const SizedBox(height: K.s6),
        SizedBox(
          height: 620,
          child: Soft(
            padding: EdgeInsets.zero,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(K.rCard),
              child: LayoutBuilder(
                builder: (context, box) {
                  _size = Size(box.maxWidth, box.maxHeight);
                  final center = Offset(box.maxWidth / 2, box.maxHeight / 2);
                  if (pages.isEmpty) {
                    return Center(
                      child: Text(t('No pages yet.'), style: TextStyle(color: p.mute)),
                    );
                  }
                  return InteractiveViewer(
                    transformationController: _view,
                    minScale: .2,
                    maxScale: 3,
                    constrained: false,
                    boundaryMargin: const EdgeInsets.all(4000),
                    // Dragging a dot moves the dot, not the view.
                    panEnabled: _hover == null && _drag == null,
                    onInteractionUpdate: (_) => setState(() {}),
                    child: SizedBox(
                      width: box.maxWidth,
                      height: box.maxHeight,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _EdgePainter(
                                [for (final (a, b) in _edges) (_nodes[a]!.pos + center, _nodes[b]!.pos + center, focus != null && (a == focus || b == focus))],
                                p.line,
                                accent,
                                dim: focus != null,
                              ),
                            ),
                          ),
                          for (final n in _nodes.values) _dot(context, n, center, tracks, focus, near),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _dot(BuildContext context, _Node n, Offset center, Map<String, LcTrack> tracks, String? focus, Set<String> near) {
    final p = context.palette;
    final id = n.page.id;
    final isFocus = focus == id;
    final isNear = near.contains(id);
    final faded = focus != null && !isFocus && !isNear;
    final r = n.radius;
    final grad = p.gradients[tracks[n.page.track]?.tone ?? 1];
    const labelW = 130.0;
    return Positioned(
      left: n.pos.dx + center.dx - labelW / 2,
      top: n.pos.dy + center.dy - r - 4,
      width: labelW,
      child: AnimatedOpacity(
        duration: K.press,
        opacity: faded ? .28 : 1,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MouseRegion(
              cursor: _drag == id ? SystemMouseCursors.grabbing : SystemMouseCursors.grab,
              onEnter: (_) => setState(() => _hover = id),
              onExit: (_) {
                if (_hover == id) setState(() => _hover = null);
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onOpen(id),
                onPanStart: (_) {
                  setState(() {
                    _drag = id;
                    n.held = true;
                  });
                  _reheat(.7);
                },
                onPanUpdate: (d) {
                  n.pos += d.delta / _scale;
                  _heat = math.max(_heat, .5);
                  if (!_ticker.isActive) _ticker.start();
                },
                onPanEnd: (_) => setState(() {
                  n.held = false;
                  _drag = null;
                  _reheat(.4);
                }),
                onPanCancel: () => setState(() {
                  n.held = false;
                  _drag = null;
                }),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: AnimatedContainer(
                    duration: K.press,
                    width: r * 2 + (isFocus ? 4 : 0),
                    height: r * 2 + (isFocus ? 4 : 0),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: K.grad(grad),
                      border: isFocus
                          ? Border.all(color: p.ink, width: 2.5)
                          : isNear
                          ? Border.all(color: grad[1], width: 2.5, strokeAlign: BorderSide.strokeAlignOutside)
                          : null,
                      boxShadow: isFocus || isNear ? [BoxShadow(color: grad[1].withValues(alpha: .45), blurRadius: 10)] : null,
                    ),
                  ),
                ),
              ),
            ),
            IgnorePointer(
              child: Text(
                n.page.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, fontWeight: isFocus || isNear ? FontWeight.w800 : FontWeight.w600, color: isFocus || isNear ? p.ink : p.mute),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter(this.lines, this.color, this.hot, {this.dim = false});
  final List<(Offset, Offset, bool)> lines;
  final Color color, hot;
  final bool dim;
  @override
  void paint(Canvas canvas, Size size) {
    final normal = Paint()
      ..color = dim ? color.withValues(alpha: color.a * .35) : color
      ..strokeWidth = 1.3;
    final lit = Paint()
      ..color = hot
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    for (final (a, b, on) in lines) {
      if (!on) canvas.drawLine(a, b, normal);
    }
    for (final (a, b, on) in lines) {
      if (on) canvas.drawLine(a, b, lit);
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) => true;
}
