import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Every colour in the UI is a token from the active [Palette] (docs/DESIGN.md §2).
/// Read it with `context.palette`; never hardcode colours in screens.
@immutable
class Palette {
  const Palette({
    required this.id,
    required this.brightness,
    required this.ink,
    required this.bg,
    required this.surface,
    required this.mute,
    required this.line,
    required this.field,
    required this.g1,
    required this.g2,
    required this.g3,
    required this.g4,
    required this.g5,
  });

  final String id;
  final Brightness brightness;
  final Color ink, bg, surface, mute, line, field;

  /// Stored gradient pairs `[light, strong]`. `g2` is the accent; `g1`
  /// (red), `g4` (green) and `g5` (amber) carry meaning only (§2.1).
  final List<Color> g1, g2, g3, g4, g5;

  bool get isDark => brightness == Brightness.dark;

  /// Identity colours (services, task lists, calendars): five shades of the
  /// one accent, so the app reads as one colour (docs/DESIGN.md §2.1). Index 1 is
  /// the accent itself. Meaning colours ([error], [success], [warning]) are
  /// separate and never come from here.
  List<List<Color>> get gradients => _shades[this] ??= _accentShades();
  static final _shades = Expando<List<List<Color>>>('accentShades');

  /// Names for the five shades in colour pickers (task lists, calendars).
  static const shadeNames = ['Dusk', 'Accent', 'Soft', 'Deep', 'Light'];

  List<List<Color>> _accentShades() {
    final a = HSLColor.fromColor(g2[1]);
    final light = HSLColor.fromColor(g2[0]);
    // (hue shift, lightness shift) per slot; small steps keep one family
    // while neighbours stay tellable apart.
    const steps = [(-14.0, -.1), (0.0, 0.0), (12.0, .08), (-6.0, -.2), (8.0, .14)];
    return [
      for (final (dh, dl) in steps)
        if (dh == 0 && dl == 0)
          g2
        else
          [
            light.withHue((light.hue + dh) % 360).withLightness((light.lightness + dl * .5).clamp(.55, .9)).toColor(),
            _strong(a.withHue((a.hue + dh) % 360).withLightness((a.lightness + dl).clamp(.18, .7)).toColor()),
          ],
    ];
  }

  /// Contrast a strong shade needs with the page ([bg] and [surface]). It is
  /// used for coloured text, icons and borders on the page, so in dark
  /// themes it must read like body text (WCAG 4.5); light themes keep their
  /// deeper accents and need 3 (the level for icons and bold labels).
  double get strongOnPage => isDark ? 4.5 : 3;

  /// A strong shade made safe both ways: under white text as a fill, and as
  /// text or icons on the page. When the two pull apart (dark themes), the
  /// page wins: [on] already picks dark text for fills that got light.
  Color _strong(Color c) {
    final fill = _towards(c, Colors.black, (x) => contrast(Colors.white, x) >= 3);
    return readableOn(readableOn(fill, bg, min: strongOnPage), surface, min: strongOnPage);
  }

  /// [color] moved just far enough from [background] (lighter on a dark
  /// one, darker on a light one) to reach contrast [min]. Use it for
  /// coloured text and icons on a tinted fill, such as a callout.
  Color readableOn(Color color, Color background, {double min = 4.5}) {
    final away = background.computeLuminance() < .18 ? Colors.white : Colors.black;
    return _towards(color, away, (x) => contrast(x, background) >= min, step: .02, tries: 200);
  }

  /// Foreground for text and icons on an `ink` fill (selected chips, nav,
  /// primary button): whichever of white and the background reads better.
  Color get onInk => contrast(Colors.white, ink) >= contrast(bg, ink) ? Colors.white : bg;

  /// Foreground for text and icons on any coloured fill [fill] (accent
  /// buttons, badges, space dots). White while it reads well (contrast 4.5),
  /// otherwise whichever of white and near-black reads better, so light
  /// accents (yellow, sky, sage) get dark text.
  static Color on(Color fill) {
    final white = contrast(Colors.white, fill);
    if (white >= 4.5) return Colors.white;
    return white >= contrast(_onDark, fill) ? Colors.white : _onDark;
  }

  static const _onDark = Color(0xFF1C1B19);

  // Meaning colours keep their own hues whatever the accent: red deletes
  // and errors, green success, amber warnings. Info and highlight are the
  // accent's own shades.
  List<Color> get success => g4;
  List<Color> get error => g1;
  List<Color> get info => g2;
  List<Color> get warning => g5;
  List<Color> get highlight => gradients[2];

  /// The default look: warm paper, near-black ink, one coral accent.
  static const calm = Palette(
    id: 'calm',
    brightness: Brightness.light,
    ink: Color(0xFF26241F),
    bg: Color(0xFFFBFAF7),
    surface: Color(0xFFFFFFFF),
    mute: Color(0xFF6F6B64),
    line: Color(0xFFE9E6E0),
    field: Color(0xFFF2F0EB),
    g1: [Color(0xFFF2A9A0), Color(0xFFC8372D)],
    g2: [Color(0xFFF4B5A6), Color(0xFFC4472F)],
    g3: [Color(0xFFB9C4F5), Color(0xFF3A5BD9)],
    g4: [Color(0xFFA9D3B5), Color(0xFF2F7A4A)],
    g5: [Color(0xFFF7D48A), Color(0xFFB7791F)],
  );

  /// The default look at night: graphite, warm white ink, the same coral.
  static const calmDark = Palette(
    id: 'calm',
    brightness: Brightness.dark,
    ink: Color(0xFFECE9E3),
    bg: Color(0xFF191918),
    surface: Color(0xFF202020),
    mute: Color(0xFF9B9892),
    line: Color(0xFF2F2E2C),
    field: Color(0xFF292927),
    g1: [Color(0xFFF09A90), Color(0xFFD94A3D)],
    g2: [Color(0xFFF3A994), Color(0xFFC8503A)],
    g3: [Color(0xFFA8B6F2), Color(0xFF4F6BE0)],
    g4: [Color(0xFF98CCA6), Color(0xFF3B8A57)],
    g5: [Color(0xFFF2CB7E), Color(0xFFB27A22)],
  );

  /// [calmDark] with its guard rails applied (what the app shows at night).
  static final _calmNight = calmDark.guarded();

  /// Presets shown as gradient circles in Profile. Ids stay stable.
  static final presets = <Palette>[
    calm,
    Palette.fromAccent(const Color(0xFF2E9C9A), id: 'lagoon'),
    Palette.fromAccent(const Color(0xFF8A5CF0), id: 'plum'),
    Palette.fromAccent(const Color(0xFF3F9F5A), id: 'pine'),
    Palette.fromAccent(const Color(0xFFE0784A), id: 'dune'),
  ];

  /// The accent the palette was built around (used by pickers and widgets).
  Color get accent => g2[1];

  /// Derive a full palette from one accent (docs/DESIGN.md §2.1). Identity colours
  /// are the accent's shades ([gradients]); red, green and amber keep their
  /// own hues so meaning never changes with the accent.
  factory Palette.fromAccent(Color accent, {String id = 'custom'}) {
    final a = HSLColor.fromColor(accent);
    final hue = a.hue;
    Color tone(double h, double s, double l) => HSLColor.fromAHSL(1, h % 360, s.clamp(0, 1), l.clamp(0, 1)).toColor();
    double tint(double base) {
      final delta = ((hue - base + 540) % 360) - 180;
      return base + delta * .12;
    }

    List<Color> pair(double h, {double s = .78}) => [tone(h, s, .78), tone(h, s, .5)];
    final sat = a.saturation.clamp(.45, .85);
    return Palette(
      id: id,
      brightness: Brightness.light,
      ink: tone(hue, .28, .16),
      bg: tone(hue, .2, .965),
      surface: tone(hue, .3, .995),
      mute: tone(hue, .1, .5),
      line: tone(hue, .18, .9),
      field: tone(hue, .2, .94),
      // Meaning colours are not tinted: red, green and amber stay put.
      g1: pair(4),
      g2: pair(hue, s: sat),
      g3: pair(tint(340), s: .72),
      g4: pair(158, s: .6),
      g5: pair(36, s: .9),
    ).guarded();
  }

  /// Dark set derived from the light tokens (docs/DESIGN.md §2.2).
  Palette toDark() {
    if (isDark) return this;
    if (id == calm.id) return _calmNight;
    final hue = HSLColor.fromColor(ink).hue;
    final s = HSLColor.fromColor(ink).saturation.clamp(0.0, .35);
    Color tone(double l, [double? sat]) => HSLColor.fromAHSL(1, hue, sat ?? s, l).toColor();
    List<Color> soften(List<Color> g) => [
      for (final c in g)
        () {
          final h = HSLColor.fromColor(c);
          return h.withSaturation(h.saturation * .9).toColor();
        }(),
    ];
    return Palette(
      id: id,
      brightness: Brightness.dark,
      ink: tone(.93, .12),
      bg: tone(.085),
      surface: tone(.13),
      mute: tone(.64, .1),
      line: tone(.21),
      field: tone(.17),
      g1: soften(g1),
      g2: soften(g2),
      g3: soften(g3),
      g4: soften(g4),
      g5: soften(g5),
    ).guarded();
  }

  Palette resolve(Brightness platform, ThemeMode mode) {
    final dark = switch (mode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system => platform == Brightness.dark,
    };
    return dark ? toDark() : this;
  }

  // ---- Guard rails (docs/DESIGN.md §2.4): auto-correct, never reject. ----

  static double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (math.max(la, lb) + .05) / (math.min(la, lb) + .05);
  }

  static Color _towards(Color c, Color target, bool Function(Color) ok, {double step = .08, int tries = 40}) {
    var value = c;
    for (var i = 0; i < tries && !ok(value); i++) {
      value = Color.lerp(value, target, step)!;
    }
    return value;
  }

  Palette guarded() {
    final extreme = isDark ? Colors.white : Colors.black;
    Color distinct(Color c) {
      var value = c;
      for (var i = 0; i < 20 && (contrast(value, bg) < 1.06 || contrast(value, surface) < 1.06); i++) {
        value = Color.lerp(value, extreme, .03)!;
      }
      return value;
    }

    final fixedField = distinct(field);
    final fixedInk = _towards(ink, extreme, (c) => contrast(c, bg) >= 4.5 && contrast(c, surface) >= 4.5);
    // Secondary text sits on the page, on cards and in fields.
    final fixedMute = _towards(mute, extreme, (c) => [bg, surface, fixedField].every((on) => contrast(c, on) >= 3.5), step: .03, tries: 100);
    List<Color> strong(List<Color> g) => [g[0], _strong(g[1])];

    return Palette(
      id: id,
      brightness: brightness,
      ink: fixedInk,
      bg: bg,
      surface: surface,
      mute: fixedMute,
      line: distinct(line),
      field: fixedField,
      g1: strong(g1),
      g2: strong(g2),
      g3: strong(g3),
      g4: strong(g4),
      g5: strong(g5),
    );
  }

  // ---- JSON contract (docs/DESIGN.md §2.2). ----

  static String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
  static Color? _parse(Object? v) {
    if (v is! String) return null;
    final s = v.replaceFirst('#', '');
    if (s.length != 6) return null;
    final n = int.tryParse(s, radix: 16);
    return n == null ? null : Color(0xFF000000 | n);
  }

  Map<String, dynamic> toJson() => {
    'v': 1,
    'id': id,
    'tokens': {'ink': _hex(ink), 'bg': _hex(bg), 'surface': _hex(surface), 'mute': _hex(mute), 'line': _hex(line), 'field': _hex(field)},
    'gradients': {
      for (final (i, g) in gradients.indexed) 'g${i + 1}': [_hex(g[0]), _hex(g[1])],
    },
  };

  /// Invalid or missing JSON falls back to [calm]; values are sanitised.
  static Palette fromJson(Object? json) {
    try {
      final j = Map<String, dynamic>.from(json as Map);
      final t = Map<String, dynamic>.from(j['tokens'] as Map);
      final g = Map<String, dynamic>.from(j['gradients'] as Map);
      List<Color> pair(String k, List<Color> fallback) {
        final list = g[k];
        if (list is! List || list.length != 2) return fallback;
        return [_parse(list[0]) ?? fallback[0], _parse(list[1]) ?? fallback[1]];
      }

      return Palette(
        id: j['id'] as String? ?? 'custom',
        brightness: Brightness.light,
        ink: _parse(t['ink']) ?? calm.ink,
        bg: _parse(t['bg']) ?? calm.bg,
        surface: _parse(t['surface']) ?? calm.surface,
        mute: _parse(t['mute']) ?? calm.mute,
        line: _parse(t['line']) ?? calm.line,
        field: _parse(t['field']) ?? calm.field,
        g1: pair('g1', calm.g1),
        g2: pair('g2', calm.g2),
        g3: pair('g3', calm.g3),
        g4: pair('g4', calm.g4),
        g5: pair('g5', calm.g5),
      ).guarded();
    } catch (_) {
      return calm;
    }
  }

  static Palette lerp(Palette a, Palette b, double t) {
    Color c(Color x, Color y) => Color.lerp(x, y, t)!;
    List<Color> g(List<Color> x, List<Color> y) => [c(x[0], y[0]), c(x[1], y[1])];
    return Palette(
      id: t < .5 ? a.id : b.id,
      brightness: t < .5 ? a.brightness : b.brightness,
      ink: c(a.ink, b.ink),
      bg: c(a.bg, b.bg),
      surface: c(a.surface, b.surface),
      mute: c(a.mute, b.mute),
      line: c(a.line, b.line),
      field: c(a.field, b.field),
      g1: g(a.g1, b.g1),
      g2: g(a.g2, b.g2),
      g3: g(a.g3, b.g3),
      g4: g(a.g4, b.g4),
      g5: g(a.g5, b.g5),
    );
  }

  @override
  bool operator ==(Object other) => other is Palette && other.brightness == brightness && other.toJson().toString() == toJson().toString();
  @override
  int get hashCode => Object.hash(brightness, toJson().toString());
}

class PaletteScope extends InheritedWidget {
  const PaletteScope({super.key, required this.palette, required super.child});
  final Palette palette;
  static Palette of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PaletteScope>()?.palette ?? Palette.calm;
  @override
  bool updateShouldNotify(PaletteScope old) => old.palette != palette;
}

extension PaletteX on BuildContext {
  Palette get palette => PaletteScope.of(this);
}

/// Animates palette changes (400 ms, easeOutCubic) and rebuilds below it.
class PaletteHost extends StatefulWidget {
  const PaletteHost({super.key, required this.target, required this.builder});
  final Palette target;
  final Widget Function(BuildContext context, Palette palette) builder;
  @override
  State<PaletteHost> createState() => _PaletteHostState();
}

class _PaletteHostState extends State<PaletteHost> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 400), value: 1);
  late Palette _from = widget.target, _to = widget.target;

  @override
  void didUpdateWidget(PaletteHost old) {
    super.didUpdateWidget(old);
    if (widget.target != _to) {
      _from = _current;
      _to = widget.target;
      _controller.forward(from: 0);
    }
  }

  Palette get _current => _controller.value >= 1 ? _to : Palette.lerp(_from, _to, Curves.easeOutCubic.transform(_controller.value));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) {
      final palette = _current;
      return PaletteScope(palette: palette, child: widget.builder(context, palette));
    },
  );
}
