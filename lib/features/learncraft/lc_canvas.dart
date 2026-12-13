import 'dart:async';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:provider/provider.dart';

import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import 'lc_controller.dart';
import 'lc_io.dart';
import 'lc_models.dart';
import 'lc_sheets.dart';
import 'lc_store.dart';
import 'lc_text.dart';

// ---------------------------------------------------------------------------
// A canvas is a page whose content is a drawing on an endless board
// (LcPageDoc.canvas: {'v': 1, 'els': [...]}). Elements are kept in board
// units; the view pans and zooms over them. Colours are names ('ink',
// 'blue'…) resolved by the theme, so a drawing reads in light and dark.
// ---------------------------------------------------------------------------

enum CvKind { pen, rect, ellipse, diamond, line, arrow, text, note, page, image }

enum CvTool { select, hand, pen, rect, ellipse, diamond, arrow, line, text, note, eraser }

const cvColors = ['ink', 'red', 'orange', 'yellow', 'green', 'blue', 'purple', 'mute'];

Color cvColor(String c, Palette p) {
  final d = p.isDark;
  return switch (c) {
    'red' => d ? const Color(0xFFFF8A80) : const Color(0xFFC5221F),
    'orange' => d ? const Color(0xFFFFB074) : const Color(0xFFC25500),
    'yellow' => d ? const Color(0xFFFFE07A) : const Color(0xFF9A6E00),
    'green' => d ? const Color(0xFF7EDC9A) : const Color(0xFF137333),
    'blue' => d ? const Color(0xFF8AB4F8) : const Color(0xFF1967D2),
    'purple' => d ? const Color(0xFFC9A7FF) : const Color(0xFF7B2CBF),
    'mute' => p.mute,
    _ => p.ink,
  };
}

/// A soft fill of colour [c], solid over the surface (text on it stays clear).
Color cvFill(String c, Palette p, {bool strong = false}) {
  if (c == 'ink' || c == 'mute') return Color.alphaBlend(p.ink.withAlpha(p.isDark ? 34 : 18), p.surface);
  return Color.alphaBlend(cvColor(c, p).withAlpha(p.isDark ? (strong ? 64 : 46) : (strong ? 70 : 40)), p.surface);
}

bool _rtl(String s) => RegExp(r'[֐-ࣿ]').hasMatch(s);

@immutable
class CvEl {
  const CvEl({
    required this.id,
    required this.kind,
    this.x = 0,
    this.y = 0,
    this.w = 0,
    this.h = 0,
    this.pts = const [],
    this.color = 'ink',
    this.fill = '',
    this.stroke = 2,
    this.text = '',
    this.size = 20,
    this.page,
    this.from,
    this.to,
    this.file,
  });
  final String id;
  final CvKind kind;

  /// Box of shapes, text, notes and page cards.
  final double x, y, w, h;

  /// Points of pen strokes, lines and arrows (board units).
  final List<Offset> pts;
  final String color, fill, text;
  final double stroke, size;

  /// The page a page card shows.
  final String? page;

  /// Elements a line or arrow is tied to: it follows them when they move.
  final String? from, to;

  /// The picture of an image (stored once in the vault's files/).
  final LcFileRef? file;

  bool get boxed => switch (kind) {
    CvKind.pen || CvKind.line || CvKind.arrow => false,
    _ => true,
  };
  bool get linkable => kind == CvKind.line || kind == CvKind.arrow;
  Rect get rect => Rect.fromLTWH(x, y, w, h);

  CvEl copyWith({
    double? x,
    double? y,
    double? w,
    double? h,
    List<Offset>? pts,
    String? color,
    String? fill,
    double? stroke,
    String? text,
    double? size,
    String? from,
    String? to,
    bool unlinkFrom = false,
    bool unlinkTo = false,
    String? id,
  }) => CvEl(
    id: id ?? this.id,
    kind: kind,
    x: x ?? this.x,
    y: y ?? this.y,
    w: w ?? this.w,
    h: h ?? this.h,
    pts: pts ?? this.pts,
    color: color ?? this.color,
    fill: fill ?? this.fill,
    stroke: stroke ?? this.stroke,
    text: text ?? this.text,
    size: size ?? this.size,
    page: page,
    from: unlinkFrom ? null : from ?? this.from,
    to: unlinkTo ? null : to ?? this.to,
    file: file,
  );

  CvEl moved(Offset d) => boxed ? copyWith(x: x + d.dx, y: y + d.dy) : copyWith(pts: [for (final p in pts) p + d]);

  static double _r(double v) => (v * 10).roundToDouble() / 10;

  Map<String, dynamic> toJson() => {
    'id': id,
    'k': kind.name,
    if (boxed) ...{
      'x': _r(x),
      'y': _r(y),
      'w': _r(w),
      'h': _r(h),
    } else
      'pts': [
        for (final p in pts) ...[_r(p.dx), _r(p.dy)],
      ],
    'c': color,
    if (fill.isNotEmpty) 'f': fill,
    if (stroke != 2) 's': stroke,
    if (text.isNotEmpty) 'text': text,
    if (kind == CvKind.text) 'size': size,
    if (page != null) 'page': page,
    if (from != null) 'from': from,
    if (to != null) 'to': to,
    if (file != null) 'file': file!.toJson(),
  };

  static CvEl? fromJson(Map<String, dynamic> j) {
    final kind = CvKind.values.where((k) => k.name == j['k']).firstOrNull;
    if (kind == null || j['id'] is! String) return null;
    double n(Object? v, double d) => v is num && v.isFinite ? v.toDouble() : d;
    final raw = j['pts'] is List ? (j['pts'] as List).whereType<num>().toList() : const <num>[];
    final el = CvEl(
      id: j['id'] as String,
      kind: kind,
      x: n(j['x'], 0),
      y: n(j['y'], 0),
      w: n(j['w'], 0).abs(),
      h: n(j['h'], 0).abs(),
      pts: [for (var i = 0; i + 1 < raw.length; i += 2) Offset(raw[i].toDouble(), raw[i + 1].toDouble())],
      color: j['c'] is String ? j['c'] as String : 'ink',
      fill: j['f'] is String ? j['f'] as String : '',
      stroke: n(j['s'], 2).clamp(1, 12),
      text: j['text'] is String ? j['text'] as String : '',
      size: n(j['size'], 20).clamp(8, 160),
      page: j['page'] as String?,
      from: j['from'] as String?,
      to: j['to'] as String?,
      file: LcFileRef.fromJson(j['file']),
    );
    if (!el.boxed && el.pts.isEmpty) return null;
    if (kind == CvKind.image && el.file == null) return null;
    return el;
  }
}

/// A page's first words for its card: prose only, without markup.
String cvPreview(LcPageDoc d) {
  const prose = {LcBlockType.text, LcBlockType.heading, LcBlockType.callout, LcBlockType.quote};
  final text = d.blocks
      .where((b) => prose.contains(b.type))
      .map((b) => b.text)
      .join(' ')
      .replaceAllMapped(RegExp(r'\[\[([^\]|]+)(\|([^\]]+))?\]\]'), (m) => m[3] ?? m[1]!)
      .replaceAllMapped(RegExp(r'\{\{(.+?)\}\}'), (m) => m[1]!)
      .replaceAll(RegExp(r'\*\*|__|==|~~|`'), '')
      .replaceAll(' :: ', ' — ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return text.length > 240 ? text.substring(0, 240) : text;
}

List<CvEl> cvRead(Map<String, dynamic>? canvas) => [for (final j in lcCanvasElements(canvas)) ?CvEl.fromJson(j)];

/// Where a line from a box's centre toward [toward] leaves the box.
Offset _edge(Rect r, Offset toward, {double gap = 6}) {
  final c = r.center;
  final d = toward - c;
  if (d.distance < 1e-6) return c;
  final sx = d.dx.abs() < 1e-6 ? double.infinity : (r.width / 2 + gap) / d.dx.abs();
  final sy = d.dy.abs() < 1e-6 ? double.infinity : (r.height / 2 + gap) / d.dy.abs();
  return c + d * math.min(math.min(sx, sy), 1.0);
}

/// The two ends of a line or arrow, following the elements it is tied to.
(Offset, Offset) cvEnds(CvEl a, Map<String, CvEl> byId) {
  var s = a.pts.first;
  var e = a.pts.last;
  final f = a.from == null ? null : byId[a.from];
  final t = a.to == null ? null : byId[a.to];
  if (f != null) s = f.rect.center;
  if (t != null) e = t.rect.center;
  if (f != null) s = _edge(f.rect, e);
  if (t != null) e = _edge(t.rect, s);
  return (s, e);
}

double _segDist(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len = ab.distanceSquared;
  if (len < 1e-9) return (p - a).distance;
  final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

// ---------------------------------------------------------------------------
// The view
// ---------------------------------------------------------------------------

enum _Mode { none, pan, move, resize, endpoint, create, pen, marquee, erase, pinch }

class LcCanvasView extends StatefulWidget {
  const LcCanvasView({super.key, required this.pageId, required this.onOpenPage});
  final String pageId;
  final ValueChanged<String> onOpenPage;

  @override
  State<LcCanvasView> createState() => _LcCanvasViewState();
}

class _LcCanvasViewState extends State<LcCanvasView> {
  late final LcController _lc = context.read<LcController>();
  LcPageDoc? _doc;
  List<CvEl> _els = [];
  final _undo = <List<CvEl>>[];
  final _redo = <List<CvEl>>[];
  Set<String> _sel = {};

  CvTool _tool = CvTool.select;
  String _color = 'ink', _fill = '';
  double _stroke = 2, _textSize = 20;

  Offset _pan = Offset.zero;
  double _zoom = 1;
  Size _size = Size.zero;
  bool _placed = false;

  // The drag in progress.
  _Mode _mode = _Mode.none;
  Offset _startW = Offset.zero, _startScreen = Offset.zero;
  List<CvEl> _before = const [];
  Map<String, CvEl> _orig = {};
  int _handle = -1;
  CvEl? _draft;
  Rect? _marquee;
  final Set<String> _erasing = {};
  String? _hoverLink;
  bool _moved = false;

  // Touch: two fingers pan and zoom.
  final Map<int, Offset> _touches = {};
  Offset _pinchC = Offset.zero;
  double _pinchD = 1, _pinchZoom = 1;
  Offset _pinchWorld = Offset.zero;
  Timer? _longPress;

  // Double click.
  DateTime _lastDown = DateTime(0);
  Offset _lastDownAt = Offset.zero;

  bool _space = false;
  MouseCursor _cursor = SystemMouseCursors.basic;

  // Text being typed.
  String? _editing;
  List<CvEl> _editBefore = const [];
  final _text = TextEditingController();
  final _textFocus = FocusNode();
  final _focus = FocusNode();

  final Map<String, String> _previews = {};
  Timer? _viewSave;

  // Pictures, decoded once by file hash.
  final Map<String, ui.Image> _images = {};
  final Set<String> _loading = {};

  // Where the mouse last was (pasted things go there).
  Offset? _hoverAt;
  bool _fileOver = false;

  // The notice at the bottom ("Adding the image…").
  String? _notice;
  bool _noticeBusy = false, _noticeDone = false;
  Timer? _noticeTimer;

  bool get _edit => _lc.authoring && _lc.local != null;
  Map<String, CvEl> get _byId => {for (final e in _els) e.id: e};

  @override
  void initState() {
    super.initState();
    _textFocus.addListener(() {
      if (!_textFocus.hasFocus && _editing != null && mounted) _endEdit();
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    final d = await _lc.doc(widget.pageId);
    if (!mounted) return;
    setState(() {
      _doc = d;
      _els = cvRead(d.canvas);
    });
  }

  @override
  void dispose() {
    _viewSave?.cancel();
    _longPress?.cancel();
    _noticeTimer?.cancel();
    for (final img in _images.values) {
      img.dispose();
    }
    if (_editing != null) _endEdit(notify: false);
    unawaited(_lc.flush(widget.pageId));
    _text.dispose();
    _textFocus.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ----- coordinates -------------------------------------------------------

  Offset _toWorld(Offset s) => (s - _pan) / _zoom;
  Offset _toScreen(Offset w) => w * _zoom + _pan;

  String get _viewKey => 'lc.canvas.view.${widget.pageId}';

  void _placeView() {
    if (_placed || _doc == null || _size.isEmpty) return;
    _placed = true;
    final saved = context.read<WorkspaceController>().preferences.getString(_viewKey)?.split(',').map(double.tryParse).toList();
    if (saved != null && saved.length == 3 && saved.every((v) => v != null && v.isFinite)) {
      _pan = Offset(saved[0]!, saved[1]!);
      _zoom = saved[2]!.clamp(0.1, 6);
    } else {
      _fit(animate: false);
    }
  }

  void _viewChanged() {
    _viewSave?.cancel();
    _viewSave = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      unawaited(context.read<WorkspaceController>().preferences.setString(_viewKey, '${_pan.dx.toStringAsFixed(1)},${_pan.dy.toStringAsFixed(1)},${_zoom.toStringAsFixed(3)}'));
    });
  }

  Rect? _contentBounds([Iterable<CvEl>? els]) {
    Rect? r;
    final byId = _byId;
    for (final e in els ?? _els) {
      final b = _bounds(e, byId);
      r = r == null ? b : r.expandToInclude(b);
    }
    return r;
  }

  void _fit({bool animate = true}) {
    final b = _contentBounds();
    if (b == null || _size.isEmpty) {
      _zoom = 1;
      _pan = Offset(_size.width / 2, _size.height / 3);
    } else {
      final z = math.min(math.min((_size.width - 120) / math.max(b.width, 1), (_size.height - 160) / math.max(b.height, 1)), 1.2).clamp(0.1, 6.0);
      _zoom = z;
      _pan = Offset(_size.width / 2, _size.height / 2 + 20) - b.center * z;
    }
    _viewChanged();
    if (animate) setState(() {});
  }

  void _zoomAt(Offset screen, double factor) {
    final w = _toWorld(screen);
    _zoom = (_zoom * factor).clamp(0.1, 6.0);
    _pan = screen - w * _zoom;
    _viewChanged();
    setState(() {});
  }

  // ----- geometry ----------------------------------------------------------

  Rect _bounds(CvEl e, Map<String, CvEl> byId) {
    if (e.boxed) return e.rect;
    final pts = e.linkable ? [cvEnds(e, byId).$1, cvEnds(e, byId).$2] : e.pts;
    var r = Rect.fromPoints(pts.first, pts.first);
    for (final p in pts) {
      r = r.expandToInclude(Rect.fromPoints(p, p));
    }
    return r.inflate(e.stroke / 2);
  }

  bool _hits(CvEl e, Offset w, double tol, Map<String, CvEl> byId) {
    final r = e.rect;
    switch (e.kind) {
      case CvKind.text || CvKind.note || CvKind.page || CvKind.image:
        return r.inflate(tol).contains(w);
      case CvKind.rect:
        if (!r.inflate(tol + e.stroke / 2).contains(w)) return false;
        return e.fill.isNotEmpty || e.text.isNotEmpty || !r.deflate(tol + e.stroke / 2).contains(w);
      case CvKind.ellipse || CvKind.diamond:
        final rx = math.max(r.width / 2, 1.0), ry = math.max(r.height / 2, 1.0);
        final dx = (w.dx - r.center.dx) / rx, dy = (w.dy - r.center.dy) / ry;
        final v = e.kind == CvKind.ellipse ? math.sqrt(dx * dx + dy * dy) : dx.abs() + dy.abs();
        final t = (tol + e.stroke / 2) / math.min(rx, ry);
        return (e.fill.isNotEmpty || e.text.isNotEmpty) ? v <= 1 + t : (v - 1).abs() <= t;
      case CvKind.pen || CvKind.line || CvKind.arrow:
        final pts = e.linkable ? [cvEnds(e, byId).$1, cvEnds(e, byId).$2] : e.pts;
        final t = tol + e.stroke / 2;
        if (pts.length == 1) return (pts.first - w).distance <= t;
        for (var i = 0; i + 1 < pts.length; i++) {
          if (_segDist(w, pts[i], pts[i + 1]) <= t) return true;
        }
        return false;
    }
  }

  CvEl? _hit(Offset w, {bool boxesOnly = false, String? except}) {
    final tol = 6 / _zoom;
    final byId = _byId;
    for (var i = _els.length - 1; i >= 0; i--) {
      final e = _els[i];
      if (e.id == except || (boxesOnly && !e.boxed)) continue;
      if (_hits(e, w, tol, byId)) return e;
    }
    return null;
  }

  /// Handles of the single selected element: corners of a box, or the two
  /// ends of a line. Returns their board positions.
  List<Offset> _handles() {
    if (_sel.length != 1 || !_edit) return const [];
    final e = _byId[_sel.first];
    if (e == null) return const [];
    if (e.linkable) {
      final (a, b) = cvEnds(e, _byId);
      return [a, b];
    }
    final r = _bounds(e, _byId);
    return [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft];
  }

  int _handleAt(Offset w) {
    final hs = _handles();
    for (var i = 0; i < hs.length; i++) {
      if ((hs[i] - w).distance <= 9 / _zoom) return i;
    }
    return -1;
  }

  // ----- text --------------------------------------------------------------

  TextStyle _style(double size, Color color, {FontWeight weight = FontWeight.w400}) {
    final base = DefaultTextStyle.of(context).style;
    return TextStyle(fontFamily: base.fontFamily, fontFamilyFallback: base.fontFamilyFallback, fontSize: size, height: 1.3, color: color, fontWeight: weight);
  }

  Size _measure(String text, double size) {
    final tp = TextPainter(
      text: TextSpan(text: text.isEmpty ? ' ' : text, style: _style(size, Colors.black)),
      textDirection: _rtl(text) ? TextDirection.rtl : TextDirection.ltr,
    )..layout();
    return Size(math.max(tp.width, size * .6) + 2, tp.height);
  }

  double _noteHeight(CvEl e) {
    final tp = TextPainter(
      text: TextSpan(text: e.text.isEmpty ? ' ' : e.text, style: _style(16, Colors.black)),
      textDirection: _rtl(e.text) ? TextDirection.rtl : TextDirection.ltr,
    )..layout(maxWidth: math.max(e.w - 28, 20));
    return math.max(e.h, tp.height + 28);
  }

  // ----- changes -----------------------------------------------------------

  void _record(List<CvEl> before) {
    _undo.add(before);
    if (_undo.length > 200) _undo.removeAt(0);
    _redo.clear();
  }

  /// Saves the drawing (written shortly after; see LcController.updateDoc).
  void _save() {
    final d = _doc;
    if (d == null || !_edit) return;
    _doc = d.copyWith(
      canvas: {
        'v': 1,
        'els': [for (final e in _els) e.toJson()],
      },
    );
    _lc.updateDoc(_doc!);
  }

  void _change(List<CvEl> next, {List<CvEl>? before}) {
    _record(before ?? _els);
    setState(() => _els = next);
    _save();
  }

  void _undoRedo(bool undo) {
    final from = undo ? _undo : _redo;
    if (from.isEmpty) return;
    (undo ? _redo : _undo).add(_els);
    setState(() {
      _els = from.removeLast();
      _sel = _sel.where((id) => _els.any((e) => e.id == id)).toSet();
    });
    _save();
  }

  /// Removes elements; lines tied to them keep their last position.
  List<CvEl> _without(Set<String> ids) {
    final byId = _byId;
    return [
      for (final e in _els)
        if (!ids.contains(e.id))
          if (e.linkable && (ids.contains(e.from) || ids.contains(e.to))) _bake(e, byId, keepFrom: !ids.contains(e.from), keepTo: !ids.contains(e.to)) else e,
    ];
  }

  /// A line with its ends written down where they are now.
  CvEl _bake(CvEl e, Map<String, CvEl> byId, {bool keepFrom = true, bool keepTo = true}) {
    final (a, b) = cvEnds(e, byId);
    return e.copyWith(pts: [a, b], unlinkFrom: !keepFrom, unlinkTo: !keepTo);
  }

  void _delete() {
    if (_sel.isEmpty || !_edit) return;
    _change(_without(_sel));
    setState(() => _sel = {});
  }

  void _duplicate() {
    if (_sel.isEmpty || !_edit) return;
    final ids = <String, String>{for (final id in _sel) id: lcNewId()};
    final copies = [
      for (final e in _els)
        if (_sel.contains(e.id))
          (e.linkable ? _bake(e, _byId) : e).moved(Offset(24, 24)).copyWith(id: ids[e.id], from: ids[e.from], to: ids[e.to], unlinkFrom: !ids.containsKey(e.from), unlinkTo: !ids.containsKey(e.to)),
    ];
    _change([..._els, ...copies]);
    setState(() => _sel = copies.map((e) => e.id).toSet());
  }

  void _order(bool front) {
    if (_sel.isEmpty || !_edit) return;
    final picked = _els.where((e) => _sel.contains(e.id)).toList();
    final rest = _els.where((e) => !_sel.contains(e.id)).toList();
    _change(front ? [...rest, ...picked] : [...picked, ...rest]);
  }

  void _restyle({String? color, String? fill, double? stroke, double? size}) {
    setState(() {
      if (color != null) _color = color;
      if (fill != null) _fill = fill;
      if (stroke != null) _stroke = stroke;
      if (size != null) _textSize = size;
    });
    if (_sel.isEmpty || !_edit) return;
    _change([
      for (final e in _els)
        if (_sel.contains(e.id)) _restyled(e, color: color, fill: fill, stroke: stroke, size: size) else e,
    ]);
  }

  CvEl _restyled(CvEl e, {String? color, String? fill, double? stroke, double? size}) {
    if (e.kind == CvKind.image) return e;
    var n = e.copyWith(color: color, fill: e.kind == CvKind.page || e.kind == CvKind.text ? null : fill, stroke: stroke);
    if (size != null && e.kind == CvKind.text) {
      final m = _measure(e.text, size);
      n = n.copyWith(size: size, w: m.width, h: m.height);
    }
    return n;
  }

  // ----- adding things ------------------------------------------------------

  CvEl _newText(Offset at) {
    final m = _measure('', _textSize);
    return CvEl(id: lcNewId(), kind: CvKind.text, x: at.dx, y: at.dy - m.height / 2, w: m.width, h: m.height, color: _color, size: _textSize);
  }

  void _addAndEdit(CvEl e) {
    final before = _els;
    setState(() {
      _els = [..._els, e];
      _sel = {e.id};
    });
    _startEdit(e, before: before);
  }

  Future<void> _addPage({Offset? at}) async {
    final picked = await _pickPage(context, here: widget.pageId);
    if (picked == null || !mounted) return;
    _placePage(picked, at ?? _toWorld(_size.center(Offset.zero)));
  }

  void _placePage(LcPage page, Offset center) {
    if (page.id == widget.pageId) return;
    const w = 260.0, h = 128.0;
    final card = CvEl(id: lcNewId(), kind: CvKind.page, x: center.dx - w / 2, y: center.dy - h / 2, w: w, h: h, color: 'ink', text: '', page: page.id);
    // The title is kept for search and for a card whose page was deleted.
    _change([..._els, card.copyWith(text: page.title)]);
    setState(() {
      _sel = {card.id};
      _tool = CvTool.select;
    });
  }

  // ----- typing --------------------------------------------------------------

  void _startEdit(CvEl e, {List<CvEl>? before}) {
    if (!_edit || e.kind == CvKind.page || e.kind == CvKind.image || !e.boxed) return;
    _editBefore = before ?? _els;
    _editing = e.id;
    _text.text = e.text;
    _text.selection = TextSelection(baseOffset: 0, extentOffset: e.text.length);
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _textFocus.requestFocus());
  }

  void _typed(String v) {
    final id = _editing;
    if (id == null) return;
    setState(() {
      _els = [
        for (final e in _els)
          if (e.id == id) _withText(e, v) else e,
      ];
    });
  }

  CvEl _withText(CvEl e, String v) {
    if (e.kind == CvKind.text) {
      final m = _measure(v, e.size);
      return e.copyWith(text: v, w: m.width, h: m.height);
    }
    if (e.kind == CvKind.note) {
      final n = e.copyWith(text: v);
      return n.copyWith(h: _noteHeight(n.copyWith(h: 120)));
    }
    return e.copyWith(text: v);
  }

  void _endEdit({bool notify = true}) {
    final id = _editing;
    if (id == null) return;
    _editing = null;
    final e = _byId[id];
    var next = _els;
    // Empty text goes away.
    if (e != null && e.kind == CvKind.text && e.text.trim().isEmpty) {
      next = _els.where((x) => x.id != id).toList();
      _sel.remove(id);
    }
    final changed = next.length != _editBefore.length || !identical(e, _editBefore.where((x) => x.id == id).firstOrNull);
    if (changed) {
      _record(_editBefore);
      _els = next;
      _save();
    }
    if (notify && mounted) setState(() {});
    if (mounted) _focus.requestFocus();
  }

  // ----- pointer -------------------------------------------------------------

  void _down(PointerDownEvent ev) {
    if (_editing != null) _endEdit();
    if (!_focus.hasFocus) _focus.requestFocus();
    _touches[ev.pointer] = ev.localPosition;
    if (_touches.length == 2) {
      _cancelDrag();
      _startPinch();
      return;
    }
    if (_touches.length > 2) return;
    if (ev.buttons & kSecondaryMouseButton != 0) {
      unawaited(_menu(ev.localPosition, ev.position));
      return;
    }
    final w = _toWorld(ev.localPosition);
    _startW = w;
    _startScreen = ev.localPosition;
    _before = _els;
    _moved = false;

    // Double click / double tap.
    final now = DateTime.now();
    final twice = now.difference(_lastDown) < const Duration(milliseconds: 350) && (ev.localPosition - _lastDownAt).distance < 10;
    _lastDown = twice ? DateTime(0) : now;
    _lastDownAt = ev.localPosition;

    if (ev.buttons & kMiddleMouseButton != 0 || _space || _tool == CvTool.hand || (!_edit && _tool != CvTool.select)) {
      _mode = _Mode.pan;
      setState(() => _cursor = SystemMouseCursors.grabbing);
      return;
    }

    switch (_tool) {
      case CvTool.select:
        if (twice) {
          _doubleTap(w);
          return;
        }
        final h = _edit ? _handleAt(w) : -1;
        if (h >= 0) {
          final e = _byId[_sel.first]!;
          _orig = {e.id: e.linkable ? _bake(e, _byId) : e};
          _handle = h;
          _mode = e.linkable ? _Mode.endpoint : _Mode.resize;
          return;
        }
        final hit = _hit(w);
        final shift = HardwareKeyboard.instance.isShiftPressed;
        if (hit != null) {
          setState(() {
            if (shift) {
              _sel = _sel.contains(hit.id) ? ({..._sel}..remove(hit.id)) : {..._sel, hit.id};
            } else if (!_sel.contains(hit.id)) {
              _sel = {hit.id};
            }
          });
          if (_edit && _sel.contains(hit.id)) {
            final byId = _byId;
            _orig = {
              for (final e in _els)
                if (_sel.contains(e.id))
                  // A line moved on its own lets go of what it is tied to.
                  e.id: e.linkable ? _bake(e, byId, keepFrom: _sel.contains(e.from), keepTo: _sel.contains(e.to)) : e,
            };
            _mode = _Mode.move;
          }
          if (ev.kind == PointerDeviceKind.touch) _armLongPress(ev);
        } else {
          if (!shift) setState(() => _sel = {});
          if (ev.kind == PointerDeviceKind.touch) {
            _mode = _Mode.pan;
            _armLongPress(ev);
          } else {
            _mode = _Mode.marquee;
          }
        }
      case CvTool.pen:
        _mode = _Mode.pen;
        _draft = CvEl(id: lcNewId(), kind: CvKind.pen, pts: [w], color: _color, stroke: _stroke);
        setState(() {});
      case CvTool.rect || CvTool.ellipse || CvTool.diamond:
        _mode = _Mode.create;
        final kind = switch (_tool) {
          CvTool.ellipse => CvKind.ellipse,
          CvTool.diamond => CvKind.diamond,
          _ => CvKind.rect,
        };
        _draft = CvEl(id: lcNewId(), kind: kind, x: w.dx, y: w.dy, color: _color, fill: _fill, stroke: _stroke);
      case CvTool.arrow || CvTool.line:
        _mode = _Mode.create;
        final from = _hit(w, boxesOnly: true);
        _draft = CvEl(id: lcNewId(), kind: _tool == CvTool.arrow ? CvKind.arrow : CvKind.line, pts: [w, w], color: _color, stroke: _stroke, from: from?.id);
      case CvTool.text:
        final hit = _hit(w, boxesOnly: true);
        if (hit != null && hit.kind != CvKind.page && hit.kind != CvKind.image) {
          setState(() => _sel = {hit.id});
          _startEdit(hit);
        } else {
          _addAndEdit(_newText(w));
        }
        _tool = CvTool.select;
      case CvTool.note:
        const nw = 200.0, nh = 140.0;
        _addAndEdit(CvEl(id: lcNewId(), kind: CvKind.note, x: w.dx - nw / 2, y: w.dy - nh / 2, w: nw, h: nh, color: 'ink', fill: _fill.isEmpty ? 'yellow' : _fill));
        _tool = CvTool.select;
      case CvTool.eraser:
        _mode = _Mode.erase;
        _erase(w);
      case CvTool.hand:
        break;
    }
  }

  void _armLongPress(PointerDownEvent ev) {
    _longPress?.cancel();
    _longPress = Timer(const Duration(milliseconds: 550), () {
      if (!mounted || _moved || _touches.length != 1) return;
      _cancelDrag();
      unawaited(_menu(ev.localPosition, null));
    });
  }

  void _erase(Offset w) {
    final hit = _hit(w);
    if (hit != null && _erasing.add(hit.id)) setState(() {});
  }

  void _move(PointerMoveEvent ev) {
    if (!_touches.containsKey(ev.pointer)) return;
    _touches[ev.pointer] = ev.localPosition;
    if (_mode == _Mode.pinch) {
      _updatePinch();
      return;
    }
    if ((ev.localPosition - _startScreen).distance > 4) {
      _moved = true;
      _longPress?.cancel();
    }
    final w = _toWorld(ev.localPosition);
    final shift = HardwareKeyboard.instance.isShiftPressed;
    switch (_mode) {
      case _Mode.pan:
        setState(() => _pan += ev.delta);
        _viewChanged();
      case _Mode.move:
        if (!_moved) return;
        final d = w - _startW;
        setState(() {
          _els = [for (final e in _els) _orig.containsKey(e.id) ? _orig[e.id]!.moved(d) : e];
        });
      case _Mode.resize:
        final e = _orig.values.first;
        final r = _bounds(e, _byId);
        final fixed = [r.bottomRight, r.bottomLeft, r.topLeft, r.topRight][_handle];
        var to = w;
        if (shift || e.kind == CvKind.text || e.kind == CvKind.image) {
          // Keep the shape's proportions.
          final ratio = r.width / math.max(r.height, 1e-6);
          final dy = (to.dy - fixed.dy).abs();
          final dx = dy * ratio;
          to = Offset(fixed.dx + (to.dx >= fixed.dx ? dx : -dx), to.dy);
        }
        final nr = Rect.fromPoints(fixed, to);
        setState(() {
          _els = [for (final x in _els) x.id == e.id ? _resized(e, r, nr) : x];
        });
      case _Mode.endpoint:
        final e = _orig.values.first;
        final target = _hit(w, boxesOnly: true, except: e.id);
        final pts = [...e.pts];
        pts[_handle] = w;
        final next = _handle == 0 ? e.copyWith(pts: pts, from: target?.id, unlinkFrom: target == null) : e.copyWith(pts: pts, to: target?.id, unlinkTo: target == null);
        setState(() {
          _hoverLink = target?.id;
          _els = [for (final x in _els) x.id == e.id ? next : x];
        });
      case _Mode.create:
        final d = _draft!;
        if (d.linkable) {
          final target = _hit(w, boxesOnly: true);
          var end = w;
          if (shift) {
            // Snap to 15° steps.
            final v = w - d.pts.first;
            final a = (math.atan2(v.dy, v.dx) / (math.pi / 12)).round() * (math.pi / 12);
            end = d.pts.first + Offset(math.cos(a), math.sin(a)) * v.distance;
          }
          setState(() {
            _hoverLink = target?.id == d.from ? null : target?.id;
            _draft = d.copyWith(pts: [d.pts.first, end], to: _hoverLink, unlinkTo: _hoverLink == null);
          });
        } else {
          var to = w;
          if (shift) {
            final s = math.max((w.dx - _startW.dx).abs(), (w.dy - _startW.dy).abs());
            to = Offset(_startW.dx + s * (w.dx >= _startW.dx ? 1 : -1), _startW.dy + s * (w.dy >= _startW.dy ? 1 : -1));
          }
          final r = Rect.fromPoints(_startW, to);
          setState(() => _draft = d.copyWith(x: r.left, y: r.top, w: r.width, h: r.height));
        }
      case _Mode.pen:
        final d = _draft!;
        if ((w - d.pts.last).distance * _zoom < 1.5) return;
        setState(() => _draft = d.copyWith(pts: [...d.pts, w]));
      case _Mode.marquee:
        setState(() => _marquee = Rect.fromPoints(_startW, w));
      case _Mode.erase:
        _erase(w);
      case _Mode.none || _Mode.pinch:
        break;
    }
  }

  CvEl _resized(CvEl e, Rect from, Rect to) {
    final minW = e.kind == CvKind.page ? 180.0 : 12.0;
    final minH = e.kind == CvKind.page ? 72.0 : 12.0;
    var r = to;
    if (r.width < minW) r = Rect.fromLTWH(to.left, r.top, minW, r.height);
    if (r.height < minH) r = Rect.fromLTWH(r.left, r.top, r.width, minH);
    switch (e.kind) {
      case CvKind.text:
        final size = (e.size * r.height / math.max(from.height, 1)).clamp(8.0, 160.0);
        final m = _measure(e.text, size);
        return e.copyWith(x: r.left, y: r.top, w: m.width, h: m.height, size: size);
      case CvKind.pen:
        final sx = r.width / math.max(from.width, 1e-6), sy = r.height / math.max(from.height, 1e-6);
        return e.copyWith(pts: [for (final p in e.pts) Offset(r.left + (p.dx - from.left) * sx, r.top + (p.dy - from.top) * sy)]);
      case CvKind.note:
        final n = e.copyWith(x: r.left, y: r.top, w: r.width, h: r.height);
        return n.copyWith(h: _noteHeight(n));
      default:
        return e.copyWith(x: r.left, y: r.top, w: r.width, h: r.height);
    }
  }

  void _up(PointerEvent ev) {
    _longPress?.cancel();
    final wasPinch = _mode == _Mode.pinch;
    _touches.remove(ev.pointer);
    if (wasPinch) {
      if (_touches.isEmpty) _mode = _Mode.none;
      return;
    }
    if (_touches.isNotEmpty) return;
    final mode = _mode;
    _mode = _Mode.none;
    _hoverLink = null;
    switch (mode) {
      case _Mode.pan:
        setState(() => _cursor = _tool == CvTool.hand || _space ? SystemMouseCursors.grab : SystemMouseCursors.basic);
      case _Mode.move || _Mode.resize || _Mode.endpoint:
        if (_moved) {
          _record(_before);
          _save();
        }
        setState(() {});
      case _Mode.create:
        var d = _draft!;
        _draft = null;
        if (d.linkable) {
          if ((d.pts.last - d.pts.first).distance * _zoom < 6) {
            // A click: a short line to the right.
            d = d.copyWith(pts: [d.pts.first, d.pts.first + const Offset(140, 0)]);
          }
        } else if (d.w * _zoom < 6 || d.h * _zoom < 6) {
          // A click (or a tap): a shape of a usual size.
          const s = Size(160, 100);
          d = d.copyWith(x: _startW.dx - s.width / 2, y: _startW.dy - s.height / 2, w: d.kind == CvKind.rect ? s.width : 120, h: d.kind == CvKind.rect ? s.height : 120);
        }
        _change([..._els, d]);
        setState(() {
          _sel = {d.id};
          _tool = CvTool.select;
        });
      case _Mode.pen:
        final d = _draft!;
        _draft = null;
        _change([
          ..._els,
          d.pts.length == 1 ? d.copyWith(pts: [d.pts.first, d.pts.first + const Offset(.1, .1)]) : d,
        ]);
      case _Mode.marquee:
        final m = _marquee;
        final byId = _byId;
        setState(() {
          if (m != null) {
            final inside = _els.where((e) => m.contains(_bounds(e, byId).topLeft) && m.contains(_bounds(e, byId).bottomRight)).map((e) => e.id);
            _sel = HardwareKeyboard.instance.isShiftPressed ? {..._sel, ...inside} : inside.toSet();
          }
          _marquee = null;
        });
      case _Mode.erase:
        if (_erasing.isNotEmpty) {
          final gone = {..._erasing};
          _erasing.clear();
          _change(_without(gone));
          setState(() => _sel = _sel.difference(gone));
        }
      case _Mode.none || _Mode.pinch:
        break;
    }
  }

  void _cancelDrag() {
    _longPress?.cancel();
    if (_mode == _Mode.move || _mode == _Mode.resize || _mode == _Mode.endpoint) _els = _before;
    _draft = null;
    _marquee = null;
    _erasing.clear();
    _hoverLink = null;
    _mode = _Mode.none;
    setState(() {});
  }

  void _startPinch() {
    final ps = _touches.values.toList();
    _pinchC = (ps[0] + ps[1]) / 2;
    _pinchD = math.max((ps[0] - ps[1]).distance, 1);
    _pinchZoom = _zoom;
    _pinchWorld = _toWorld(_pinchC);
    _mode = _Mode.pinch;
  }

  void _updatePinch() {
    if (_touches.length < 2) return;
    final ps = _touches.values.take(2).toList();
    final c = (ps[0] + ps[1]) / 2;
    final d = math.max((ps[0] - ps[1]).distance, 1);
    setState(() {
      _zoom = (_pinchZoom * d / _pinchD).clamp(0.1, 6.0);
      _pan = c - _pinchWorld * _zoom;
    });
    _pinchC = c;
    _viewChanged();
  }

  void _signal(PointerSignalEvent ev) {
    if (ev is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(ev, (e) {
      final s = e as PointerScrollEvent;
      final keys = HardwareKeyboard.instance;
      if (keys.isControlPressed || keys.isMetaPressed) {
        _zoomAt(s.localPosition, math.exp(-s.scrollDelta.dy / 400));
      } else {
        final d = keys.isShiftPressed ? Offset(s.scrollDelta.dy, s.scrollDelta.dx) : s.scrollDelta;
        setState(() => _pan -= d);
        _viewChanged();
      }
    });
  }

  double _panZoomStart = 1;
  void _panZoomUpdate(PointerPanZoomUpdateEvent ev) {
    setState(() => _pan += ev.panDelta);
    if (ev.scale != 1) {
      final target = (_panZoomStart * ev.scale).clamp(0.1, 6.0);
      _zoomAt(ev.localPosition, target / _zoom);
    }
    _viewChanged();
  }

  void _hover(PointerHoverEvent ev) {
    _hoverAt = ev.localPosition;
    final w = _toWorld(ev.localPosition);
    MouseCursor c;
    if (_space || _tool == CvTool.hand) {
      c = SystemMouseCursors.grab;
    } else if (_tool == CvTool.select) {
      final h = _edit ? _handleAt(w) : -1;
      final e = _sel.length == 1 ? _byId[_sel.first] : null;
      if (h >= 0 && e != null) {
        c = e.linkable ? SystemMouseCursors.precise : (h.isEven ? SystemMouseCursors.resizeUpLeftDownRight : SystemMouseCursors.resizeUpRightDownLeft);
      } else {
        final hit = _hit(w);
        c = hit == null ? SystemMouseCursors.basic : (hit.kind == CvKind.page && !_edit ? SystemMouseCursors.click : SystemMouseCursors.move);
      }
    } else if (_tool == CvTool.text) {
      c = SystemMouseCursors.text;
    } else {
      c = SystemMouseCursors.precise;
    }
    if (c != _cursor) setState(() => _cursor = c);
  }

  void _doubleTap(Offset w) {
    final hit = _hit(w);
    if (hit == null) {
      if (_edit) _addAndEdit(_newText(w));
      return;
    }
    if (hit.kind == CvKind.page) {
      if (hit.page != null && context.read<WorkspaceController>().lcPage(hit.page) != null) widget.onOpenPage(hit.page!);
      return;
    }
    setState(() => _sel = {hit.id});
    _startEdit(hit);
  }

  // ----- keys ------------------------------------------------------------------

  KeyEventResult _key(FocusNode node, KeyEvent ev) {
    if (_editing != null) return KeyEventResult.ignored;
    final k = ev.logicalKey;
    if (k == LogicalKeyboardKey.space) {
      final down = ev is! KeyUpEvent;
      if (down != _space) setState(() => _space = down);
      return KeyEventResult.handled;
    }
    if (ev is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final ctrl = keys.isControlPressed || keys.isMetaPressed;
    if (ctrl) {
      if (k == LogicalKeyboardKey.keyZ) {
        _undoRedo(!keys.isShiftPressed);
      } else if (k == LogicalKeyboardKey.keyY) {
        _undoRedo(false);
      } else if (k == LogicalKeyboardKey.keyA) {
        setState(() => _sel = _els.map((e) => e.id).toSet());
      } else if (k == LogicalKeyboardKey.keyD) {
        _duplicate();
      } else if (k == LogicalKeyboardKey.keyV) {
        unawaited(_paste());
      } else if (k == LogicalKeyboardKey.keyC) {
        unawaited(_copy());
      } else if (k == LogicalKeyboardKey.keyX) {
        unawaited(_copy(cut: true));
      } else if (k == LogicalKeyboardKey.digit0) {
        _zoomAt(_size.center(Offset.zero), 1 / _zoom);
      } else if (k == LogicalKeyboardKey.equal || k == LogicalKeyboardKey.add) {
        _zoomAt(_size.center(Offset.zero), 1.2);
      } else if (k == LogicalKeyboardKey.minus) {
        _zoomAt(_size.center(Offset.zero), 1 / 1.2);
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.delete || k == LogicalKeyboardKey.backspace) {
      _delete();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      setState(() {
        _sel = {};
        _tool = CvTool.select;
      });
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter && _sel.length == 1) {
      final e = _byId[_sel.first];
      if (e?.kind == CvKind.page) {
        widget.onOpenPage(e!.page!);
      } else if (e != null) {
        _startEdit(e);
      }
      return KeyEventResult.handled;
    }
    final arrows = {
      LogicalKeyboardKey.arrowLeft: const Offset(-1, 0),
      LogicalKeyboardKey.arrowRight: const Offset(1, 0),
      LogicalKeyboardKey.arrowUp: const Offset(0, -1),
      LogicalKeyboardKey.arrowDown: const Offset(0, 1),
    };
    if (arrows.containsKey(k) && _sel.isNotEmpty && _edit) {
      final d = arrows[k]! * (keys.isShiftPressed ? 20 : 2);
      final byId = _byId;
      _change([
        for (final e in _els)
          if (_sel.contains(e.id)) (e.linkable ? _bake(e, byId, keepFrom: _sel.contains(e.from), keepTo: _sel.contains(e.to)) : e).moved(d) else e,
      ]);
      return KeyEventResult.handled;
    }
    if (keys.isShiftPressed && k == LogicalKeyboardKey.digit1) {
      _fit();
      return KeyEventResult.handled;
    }
    final tool = {
      LogicalKeyboardKey.keyV: CvTool.select,
      LogicalKeyboardKey.keyH: CvTool.hand,
      if (_edit) ...{
        LogicalKeyboardKey.keyP: CvTool.pen,
        LogicalKeyboardKey.keyR: CvTool.rect,
        LogicalKeyboardKey.keyO: CvTool.ellipse,
        LogicalKeyboardKey.keyD: CvTool.diamond,
        LogicalKeyboardKey.keyA: CvTool.arrow,
        LogicalKeyboardKey.keyL: CvTool.line,
        LogicalKeyboardKey.keyT: CvTool.text,
        LogicalKeyboardKey.keyN: CvTool.note,
        LogicalKeyboardKey.keyE: CvTool.eraser,
      },
    }[k];
    if (tool != null) {
      _setTool(tool);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyG && _edit) {
      unawaited(_addPage());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _setTool(CvTool t) => setState(() {
    _tool = t;
    if (t != CvTool.select) _sel = {};
    _cursor = t == CvTool.hand ? SystemMouseCursors.grab : SystemMouseCursors.basic;
  });

  // ----- menus -------------------------------------------------------------------

  Future<void> _menu(Offset local, Offset? global) async {
    final t = LcText.read(context);
    final w = _toWorld(local);
    final hit = _hit(w);
    if (hit != null && !_sel.contains(hit.id)) setState(() => _sel = {hit.id});
    final page = hit?.kind == CvKind.page ? context.read<WorkspaceController>().lcPage(hit!.page) : null;
    final choice = await showContextMenu(
      context,
      at: global,
      items: [
        if (page != null) LcMenuItem('open', t('Open page'), icon: LcIcons.forward),
        if (hit != null && _edit) ...[
          if (hit.boxed && hit.kind != CvKind.page && hit.kind != CvKind.image) LcMenuItem('text', t('Edit text'), icon: LcIcons.edit),
          LcMenuItem('copy', t('Copy'), icon: Icons.content_copy_rounded, shortcut: 'Ctrl+C'),
          LcMenuItem('cut', t('Cut'), icon: Icons.content_cut_rounded, shortcut: 'Ctrl+X'),
          LcMenuItem('dup', t('Duplicate'), icon: LcIcons.duplicate, shortcut: 'Ctrl+D'),
          LcMenuItem('front', t('Bring to front'), icon: Icons.flip_to_front_rounded),
          LcMenuItem('back', t('Send to back'), icon: Icons.flip_to_back_rounded),
          const LcMenuItem.divider(),
          LcMenuItem('delete', t('Delete'), icon: LcIcons.delete, shortcut: 'Del', destructive: true),
        ],
        if (hit == null) ...[
          if (_edit) ...[
            LcMenuItem('page', t('Add a page card…'), icon: LcIcons.notes, shortcut: 'G'),
            LcMenuItem('note', t('Add a note'), icon: Icons.sticky_note_2_outlined, shortcut: 'N'),
            LcMenuItem('textHere', t('Add text'), icon: Icons.title_rounded, shortcut: 'T'),
            LcMenuItem('paste', t('Paste'), icon: Icons.content_paste_rounded, shortcut: 'Ctrl+V'),
            const LcMenuItem.divider(),
          ],
          LcMenuItem('fit', t('Show everything'), icon: Icons.fit_screen_rounded, shortcut: 'Shift+1'),
          if (_els.isNotEmpty) LcMenuItem('all', t('Select all'), icon: Icons.select_all_rounded, shortcut: 'Ctrl+A'),
        ],
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'open':
        widget.onOpenPage(page!.id);
      case 'text':
        _startEdit(hit!);
      case 'dup':
        _duplicate();
      case 'copy' || 'cut':
        await _copy(cut: choice == 'cut');
      case 'front' || 'back':
        _order(choice == 'front');
      case 'delete':
        _delete();
      case 'page':
        await _addPage(at: w);
      case 'note':
        const nw = 200.0, nh = 140.0;
        _addAndEdit(CvEl(id: lcNewId(), kind: CvKind.note, x: w.dx - nw / 2, y: w.dy - nh / 2, w: nw, h: nh, fill: 'yellow'));
      case 'textHere':
        _addAndEdit(_newText(w));
      case 'paste':
        await _paste(at: w);
      case 'fit':
        _fit();
      case 'all':
        setState(() => _sel = _els.map((e) => e.id).toSet());
    }
  }

  // ----- copy and paste ---------------------------------------------------------

  /// What Ctrl+C took from a canvas; pasted while the clipboard still holds
  /// the text it put there (so copying anything else wins).
  static ({List<CvEl> els, String text})? _clip;

  static bool _isImageName(String name) => RegExp(r'\.(png|jpe?g|gif|webp|bmp)$', caseSensitive: false).hasMatch(name);

  Offset _pasteSpot() {
    final h = _hoverAt;
    final s = h != null && (Offset.zero & _size).contains(h) ? h : _size.center(Offset.zero);
    return _toWorld(s);
  }

  void _say(String? text, {bool busy = false, bool done = false, Duration? hold}) {
    _noticeTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _notice = text;
      _noticeBusy = busy;
      _noticeDone = done;
    });
    if (text != null && hold != null) {
      _noticeTimer = Timer(hold, () {
        if (mounted) setState(() => _notice = null);
      });
    }
  }

  Future<void> _copy({bool cut = false}) async {
    if (_sel.isEmpty) return;
    final t = LcText.read(context);
    final byId = _byId;
    final picked = [
      for (final e in _els)
        if (_sel.contains(e.id)) e.linkable ? _bake(e, byId, keepFrom: _sel.contains(e.from), keepTo: _sel.contains(e.to)) : e,
    ];
    final words = picked.map((e) => e.kind == CvKind.page ? '' : e.text).where((x) => x.trim().isNotEmpty).join('\n');
    final text = words.isNotEmpty ? words : t('[LearnCraft canvas: {n} items]', {'n': picked.length});
    _clip = (els: picked, text: text);
    await Clipboard.setData(ClipboardData(text: text));
    if (cut && _edit) {
      _delete();
    }
    _say(cut ? t('Cut {n}', {'n': _items(t, picked.length)}) : t('Copied {n}', {'n': _items(t, picked.length)}), done: true, hold: const Duration(milliseconds: 1300));
  }

  static String _items(LcText t, int n) => n == 1 ? t('1 item') : t('{n} items', {'n': n});

  /// Puts copied elements down around [at], with new ids; lines between
  /// them stay tied.
  void _pasteElements(List<CvEl> els, Offset at) {
    final ids = {for (final e in els) e.id: lcNewId()};
    final byId = {for (final e in els) e.id: e};
    Rect? box;
    for (final e in els) {
      final b = _bounds(e, byId);
      box = box == null ? b : box.expandToInclude(b);
    }
    final shift = at - (box?.center ?? at);
    final copies = [for (final e in els) e.moved(shift).copyWith(id: ids[e.id], from: ids[e.from], to: ids[e.to], unlinkFrom: !ids.containsKey(e.from), unlinkTo: !ids.containsKey(e.to))];
    _change([..._els, ...copies]);
    setState(() {
      _sel = copies.map((e) => e.id).toSet();
      _tool = CvTool.select;
    });
  }

  /// Ctrl+V: copied canvas elements, text, a picture, or picture files.
  Future<void> _paste({Offset? at}) async {
    if (!_edit) return;
    final t = LcText.read(context);
    final where = at ?? _pasteSpot();
    try {
      final text = (await Clipboard.getData('text/plain'))?.text ?? '';
      final clip = _clip;
      if (clip != null && text == clip.text) {
        _pasteElements(clip.els, where);
        return;
      }
      if (text.trim().isNotEmpty) {
        final m = _measure(text.trim(), _textSize);
        final e = CvEl(id: lcNewId(), kind: CvKind.text, x: where.dx - m.width / 2, y: where.dy - m.height / 2, w: m.width, h: m.height, color: _color, size: _textSize, text: text.trim());
        _change([..._els, e]);
        setState(() => _sel = {e.id});
        return;
      }
      _say(t('Pasting…'), busy: true);
      Uint8List? bytes;
      try {
        bytes = await Pasteboard.image;
      } catch (_) {
        // No picture reader on this device.
      }
      if (bytes != null && bytes.isNotEmpty) {
        final data = bytes;
        await _addImages([('pasted-${DateTime.now().millisecondsSinceEpoch}.png', () async => data)], where);
        return;
      }
      var files = const <String>[];
      if (!kIsWeb) {
        try {
          files = await Pasteboard.files();
        } catch (_) {
          // No file list on this device.
        }
      }
      final pics = files.where(_isImageName).toList();
      if (pics.isNotEmpty) {
        await _addImages([for (final f in pics) (f.split(RegExp(r'[\\/]')).last, () => LcIo.readBytes(f))], where);
        return;
      }
      _say(t('Nothing to paste. Copy a picture, some text or canvas items first.'), hold: const Duration(milliseconds: 2600));
    } catch (e) {
      _say(t('Could not paste: {e}', {'e': e}), hold: const Duration(seconds: 4));
    }
  }

  Future<ui.Image?> _decode(Uint8List bytes) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final desc = await ui.ImageDescriptor.encoded(buffer);
      // Big photos are shown from a smaller copy (the file keeps every pixel).
      final codec = await desc.instantiateCodec(targetWidth: desc.width > 2400 ? 2400 : null);
      return (await codec.getNextFrame()).image;
    } catch (_) {
      return null;
    }
  }

  /// Adds pictures around [at], showing progress in the notice.
  Future<void> _addImages(List<(String, Future<Uint8List> Function())> items, Offset at) async {
    final t = LcText.read(context);
    _say(items.length == 1 ? t('Adding the image…') : t('Adding {n} images…', {'n': items.length}), busy: true);
    final added = <CvEl>[];
    var o = at;
    for (final (name, read) in items) {
      final bytes = await read();
      final img = await _decode(bytes);
      if (img == null || !mounted) continue;
      final ref = await _lc.addFile(name, bytes);
      _images.remove(ref.hash)?.dispose();
      _images[ref.hash] = img;
      final maxW = math.min(720.0, _size.width * .6 / _zoom), maxH = _size.height * .6 / _zoom;
      final k = math.min(1.0, math.min(maxW / img.width, maxH / img.height));
      final w = img.width * k, h = img.height * k;
      added.add(CvEl(id: lcNewId(), kind: CvKind.image, x: o.dx - w / 2, y: o.dy - h / 2, w: w, h: h, file: ref));
      o += const Offset(32, 32);
    }
    if (!mounted) return;
    if (added.isEmpty) {
      _say(t('That is not a picture LearnCraft can show.'), hold: const Duration(seconds: 3));
      return;
    }
    _change([..._els, ...added]);
    setState(() {
      _sel = added.map((e) => e.id).toSet();
      _tool = CvTool.select;
    });
    _say(added.length == 1 ? t('Image added') : t('{n} images added', {'n': added.length}), done: true, hold: const Duration(milliseconds: 1400));
  }

  /// The decoded picture of [f], read from the vault the first time.
  ui.Image? _imageOf(LcFileRef f) {
    final img = _images[f.hash];
    if (img != null || _loading.contains(f.hash) || _lc.local == null) return img;
    _loading.add(f.hash);
    unawaited(() async {
      final bytes = await _lc.local!.readFile(f);
      final img = bytes == null ? null : await _decode(bytes);
      if (!mounted) {
        img?.dispose();
        return;
      }
      if (img != null) setState(() => _images[f.hash] = img);
    }());
    return null;
  }

  // ----- build ---------------------------------------------------------------------

  String _preview(String id) {
    final cached = _previews[id];
    if (cached != null) return cached;
    _previews[id] = '';
    unawaited(
      _lc.doc(id).then((d) {
        if (!mounted) return;
        final text = cvPreview(d);
        setState(() => _previews[id] = text);
      }),
    );
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final page = w.lcPage(widget.pageId);
    if (_doc == null) return const Center(child: CircularProgressIndicator());
    final edit = _edit;
    final byId = _byId;
    final pages = <String, LcPage>{};
    for (final e in _els) {
      final x = e.page == null ? null : w.lcPage(e.page);
      if (x != null) pages[x.id] = x;
    }

    final board = LayoutBuilder(
      builder: (context, box) {
        _size = box.biggest;
        _placeView();
        return DragTarget<LcPage>(
          onWillAcceptWithDetails: (d) => edit && d.data.id != widget.pageId,
          onAcceptWithDetails: (d) {
            final rb = context.findRenderObject() as RenderBox?;
            if (rb == null) return;
            _placePage(d.data, _toWorld(rb.globalToLocal(d.offset) + const Offset(60, 16)));
          },
          builder: (context, hovering, _) => Focus(
            focusNode: _focus,
            autofocus: true,
            onKeyEvent: _key,
            child: MouseRegion(
              cursor: _cursor,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _down,
                onPointerMove: _move,
                onPointerUp: _up,
                onPointerCancel: _up,
                onPointerHover: _hover,
                onPointerSignal: _signal,
                onPointerPanZoomStart: (_) => _panZoomStart = _zoom,
                onPointerPanZoomUpdate: _panZoomUpdate,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _Painter(
                          els: _els,
                          byId: byId,
                          draft: _draft,
                          sel: _sel,
                          erasing: _erasing,
                          marquee: _marquee,
                          hoverLink: _hoverLink,
                          handles: _mode == _Mode.none || _mode == _Mode.resize || _mode == _Mode.endpoint ? _handles() : const [],
                          pan: _pan,
                          zoom: _zoom,
                          palette: p,
                          style: _style,
                          pages: pages,
                          preview: _preview,
                          editing: _editing,
                          image: _imageOf,
                          dropping: hovering.isNotEmpty || _fileOver,
                          missing: t('Page not found'),
                        ),
                      ),
                    ),
                    if (_editing != null) ?_editor(p),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    final selected = _els.where((e) => _sel.contains(e.id)).toList();
    final drawing = {CvTool.pen, CvTool.rect, CvTool.ellipse, CvTool.diamond, CvTool.arrow, CvTool.line, CvTool.text, CvTool.note}.contains(_tool);
    final showStyle = edit && (drawing || selected.any((e) => e.kind != CvKind.page));

    return ClipRRect(
      borderRadius: BorderRadius.circular(K.rTile),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.bg,
          border: Border.all(color: p.line),
          borderRadius: BorderRadius.circular(K.rTile),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: !edit || !lcDesktop
                  ? board
                  // Picture files dropped from the file manager.
                  : DropTarget(
                      onDragEntered: (_) => setState(() => _fileOver = true),
                      onDragExited: (_) => setState(() => _fileOver = false),
                      onDragDone: (d) {
                        setState(() => _fileOver = false);
                        final pics = [
                          for (final f in d.files)
                            if (_isImageName(f.name)) f,
                        ];
                        if (pics.isEmpty) {
                          _say(t('Only pictures can go on a canvas (PNG, JPG, GIF, WebP, BMP).'), hold: const Duration(seconds: 3));
                          return;
                        }
                        unawaited(_addImages([for (final f in pics) (f.name, f.readAsBytes)], _toWorld(d.localPosition)));
                      },
                      child: board,
                    ),
            ),
            PositionedDirectional(
              top: K.s12,
              start: K.s12,
              child: _Title(page: page, edit: edit),
            ),
            Positioned(
              top: K.s12,
              left: 0,
              right: 0,
              child: Center(
                child: _Toolbar(tool: _tool, edit: edit, onTool: _setTool, onPage: () => unawaited(_addPage())),
              ),
            ),
            if (showStyle)
              PositionedDirectional(
                top: 64,
                start: K.s12,
                child: _StylePanel(
                  color: selected.length == 1 ? selected.first.color : _color,
                  fill: selected.length == 1 ? selected.first.fill : _fill,
                  stroke: selected.length == 1 ? selected.first.stroke : _stroke,
                  size: selected.length == 1 && selected.first.kind == CvKind.text ? selected.first.size : _textSize,
                  showFill:
                      _tool == CvTool.rect ||
                      _tool == CvTool.ellipse ||
                      _tool == CvTool.diamond ||
                      _tool == CvTool.note ||
                      selected.any((e) => e.kind == CvKind.rect || e.kind == CvKind.ellipse || e.kind == CvKind.diamond || e.kind == CvKind.note),
                  showStroke:
                      _tool == CvTool.pen ||
                      _tool == CvTool.rect ||
                      _tool == CvTool.ellipse ||
                      _tool == CvTool.diamond ||
                      _tool == CvTool.arrow ||
                      _tool == CvTool.line ||
                      selected.any((e) => !e.boxed || e.kind == CvKind.rect || e.kind == CvKind.ellipse || e.kind == CvKind.diamond),
                  showSize: _tool == CvTool.text || selected.any((e) => e.kind == CvKind.text),
                  onColor: (c) => _restyle(color: c),
                  onFill: (c) => _restyle(fill: c),
                  onStroke: (s) => _restyle(stroke: s),
                  onSize: (s) => _restyle(size: s),
                  onDelete: selected.isEmpty ? null : _delete,
                  onDuplicate: selected.isEmpty ? null : _duplicate,
                ),
              ),
            PositionedDirectional(
              bottom: K.s12,
              start: K.s12,
              child: _ZoomBar(
                zoom: _zoom,
                onOut: () => _zoomAt(_size.center(Offset.zero), 1 / 1.2),
                onIn: () => _zoomAt(_size.center(Offset.zero), 1.2),
                onReset: () => _zoomAt(_size.center(Offset.zero), 1 / _zoom),
                onFit: _fit,
                onUndo: edit && _undo.isNotEmpty ? () => _undoRedo(true) : null,
                onRedo: edit && _redo.isNotEmpty ? () => _undoRedo(false) : null,
              ),
            ),
            if (_notice != null)
              Positioned(
                bottom: K.s12 + 52,
                left: 0,
                right: 0,
                child: Center(
                  child: _Notice(text: _notice!, busy: _noticeBusy, done: _noticeDone),
                ),
              ),
            if (_els.isEmpty && _draft == null)
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: Text(
                      edit ? t('Draw, write, or drag pages here from the sidebar.\nDouble-click to write · G adds a page card · scroll or two fingers to move') : t('This canvas is empty.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.mute, fontSize: 14, height: 1.6),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget? _editor(Palette p) {
    final e = _byId[_editing];
    if (e == null) return null;
    final r = Rect.fromPoints(_toScreen(e.rect.topLeft), _toScreen(e.rect.bottomRight));
    final rtl = _rtl(e.text);
    final TextStyle style;
    final Rect at;
    var align = rtl ? TextAlign.right : TextAlign.left;
    switch (e.kind) {
      case CvKind.text:
        style = _style(e.size * _zoom, cvColor(e.color, p));
        at = Rect.fromLTWH(r.left, r.top, math.max(r.width, 60 * _zoom) + 40, r.height);
      case CvKind.note:
        style = _style(16 * _zoom, p.ink);
        at = r.deflate(14 * _zoom);
      default:
        style = _style(16 * _zoom, cvColor(e.color, p), weight: FontWeight.w500);
        align = TextAlign.center;
        final m = _measure(e.text, 16);
        at = Rect.fromCenter(center: r.center, width: math.max(r.width - 16 * _zoom, 40), height: m.height * _zoom + 4);
    }
    return Positioned(
      left: at.left,
      top: at.top,
      width: at.width,
      // Escape (or a click outside) finishes; Enter is a new line.
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => _textFocus.unfocus()},
        child: TextField(
          key: const ValueKey('canvas-text'),
          controller: _text,
          focusNode: _textFocus,
          onChanged: _typed,
          maxLines: null,
          style: style,
          textAlign: align,
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          cursorColor: p.gradients[1][1],
          decoration: const InputDecoration.collapsed(hintText: ''),
          onTapOutside: (_) => _textFocus.unfocus(),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Painting
// ---------------------------------------------------------------------------

class _Painter extends CustomPainter {
  _Painter({
    required this.els,
    required this.byId,
    required this.draft,
    required this.sel,
    required this.erasing,
    required this.marquee,
    required this.hoverLink,
    required this.handles,
    required this.pan,
    required this.zoom,
    required this.palette,
    required this.style,
    required this.pages,
    required this.preview,
    required this.editing,
    required this.image,
    required this.dropping,
    required this.missing,
  });
  final List<CvEl> els;
  final Map<String, CvEl> byId;
  final CvEl? draft;
  final Set<String> sel, erasing;
  final Rect? marquee;
  final String? hoverLink, editing;
  final List<Offset> handles;
  final Offset pan;
  final double zoom;
  final Palette palette;
  final TextStyle Function(double size, Color color, {FontWeight weight}) style;
  final Map<String, LcPage> pages;
  final String Function(String id) preview;
  final ui.Image? Function(LcFileRef file) image;
  final bool dropping;
  final String missing;

  Color get accent => palette.gradients[1][1];

  @override
  void paint(Canvas canvas, Size size) {
    _grid(canvas, size);
    canvas
      ..save()
      ..translate(pan.dx, pan.dy)
      ..scale(zoom);
    final view = Rect.fromLTWH(-pan.dx / zoom, -pan.dy / zoom, size.width / zoom, size.height / zoom).inflate(40);
    for (final e in els) {
      if (!view.overlaps(_roughBounds(e))) continue;
      _element(canvas, e, faded: erasing.contains(e.id));
    }
    if (draft != null) _element(canvas, draft!);
    _selection(canvas);
    if (marquee != null) {
      final m = marquee!;
      canvas
        ..drawRect(m, Paint()..color = accent.withAlpha(24))
        ..drawRect(
          m,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1 / zoom,
        );
    }
    canvas.restore();
    if (dropping) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  Rect _roughBounds(CvEl e) {
    if (e.boxed) return e.rect;
    if (e.linkable) {
      final (a, b) = cvEnds(e, byId);
      return Rect.fromPoints(a, b).inflate(20);
    }
    var r = Rect.fromPoints(e.pts.first, e.pts.first);
    for (final p in e.pts) {
      r = r.expandToInclude(Rect.fromPoints(p, p));
    }
    return r.inflate(e.stroke);
  }

  void _grid(Canvas canvas, Size size) {
    var step = 24.0 * zoom;
    while (step < 14) {
      step *= 2;
    }
    final paint = Paint()
      ..color = palette.line.withAlpha(palette.isDark ? 150 : 200)
      ..strokeWidth = math.max(1.4, math.min(2.2, zoom * 1.6))
      ..strokeCap = StrokeCap.round;
    final ox = pan.dx % step, oy = pan.dy % step;
    final pts = <Offset>[];
    for (var x = ox; x < size.width; x += step) {
      for (var y = oy; y < size.height; y += step) {
        pts.add(Offset(x, y));
      }
    }
    canvas.drawPoints(PointMode.points, pts, paint);
  }

  Paint _stroke(CvEl e, Color c) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = e.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void _element(Canvas canvas, CvEl e, {bool faded = false}) {
    if (faded) canvas.saveLayer(null, Paint()..color = const Color(0x40000000));
    final p = palette;
    final color = cvColor(e.color, p);
    switch (e.kind) {
      case CvKind.pen:
        canvas.drawPath(_smooth(e.pts), _stroke(e, color));
      case CvKind.line || CvKind.arrow:
        final (a, b) = cvEnds(e, byId);
        canvas.drawLine(a, b, _stroke(e, color));
        if (e.kind == CvKind.arrow && (b - a).distance > 1) {
          final dir = (b - a) / (b - a).distance;
          final len = math.max(12.0, e.stroke * 4.5);
          final n = Offset(-dir.dy, dir.dx);
          final base = b - dir * len;
          final head = Path()
            ..moveTo(b.dx, b.dy)
            ..lineTo(base.dx + n.dx * len * .5, base.dy + n.dy * len * .5)
            ..lineTo(base.dx - n.dx * len * .5, base.dy - n.dy * len * .5)
            ..close();
          canvas.drawPath(head, Paint()..color = color);
        }
      case CvKind.rect || CvKind.ellipse || CvKind.diamond:
        final r = e.rect;
        final path = switch (e.kind) {
          CvKind.ellipse => Path()..addOval(r),
          CvKind.diamond =>
            Path()
              ..moveTo(r.center.dx, r.top)
              ..lineTo(r.right, r.center.dy)
              ..lineTo(r.center.dx, r.bottom)
              ..lineTo(r.left, r.center.dy)
              ..close(),
          _ => Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(math.min(10, math.min(r.width, r.height) / 4)))),
        };
        if (e.fill.isNotEmpty) canvas.drawPath(path, Paint()..color = cvFill(e.fill, p));
        canvas.drawPath(path, _stroke(e, color));
        if (e.text.isNotEmpty && e.id != editing) {
          _text(canvas, e.text, style(16, color, weight: FontWeight.w500), r.deflate(8), center: true);
        }
      case CvKind.text:
        if (e.id != editing) _text(canvas, e.text, style(e.size, color), e.rect.inflate(2), maxWidth: double.infinity);
      case CvKind.note:
        final rr = RRect.fromRectAndRadius(e.rect, const Radius.circular(6));
        canvas
          ..drawRRect(rr.shift(const Offset(0, 2)), Paint()..color = Colors.black.withAlpha(p.isDark ? 70 : 22))
          ..drawRRect(rr, Paint()..color = cvFill(e.fill.isEmpty ? 'yellow' : e.fill, p, strong: true));
        if (e.id != editing) _text(canvas, e.text, style(16, p.ink), e.rect.deflate(14));
      case CvKind.page:
        _card(canvas, e);
      case CvKind.image:
        final r = e.rect;
        final rr = RRect.fromRectAndRadius(r, const Radius.circular(6));
        final img = e.file == null ? null : image(e.file!);
        if (img == null) {
          canvas.drawRRect(rr, Paint()..color = p.field);
          final icon = LcIcons.image;
          final ip = TextPainter(
            text: TextSpan(
              text: String.fromCharCode(icon.codePoint),
              style: TextStyle(fontFamily: icon.fontFamily, fontSize: math.min(40, math.min(r.width, r.height) / 3), color: p.mute),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          ip.paint(canvas, r.center - Offset(ip.width / 2, ip.height / 2));
        } else {
          canvas
            ..save()
            ..clipRRect(rr)
            ..drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), r, Paint()..filterQuality = FilterQuality.medium)
            ..restore();
        }
    }
    if (faded) canvas.restore();
  }

  void _card(Canvas canvas, CvEl e) {
    final p = palette;
    final page = pages[e.page];
    final r = e.rect;
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(12));
    canvas
      ..drawRRect(rr.shift(const Offset(0, 3)), Paint()..color = Colors.black.withAlpha(p.isDark ? 80 : 16))
      ..drawRRect(rr, Paint()..color = p.surface)
      ..drawRRect(
        rr,
        Paint()
          ..color = hoverLink == e.id ? accent : p.line
          ..style = PaintingStyle.stroke
          ..strokeWidth = hoverLink == e.id ? 2 : 1,
      );
    // Accent strip on the leading edge.
    canvas.drawRRect(
      RRect.fromRectAndCorners(Rect.fromLTWH(r.left, r.top, 4, r.height), topLeft: const Radius.circular(12), bottomLeft: const Radius.circular(12)),
      Paint()..color = page == null ? p.mute : accent,
    );
    final icon = page?.isCanvas == true ? Icons.gesture_rounded : LcIcons.notes;
    final ip = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: 16, color: p.mute),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    ip.paint(canvas, Offset(r.left + 16, r.top + 15));
    final title = page?.title ?? (e.text.isEmpty ? missing : e.text);
    final rtlTitle = _rtl(title);
    final tp = TextPainter(
      text: TextSpan(
        text: title,
        style: style(15, page == null ? p.mute : p.ink, weight: FontWeight.w700),
      ),
      textDirection: _rtl(title) ? TextDirection.rtl : TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.max(r.width - 62, 10));
    tp.paint(canvas, Offset(rtlTitle ? r.right - 26 - tp.width : r.left + 40, r.top + 12));
    if (page != null && page.confidence > 0) {
      canvas.drawCircle(Offset(r.right - 16, r.top + 22), 4.5, Paint()..color = lcConfidenceColor(p, page.confidence));
    }
    var y = r.top + 12 + tp.height + 6;
    if (page == null) {
      if (e.text.isNotEmpty) _text(canvas, missing, style(12, p.mute), Rect.fromLTRB(r.left + 16, y, r.right - 14, r.bottom - 8));
      return;
    }
    final body = page.isCanvas ? '' : preview(page.id);
    if (body.isNotEmpty && r.bottom - y > 20) {
      final bp = TextPainter(
        text: TextSpan(text: body, style: style(12.5, p.mute)),
        textDirection: _rtl(body) ? TextDirection.rtl : TextDirection.ltr,
        maxLines: math.max(1, ((r.bottom - y - 10) / 16.5).floor()),
        ellipsis: '…',
      )..layout(maxWidth: math.max(r.width - 32, 10));
      bp.paint(canvas, Offset(r.left + 16, y));
    }
  }

  void _text(Canvas canvas, String text, TextStyle s, Rect r, {bool center = false, double? maxWidth}) {
    if (text.isEmpty) return;
    final rtl = _rtl(text);
    final tp = TextPainter(
      text: TextSpan(text: text, style: s),
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      textAlign: center ? TextAlign.center : (rtl ? TextAlign.right : TextAlign.left),
    )..layout(maxWidth: maxWidth ?? math.max(r.width, 10));
    final dx = center ? r.left + (r.width - tp.width) / 2 : (rtl && maxWidth == null ? r.right - tp.width : r.left);
    final dy = center ? r.top + (r.height - tp.height) / 2 : r.top;
    canvas
      ..save()
      ..clipRect(center ? r.inflate(4) : Rect.fromLTRB(r.left - 4, r.top - 4, r.left + math.max(r.width, tp.width) + 4, r.top + math.max(r.height, tp.height) + 4));
    tp.paint(canvas, Offset(dx, dy));
    canvas.restore();
  }

  Path _smooth(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    if (pts.length < 3) {
      for (final p in pts.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      return path;
    }
    for (var i = 1; i < pts.length - 1; i++) {
      final mid = (pts[i] + pts[i + 1]) / 2;
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    return path;
  }

  void _selection(Canvas canvas) {
    if (sel.isEmpty) return;
    final line = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / zoom;
    for (final id in sel) {
      final e = byId[id];
      if (e == null) continue;
      if (e.linkable) {
        final (a, b) = cvEnds(e, byId);
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = accent.withAlpha(70)
            ..strokeWidth = e.stroke + 8 / zoom
            ..strokeCap = StrokeCap.round,
        );
        continue;
      }
      final r = (e.boxed ? e.rect : _roughBounds(e).deflate(e.stroke / 2)).inflate(5 / zoom);
      canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(4 / zoom)), line);
    }
    // Linked elements light up while a line is being tied.
    if (byId[hoverLink] case final h?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(h.rect.inflate(6 / zoom), Radius.circular(8 / zoom)),
        Paint()
          ..color = accent.withAlpha(150)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 / zoom,
      );
    }
    for (final h in handles) {
      final r = Rect.fromCenter(center: h, width: 9 / zoom, height: 9 / zoom);
      canvas
        ..drawRRect(RRect.fromRectAndRadius(r, Radius.circular(2 / zoom)), Paint()..color = palette.surface)
        ..drawRRect(RRect.fromRectAndRadius(r, Radius.circular(2 / zoom)), line);
    }
  }

  @override
  bool shouldRepaint(_Painter old) => true;
}

// ---------------------------------------------------------------------------
// Controls
// ---------------------------------------------------------------------------

BoxDecoration _float(Palette p) => BoxDecoration(
  color: p.surface,
  borderRadius: BorderRadius.circular(12),
  border: Border.all(color: p.line),
  boxShadow: [BoxShadow(color: Colors.black.withAlpha(p.isDark ? 70 : 18), blurRadius: 14, offset: const Offset(0, 4))],
);

/// A small message over the canvas: a spinner while working, a tick when done.
class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.busy, required this.done});
  final String text;
  final bool busy, done;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final accent = p.gradients[1][1];
    return Container(
      key: const ValueKey('canvas-notice'),
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: _float(p),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: accent))
          else
            Icon(done ? Icons.check_circle_rounded : Icons.info_outline_rounded, size: 18, color: done ? accent : p.mute),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              text,
              style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title({required this.page, required this.edit});
  final LcPage? page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final page = this.page;
    if (page == null) return const SizedBox.shrink();
    final w = context.read<WorkspaceController>();
    final space = w.lcTrack(page.track)?.name;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Tooltip(
        message: edit ? t('Rename') : page.title,
        child: InkWell(
          key: const ValueKey('canvas-title'),
          borderRadius: BorderRadius.circular(10),
          onTap: !edit
              ? null
              : () async {
                  final lc = context.read<LcController>();
                  final name = await lcPrompt(context, title: t('Rename canvas'), label: t('Title'), initial: page.title, icon: Icons.gesture_rounded);
                  if (name != null && context.mounted) await lcRun(context, () => lc.renamePage(page, name));
                },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: _float(p),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.gesture_rounded, size: 16, color: p.gradients[1][1]),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        page.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.ink, fontWeight: FontWeight.w700, fontSize: 14),
                      ),
                      if (space != null)
                        Text(
                          space,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.mute, fontSize: 11.5),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.tool, required this.edit, required this.onTool, required this.onPage});
  final CvTool tool;
  final bool edit;
  final ValueChanged<CvTool> onTool;
  final VoidCallback onPage;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    Widget b(CvTool x, IconData icon, String label, String key) => _ToolButton(key: ValueKey('tool-${x.name}'), icon: icon, tip: '$label · $key', on: tool == x, onTap: () => onTool(x));
    Widget gap() => Container(width: 1, height: 22, margin: const EdgeInsets.symmetric(horizontal: 4), color: p.line);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: _float(p),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            b(CvTool.select, Icons.near_me_outlined, t('Select'), 'V'),
            b(CvTool.hand, Icons.pan_tool_outlined, t('Move the view'), 'H'),
            if (edit) ...[
              gap(),
              b(CvTool.pen, Icons.draw_outlined, t('Draw'), 'P'),
              b(CvTool.rect, Icons.crop_square_rounded, t('Rectangle'), 'R'),
              b(CvTool.ellipse, Icons.circle_outlined, t('Ellipse'), 'O'),
              b(CvTool.diamond, Icons.diamond_outlined, t('Diamond'), 'D'),
              b(CvTool.arrow, Icons.north_east_rounded, t('Arrow (drag from one thing to another to link them)'), 'A'),
              b(CvTool.line, Icons.horizontal_rule_rounded, t('Line'), 'L'),
              b(CvTool.text, Icons.title_rounded, t('Text'), 'T'),
              b(CvTool.note, Icons.sticky_note_2_outlined, t('Note'), 'N'),
              b(CvTool.eraser, Icons.cleaning_services_outlined, t('Eraser'), 'E'),
              gap(),
              _ToolButton(key: const ValueKey('tool-page'), icon: LcIcons.notes, tip: '${t('Add a page card')} · G', on: false, onTap: onPage),
            ],
          ],
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({super.key, required this.icon, required this.tip, required this.on, required this.onTap});
  final IconData icon;
  final String tip;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final accent = p.gradients[1][1];
    return Tooltip(
      message: tip,
      waitDuration: const Duration(milliseconds: 400),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: on ? accent.withAlpha(p.isDark ? 60 : 36) : null, borderRadius: BorderRadius.circular(8)),
          child: Icon(icon, size: 18, color: on ? (p.isDark ? p.ink : accent) : p.ink),
        ),
      ),
    );
  }
}

class _StylePanel extends StatelessWidget {
  const _StylePanel({
    required this.color,
    required this.fill,
    required this.stroke,
    required this.size,
    required this.showFill,
    required this.showStroke,
    required this.showSize,
    required this.onColor,
    required this.onFill,
    required this.onStroke,
    required this.onSize,
    required this.onDelete,
    required this.onDuplicate,
  });
  final String color, fill;
  final double stroke, size;
  final bool showFill, showStroke, showSize;
  final ValueChanged<String> onColor, onFill;
  final ValueChanged<double> onStroke, onSize;
  final VoidCallback? onDelete, onDuplicate;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final accent = p.gradients[1][1];
    Widget label(String s) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Text(
        s,
        style: TextStyle(color: p.mute, fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
    );
    Widget swatch(String c, bool on, ValueChanged<String> pick, {bool asFill = false}) => Tooltip(
      message: c.isEmpty ? t('None') : c,
      waitDuration: const Duration(milliseconds: 500),
      child: InkWell(
        key: ValueKey('${asFill ? 'fill' : 'color'}-${c.isEmpty ? 'none' : c}'),
        customBorder: const CircleBorder(),
        onTap: () => pick(c),
        child: Container(
          width: 24,
          height: 24,
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: c.isEmpty ? null : (asFill ? cvFill(c, p, strong: true) : cvColor(c, p)),
            border: Border.all(color: on ? accent : p.line, width: on ? 2.5 : 1),
          ),
          child: c.isEmpty ? Icon(Icons.block_rounded, size: 14, color: p.mute) : null,
        ),
      ),
    );
    Widget choice(String text, bool on, VoidCallback tap, {Widget? child}) => InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: tap,
      child: Container(
        width: 40,
        height: 30,
        margin: const EdgeInsets.only(right: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: on ? accent.withAlpha(p.isDark ? 60 : 36) : p.field, borderRadius: BorderRadius.circular(8)),
        child:
            child ??
            Text(
              text,
              style: TextStyle(color: p.ink, fontWeight: FontWeight.w600, fontSize: 12),
            ),
      ),
    );
    return Container(
      width: 172,
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
      decoration: _float(p),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          label(t('Colour')),
          Wrap(children: [for (final c in cvColors) swatch(c, c == color, onColor)]),
          if (showFill) ...[
            label(t('Fill')),
            Wrap(children: [swatch('', fill.isEmpty, onFill, asFill: true), for (final c in cvColors.where((c) => c != 'mute')) swatch(c, c == fill, onFill, asFill: true)]),
          ],
          if (showStroke) ...[
            label(t('Line')),
            Row(
              children: [
                for (final s in const [1.0, 2.0, 4.0])
                  choice(
                    '',
                    stroke == s,
                    () => onStroke(s),
                    child: Container(
                      width: 20,
                      height: s + .5,
                      decoration: BoxDecoration(color: p.ink, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
              ],
            ),
          ],
          if (showSize) ...[
            label(t('Text size')),
            Row(
              children: [
                for (final (n, s) in const [('S', 16.0), ('M', 20.0), ('L', 32.0)]) choice(n, (size - s).abs() < .5, () => onSize(s)),
              ],
            ),
          ],
          if (onDelete != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                IconButton(
                  tooltip: t('Duplicate'),
                  onPressed: onDuplicate,
                  icon: Icon(LcIcons.duplicate, size: 18, color: p.ink),
                ),
                IconButton(
                  tooltip: t('Delete'),
                  onPressed: onDelete,
                  icon: Icon(LcIcons.delete, size: 18, color: p.error[1]),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ZoomBar extends StatelessWidget {
  const _ZoomBar({required this.zoom, required this.onOut, required this.onIn, required this.onReset, required this.onFit, required this.onUndo, required this.onRedo});
  final double zoom;
  final VoidCallback onOut, onIn, onReset, onFit;
  final VoidCallback? onUndo, onRedo;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    Widget btn(IconData i, String tip, VoidCallback? f, String key) => IconButton(
      key: ValueKey(key),
      tooltip: tip,
      visualDensity: VisualDensity.compact,
      onPressed: f,
      icon: Icon(i, size: 18, color: f == null ? p.mute.withAlpha(110) : p.ink),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: _float(p),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(LcIcons.remove, t('Zoom out'), onOut, 'zoom-out'),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onReset,
            child: Tooltip(
              message: t('Back to 100%'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Text(
                  '${(zoom * 100).round()}%',
                  style: TextStyle(color: p.ink, fontSize: 12.5, fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
            ),
          ),
          btn(LcIcons.add, t('Zoom in'), onIn, 'zoom-in'),
          btn(Icons.fit_screen_rounded, '${t('Show everything')} · Shift+1', onFit, 'zoom-fit'),
          Container(width: 1, height: 20, margin: const EdgeInsets.symmetric(horizontal: 2), color: p.line),
          btn(LcIcons.undo, '${t('Undo')} · Ctrl+Z', onUndo, 'canvas-undo'),
          btn(LcIcons.redo, '${t('Redo')} · Ctrl+Y', onRedo, 'canvas-redo'),
        ],
      ),
    );
  }
}

/// Picks a page to put on the canvas: pages of this canvas's space first.
Future<LcPage?> _pickPage(BuildContext context, {required String here}) => lcSheet<LcPage>(context, (context) => _PagePicker(here: here));

class _PagePicker extends StatefulWidget {
  const _PagePicker({required this.here});
  final String here;

  @override
  State<_PagePicker> createState() => _PagePickerState();
}

class _PagePickerState extends State<_PagePicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final w = context.watch<WorkspaceController>();
    final lc = context.read<LcController>();
    final track = w.lcPage(widget.here)?.track;
    final q = _q.trim().toLowerCase();
    final all = w.lcPages.where((x) => x.id != widget.here && x.daily == null && (q.isEmpty || x.title.toLowerCase().contains(q))).toList()
      ..sort((a, b) {
        final s = (a.track == track ? 0 : 1).compareTo(b.track == track ? 0 : 1);
        return s != 0 ? s : (b.updated ?? DateTime(0)).compareTo(a.updated ?? DateTime(0));
      });
    final shown = all.take(60).toList();
    return LcSheetFrame(
      title: t('Add a page card'),
      icon: LcIcons.notes,
      enterSaves: false,
      children: [
        TextField(
          key: const ValueKey('canvas-page-search'),
          autofocus: true,
          decoration: InputDecoration(hintText: t('Find a page, or type a new title'), prefixIcon: const Icon(LcIcons.search, size: 18)),
          onChanged: (v) => setState(() => _q = v),
          onSubmitted: (_) {
            if (shown.isNotEmpty) Navigator.pop(context, shown.first);
          },
        ),
        const SizedBox(height: K.s12),
        if (_q.trim().isNotEmpty && w.lcPageByTitle(_q.trim()) == null && lc.authoring)
          ListTile(
            key: const ValueKey('canvas-new-page'),
            dense: true,
            leading: Icon(LcIcons.add, size: 18, color: p.gradients[1][1]),
            title: Text(
              t('New page “{n}”', {'n': _q.trim()}),
              style: TextStyle(color: p.ink, fontWeight: FontWeight.w600),
            ),
            onTap: () async {
              LcPage? made;
              final ok = await lcRun(context, () async => made = await lc.createPage(title: _q.trim(), track: track));
              if (ok && made != null && context.mounted) Navigator.pop(context, made);
            },
          ),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.all(K.s12),
            child: Text(t('No pages found.'), style: TextStyle(color: p.mute)),
          ),
        for (final x in shown)
          ListTile(
            key: ValueKey('canvas-pick-${x.id}'),
            dense: true,
            leading: Icon(x.isCanvas ? Icons.gesture_rounded : LcIcons.notes, size: 18, color: p.mute),
            title: Text(
              x.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.ink),
            ),
            subtitle: Text(
              [w.lcTrack(x.track)?.name ?? t('No space'), if (w.lcModule(x.module) case final m?) m.name].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.mute, fontSize: 12),
            ),
            onTap: () => Navigator.pop(context, x),
          ),
      ],
    );
  }
}
