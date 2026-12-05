import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../ui/design/design.dart';
import '../lc_models.dart';
import '../lc_plugin.dart';
import '../lc_text.dart';

/// Graph plotter: functions of x (`y = sin(x)`, `x^2 - 3`) and data points
/// (`(1, 2)`), one per line, drawn natively.
class LcPlotPlugin extends LcPlugin {
  const LcPlotPlugin();
  @override
  String get id => 'plot';
  @override
  String get name => 'Graph plotter';
  @override
  String get category => 'math';
  @override
  String get blurb => 'Plot functions and data points: see how a formula behaves.';
  @override
  IconData get icon => LcIcons.progress;
  @override
  int get tone => 3;

  @override
  List<LcPluginCommand> commands(LcText t) => [
    LcPluginCommand(
      icon: icon,
      label: t('Graph'),
      keywords: 'graph plot function chart curve',
      create: () => LcBlock.create(type: LcBlockType.plugin, style: id, text: 'y = sin(x)\ny = x^2 / 10'),
    ),
  ];

  @override
  Widget block(BuildContext context, LcPluginBlockContext ctx) => _PlotBlock(key: ValueKey(ctx.block.id), ctx: ctx);

  @override
  String plain(LcBlock b) => b.text;
}

// ---------------------------------------------------------------------------
// Expression parser (no eval): numbers, x, + - * / ^, unary minus,
// parentheses, implicit multiplication (2x, 2(x+1), x sin(x)), functions
// and the constants pi and e.
// ---------------------------------------------------------------------------

typedef _Fn = double Function(double x);

/// Parses an expression of x. `y =` / `f(x) =` prefixes are allowed.
/// Returns null when it doesn't parse.
double Function(double x)? lcParseExpression(String src) {
  var s = src.trim();
  final eq = RegExp(r'^(?:y|f\s*\(\s*x\s*\))\s*=\s*', caseSensitive: false).firstMatch(s);
  if (eq != null) s = s.substring(eq.end);
  if (s.isEmpty) return null;
  try {
    final p = _Parser(_lex(s));
    final f = p.expr();
    if (!p.done) return null;
    return f;
  } on FormatException {
    return null;
  }
}

enum _K { num, id, op, lp, rp }

class _Tok {
  const _Tok(this.k, this.s, [this.v = 0]);
  final _K k;
  final String s;
  final double v;
}

List<_Tok> _lex(String s) {
  final out = <_Tok>[];
  var i = 0;
  while (i < s.length) {
    final c = s[i];
    if (c.trim().isEmpty) {
      i++;
    } else if (RegExp(r'[0-9.]').hasMatch(c)) {
      final m = RegExp(r'\d*\.?\d+(?:[eE][+-]?\d+)?|\d+\.').matchAsPrefix(s, i);
      if (m == null) throw const FormatException('number');
      out.add(_Tok(_K.num, m[0]!, double.parse(m[0]!)));
      i = m.end;
    } else if (RegExp(r'[a-zA-Zπ]').hasMatch(c)) {
      final m = RegExp(r'[a-zA-Zπ][a-zA-Z0-9]*').matchAsPrefix(s, i)!;
      out.addAll(_splitIdent(m[0]!.toLowerCase()));
      i = m.end;
    } else if ('+-*/^×÷·'.contains(c)) {
      out.add(
        _Tok(_K.op, switch (c) {
          '×' || '·' => '*',
          '÷' => '/',
          _ => c,
        }),
      );
      i++;
    } else if (c == '(') {
      out.add(const _Tok(_K.lp, '('));
      i++;
    } else if (c == ')') {
      out.add(const _Tok(_K.rp, ')'));
      i++;
    } else {
      throw FormatException('unexpected $c');
    }
  }
  return out;
}

const _functions = <String, double Function(double)>{
  'sin': math.sin,
  'cos': math.cos,
  'tan': math.tan,
  'asin': math.asin,
  'acos': math.acos,
  'atan': math.atan,
  'sqrt': math.sqrt,
  'abs': _abs,
  'exp': math.exp,
  'ln': math.log,
  'log': _log10,
  'floor': _floor,
  'ceil': _ceil,
};
double _abs(double v) => v.abs();
double _log10(double v) => math.log(v) / math.ln10;
double _floor(double v) => v.floorToDouble();
double _ceil(double v) => v.ceilToDouble();

/// `xsin` → x, sin; `pix` → pi, x; `2x` is handled by the parser.
List<_Tok> _splitIdent(String id) {
  final out = <_Tok>[];
  var rest = id;
  while (rest.isNotEmpty) {
    String? hit;
    for (final name in [..._functions.keys.toList()..sort((a, b) => b.length - a.length), 'pi', 'π', 'x', 'e']) {
      if (rest.startsWith(name)) {
        hit = name;
        break;
      }
    }
    if (hit == null) throw FormatException('unknown $rest');
    out.add(_Tok(_K.id, hit));
    rest = rest.substring(hit.length);
  }
  return out;
}

class _Parser {
  _Parser(this.t);
  final List<_Tok> t;
  int i = 0;
  bool get done => i >= t.length;
  _Tok? get peek => done ? null : t[i];

  bool _op(String s) {
    final p = peek;
    if (p != null && p.k == _K.op && p.s == s) {
      i++;
      return true;
    }
    return false;
  }

  // expr := term (('+'|'-') term)*
  _Fn expr() {
    var left = term();
    while (true) {
      if (_op('+')) {
        final a = left, b = term();
        left = (x) => a(x) + b(x);
      } else if (_op('-')) {
        final a = left, b = term();
        left = (x) => a(x) - b(x);
      } else {
        return left;
      }
    }
  }

  // term := unary (('*'|'/'|implicit) unary)*
  _Fn term() {
    var left = unary();
    while (true) {
      if (_op('*')) {
        final a = left, b = unary();
        left = (x) => a(x) * b(x);
      } else if (_op('/')) {
        final a = left, b = unary();
        left = (x) => a(x) / b(x);
      } else if (peek != null && (peek!.k == _K.num || peek!.k == _K.id || peek!.k == _K.lp)) {
        final a = left, b = power();
        left = (x) => a(x) * b(x);
      } else {
        return left;
      }
    }
  }

  // unary := '-' unary | '+' unary | power
  _Fn unary() {
    if (_op('-')) {
      final a = unary();
      return (x) => -a(x);
    }
    if (_op('+')) return unary();
    return power();
  }

  // power := atom ('^' unary)?   (right-associative; -x^2 = -(x^2))
  _Fn power() {
    final base = atom();
    if (_op('^')) {
      final e = unary();
      return (x) => math.pow(base(x), e(x)).toDouble();
    }
    return base;
  }

  _Fn atom() {
    final tok = peek;
    if (tok == null) throw const FormatException('end');
    i++;
    switch (tok.k) {
      case _K.num:
        final v = tok.v;
        return (_) => v;
      case _K.lp:
        final inner = expr();
        if (peek?.k != _K.rp) throw const FormatException(')');
        i++;
        return inner;
      case _K.id:
        switch (tok.s) {
          case 'x':
            return (x) => x;
          case 'pi' || 'π':
            return (_) => math.pi;
          case 'e':
            return (_) => math.e;
        }
        final f = _functions[tok.s]!;
        // sin(x) or sin x / sin 2x
        final arg = peek?.k == _K.lp ? atom() : power();
        return (x) => f(arg(x));
      case _K.op || _K.rp:
        throw FormatException('unexpected ${tok.s}');
    }
  }
}

// ---------------------------------------------------------------------------
// Series
// ---------------------------------------------------------------------------

class _Series {
  _Series.fn(this.label, this.fn) : points = const [];
  _Series.points(this.label, this.points) : fn = null;
  final String label;
  final _Fn? fn;
  final List<Offset> points;
}

class _Parsed {
  _Parsed(this.series, this.errors);
  final List<_Series> series;
  final List<String> errors;
}

_Parsed _parse(String text) {
  final series = <_Series>[];
  final errors = <String>[];
  final pts = <Offset>[];
  final point = RegExp(r'^\(?\s*(-?[\d.]+(?:e-?\d+)?)\s*[,;]\s*(-?[\d.]+(?:e-?\d+)?)\s*\)?$');
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final m = point.firstMatch(line);
    if (m != null) {
      final x = double.tryParse(m[1]!), y = double.tryParse(m[2]!);
      if (x != null && y != null) {
        pts.add(Offset(x, y));
        continue;
      }
    }
    final f = lcParseExpression(line);
    if (f == null) {
      errors.add(line);
    } else {
      series.add(_Series.fn(line, f));
    }
  }
  if (pts.isNotEmpty) series.add(_Series.points('points', pts));
  return _Parsed(series, errors);
}

// ---------------------------------------------------------------------------
// Block
// ---------------------------------------------------------------------------

class _PlotBlock extends StatefulWidget {
  const _PlotBlock({super.key, required this.ctx});
  final LcPluginBlockContext ctx;
  @override
  State<_PlotBlock> createState() => _PlotBlockState();
}

class _PlotBlockState extends State<_PlotBlock> {
  late final _expr = TextEditingController(text: widget.ctx.block.text);
  late final _min = TextEditingController(text: widget.ctx.block.fields['xmin'] ?? '-10');
  late final _max = TextEditingController(text: widget.ctx.block.fields['xmax'] ?? '10');
  final _focus = FocusNode();
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _editing = widget.ctx.autofocus && !widget.ctx.readOnly;
    if (_editing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _expr.dispose();
    _min.dispose();
    _max.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save() {
    final b = widget.ctx.block;
    widget.ctx.onChanged(b.copyWith(text: _expr.text, fields: {...b.fields, 'xmin': _min.text.trim(), 'xmax': _max.text.trim()}));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final b = widget.ctx.block;
    final text = _editing ? _expr.text : b.text;
    final parsed = _parse(text);
    double num(String? s, double d) => double.tryParse((s ?? '').trim()) ?? d;
    var x0 = num(_editing ? _min.text : b.fields['xmin'], -10);
    var x1 = num(_editing ? _max.text : b.fields['xmax'], 10);
    if (x1 <= x0) (x0, x1) = (-10, 10);
    final g = p.gradients[3 % p.gradients.length];
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: K.s6),
        padding: const EdgeInsets.all(K.s14),
        decoration: BoxDecoration(color: g[0].withAlpha(p.isDark ? 30 : 40), borderRadius: BorderRadius.circular(K.rInput)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(LcIcons.progress, size: 18, color: g[1]),
                const SizedBox(width: K.s6),
                Expanded(
                  child: Text(
                    t('Graph'),
                    style: TextStyle(fontWeight: FontWeight.w800, color: g[1], fontSize: 13),
                  ),
                ),
                if (!widget.ctx.readOnly)
                  IconButton(
                    tooltip: _editing ? t('Done') : t('Edit graph'),
                    iconSize: 18,
                    icon: Icon(_editing ? Icons.check_rounded : LcIcons.edit, color: p.mute),
                    onPressed: () => setState(() => _editing = !_editing),
                  ),
                if (!widget.ctx.readOnly)
                  IconButton(
                    tooltip: t('Remove graph'),
                    iconSize: 18,
                    icon: Icon(LcIcons.close, color: p.mute),
                    onPressed: widget.ctx.onDelete,
                  ),
              ],
            ),
            if (_editing) ...[
              TextField(
                controller: _expr,
                focusNode: _focus,
                maxLines: null,
                style: TextStyle(fontFamily: 'JetBrainsMono', fontFamilyFallback: const ['Consolas'], fontSize: 14, color: p.ink),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: p.field,
                  hintText: t('One per line: y = sin(x), x^2 - 3, (1, 2)'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(K.rInput), borderSide: BorderSide.none),
                ),
                onChanged: (_) => _save(),
              ),
              const SizedBox(height: K.s6),
              Row(
                children: [
                  Text(t('x from'), style: TextStyle(color: p.mute, fontSize: 13)),
                  const SizedBox(width: K.s6),
                  _RangeField(controller: _min, onChanged: _save),
                  const SizedBox(width: K.s6),
                  Text(t('to'), style: TextStyle(color: p.mute, fontSize: 13)),
                  const SizedBox(width: K.s6),
                  _RangeField(controller: _max, onChanged: _save, onDone: widget.ctx.onExit),
                ],
              ),
              for (final e in parsed.errors)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(t('Can\'t read: {e}', {'e': e}), style: TextStyle(color: p.error[1], fontSize: 12.5)),
                ),
              const SizedBox(height: K.s6),
            ],
            if (parsed.series.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: K.s12),
                child: Text(t('Nothing to plot yet.'), style: TextStyle(color: p.mute, fontSize: 13)),
              )
            else ...[
              AspectRatio(
                aspectRatio: 16 / 9,
                child: CustomPaint(
                  painter: _PlotPainter(series: parsed.series, x0: x0, x1: x1, yMin: double.tryParse(b.fields['ymin'] ?? ''), yMax: double.tryParse(b.fields['ymax'] ?? ''), palette: p),
                ),
              ),
              const SizedBox(height: K.s6),
              Wrap(
                spacing: K.s12,
                runSpacing: 4,
                children: [
                  for (var i = 0; i < parsed.series.length; i++)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 14, height: 3, color: _color(p, i)),
                        const SizedBox(width: 4),
                        Text(
                          parsed.series[i].label,
                          style: TextStyle(color: p.ink, fontSize: 12.5, fontFamily: 'JetBrainsMono', fontFamilyFallback: const ['Consolas']),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RangeField extends StatelessWidget {
  const _RangeField({required this.controller, required this.onChanged, this.onDone});
  final TextEditingController controller;
  final VoidCallback onChanged;
  final VoidCallback? onDone;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SizedBox(
      width: 70,
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[-0-9.]'))],
        style: TextStyle(color: p.ink, fontSize: 13),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: p.field,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
        ),
        onChanged: (_) => onChanged(),
        onSubmitted: onDone == null ? null : (_) => onDone!(),
      ),
    );
  }
}

Color _color(Palette p, int i) => p.gradients[(i + 1) % p.gradients.length][1];

class _PlotPainter extends CustomPainter {
  _PlotPainter({required this.series, required this.x0, required this.x1, required this.palette, this.yMin, this.yMax});
  final List<_Series> series;
  final double x0, x1;
  final double? yMin, yMax;
  final Palette palette;

  static const _samples = 400;

  @override
  void paint(Canvas canvas, Size size) {
    // Sample every function once; find the y range.
    final sampled = <List<Offset?>>[];
    var lo = double.infinity, hi = double.negativeInfinity;
    for (final s in series) {
      if (s.fn != null) {
        final row = <Offset?>[];
        for (var k = 0; k <= _samples; k++) {
          final x = x0 + (x1 - x0) * k / _samples;
          final y = s.fn!(x);
          if (y.isFinite) {
            row.add(Offset(x, y));
            lo = math.min(lo, y);
            hi = math.max(hi, y);
          } else {
            row.add(null);
          }
        }
        sampled.add(row);
      } else {
        sampled.add(s.points);
        for (final pt in s.points) {
          lo = math.min(lo, pt.dy);
          hi = math.max(hi, pt.dy);
        }
      }
    }
    if (!lo.isFinite || !hi.isFinite) {
      lo = -1;
      hi = 1;
    }
    // Tame huge spikes (tan, 1/x): clip to the 2nd–98th percentile.
    final ys = [
      for (final r in sampled)
        for (final o in r)
          if (o != null) o.dy,
    ]..sort();
    if (ys.length > 20) {
      final a = ys[(ys.length * .02).floor()], b = ys[(ys.length * .98).floor()];
      if ((hi - lo) > 8 * (b - a) && b > a) {
        lo = a;
        hi = b;
      }
    }
    lo = yMin ?? lo;
    hi = yMax ?? hi;
    if (hi - lo < 1e-9) {
      lo -= 1;
      hi += 1;
    }
    final pad = (hi - lo) * .08;
    lo -= pad;
    hi += pad;

    const left = 34.0, bottom = 18.0;
    final w = size.width - left, h = size.height - bottom;
    Offset map(double x, double y) => Offset(left + (x - x0) / (x1 - x0) * w, (hi - y) / (hi - lo) * h);

    final grid = Paint()
      ..color = palette.line
      ..strokeWidth = 1;
    final axis = Paint()
      ..color = palette.mute
      ..strokeWidth = 1.4;
    final label = TextStyle(color: palette.mute, fontSize: 10);

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final v in _ticks(x0, x1)) {
      final px = map(v, 0).dx;
      canvas.drawLine(Offset(px, 0), Offset(px, h), grid);
      _text(canvas, _fmt(v), Offset(px, h + 2), label, center: true);
    }
    for (final v in _ticks(lo, hi)) {
      final py = map(0, v).dy;
      canvas.drawLine(Offset(left, py), Offset(size.width, py), grid);
      _text(canvas, _fmt(v), Offset(left - 4, py - 6), label, right: true);
    }
    if (x0 <= 0 && x1 >= 0) canvas.drawLine(Offset(map(0, 0).dx, 0), Offset(map(0, 0).dx, h), axis);
    if (lo <= 0 && hi >= 0) canvas.drawLine(Offset(left, map(0, 0).dy), Offset(size.width, map(0, 0).dy), axis);

    canvas.clipRect(Rect.fromLTWH(left, 0, w, h));
    for (var i = 0; i < series.length; i++) {
      final color = _color(palette, i);
      if (series[i].fn != null) {
        final pen = Paint()
          ..color = color
          ..strokeWidth = 2.2
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round;
        final path = Path();
        var drawing = false;
        Offset? prev;
        for (final o in sampled[i]) {
          if (o == null) {
            drawing = false;
            prev = null;
            continue;
          }
          final pt = map(o.dx, o.dy);
          // Break at vertical asymptotes (huge jumps).
          if (drawing && prev != null && (pt.dy - prev.dy).abs() > h * 3) drawing = false;
          if (drawing) {
            path.lineTo(pt.dx, pt.dy.clamp(-h * 4, h * 5));
          } else {
            path.moveTo(pt.dx, pt.dy.clamp(-h * 4, h * 5));
            drawing = true;
          }
          prev = pt;
        }
        canvas.drawPath(path, pen);
      } else {
        final dot = Paint()..color = color;
        for (final o in sampled[i]) {
          if (o != null) canvas.drawCircle(map(o.dx, o.dy), 3.5, dot);
        }
      }
    }
    canvas.restore();
  }

  static List<double> _ticks(double a, double b) {
    final span = b - a;
    if (span <= 0 || !span.isFinite) return const [];
    final raw = span / 6;
    final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final step = [1.0, 2.0, 5.0, 10.0].map((m) => m * mag).firstWhere((s) => s >= raw, orElse: () => 10 * mag);
    final out = <double>[];
    for (var v = (a / step).ceil() * step; v <= b + 1e-9; v += step) {
      out.add(v.abs() < step * 1e-6 ? 0 : v);
    }
    return out;
  }

  static String _fmt(double v) {
    if (v == v.roundToDouble() && v.abs() < 1e6) return v.toInt().toString();
    final s = v.toStringAsPrecision(3);
    return s.contains('e') ? s : double.parse(s).toString();
  }

  static void _text(Canvas c, String s, Offset at, TextStyle style, {bool center = false, bool right = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = center ? at.dx - tp.width / 2 : (right ? at.dx - tp.width : at.dx);
    tp.paint(c, Offset(dx, at.dy));
    tp.dispose();
  }

  @override
  bool shouldRepaint(_PlotPainter old) => old.series != series || old.x0 != x0 || old.x1 != x1 || old.yMin != yMin || old.yMax != yMax || old.palette != palette;
}
