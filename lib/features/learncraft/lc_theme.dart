import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/settings.dart';
import '../../ui/design/design.dart';

/// LearnCraft's themes: one look for the whole app (Settings → Look).
/// Four built in (Light, Soft light, Soft dark, Dark), plus your own made
/// from JSON ([lcParseTheme]). 'app' follows the app's own colours.
class LcTheme {
  const LcTheme(this.id, this.name, this.nameAr, this.palette, {this.custom = false, this.json = ''});
  final String id, name, nameAr;

  /// Null for 'app'.
  final Palette? palette;

  /// Made by you from JSON (deletable); [json] is its definition.
  final bool custom;
  final String json;
  String label(bool ar) => ar ? nameAr : name;
}

Palette _p(
  String id,
  Brightness b, {
  required int bg,
  required int surface,
  required int ink,
  required int mute,
  required int line,
  required int field,
  required List<int> accent,
  List<int> red = const [0xFFFFA4A4, 0xFFE5484D],
  List<int> green = const [0xFF9BE3B6, 0xFF2F9E5B],
  List<int> amber = const [0xFFFFD99A, 0xFFE09A1B],
  List<int>? third,
}) => Palette(
  id: 'lc-$id',
  brightness: b,
  ink: Color(ink),
  bg: Color(bg),
  surface: Color(surface),
  mute: Color(mute),
  line: Color(line),
  field: Color(field),
  g1: [Color(red[0]), Color(red[1])],
  g2: [Color(accent[0]), Color(accent[1])],
  g3: [Color((third ?? accent)[0]), Color((third ?? accent)[1])],
  g4: [Color(green[0]), Color(green[1])],
  g5: [Color(amber[0]), Color(amber[1])],
).guarded();

/// The four built-in themes. Text is near black or near white on every
/// surface (well above 7:1), so it reads clearly in all of them.
final lcBuiltInThemes = <LcTheme>[
  LcTheme(
    'light',
    'Light',
    'فاتح',
    _p('light', Brightness.light, bg: 0xFFF7F7F5, surface: 0xFFFFFFFF, ink: 0xFF111111, mute: 0xFF56565A, line: 0xFFE3E3DF, field: 0xFFEFEFEB, accent: [0xFFFFC2AD, 0xFFC4441C]),
  ),
  LcTheme(
    'softlight',
    'Soft light',
    'فاتح هادئ',
    _p('softlight', Brightness.light, bg: 0xFFE6E3DC, surface: 0xFFF0EDE7, ink: 0xFF161514, mute: 0xFF4E4B46, line: 0xFFD0CBC1, field: 0xFFDCD8D0, accent: [0xFFF2B9A3, 0xFFAD3C18]),
  ),
  LcTheme(
    'softdark',
    'Soft dark',
    'داكن هادئ',
    _p(
      'softdark',
      Brightness.dark,
      bg: 0xFF2E3136,
      surface: 0xFF373A40,
      ink: 0xFFF4F4F5,
      mute: 0xFFC0C3C9,
      line: 0xFF4A4E55,
      field: 0xFF42464D,
      accent: [0xFFFFC2AD, 0xFFFF9C80],
      red: [0xFFFF9C9C, 0xFFFF7A7A],
      green: [0xFF9BE3B6, 0xFF6FD39A],
      amber: [0xFFFFD99A, 0xFFF2BC52],
    ),
  ),
  LcTheme(
    'dark',
    'Dark',
    'داكن',
    _p(
      'dark',
      Brightness.dark,
      bg: 0xFF121212,
      surface: 0xFF1C1C1E,
      ink: 0xFFF5F5F5,
      mute: 0xFFADADB2,
      line: 0xFF2E2E31,
      field: 0xFF27272A,
      accent: [0xFFFFC2AD, 0xFFFF9C80],
      red: [0xFFFF9C9C, 0xFFFF7A7A],
      green: [0xFF9BE3B6, 0xFF6FD39A],
      amber: [0xFFFFD99A, 0xFFF2BC52],
    ),
  ),
];

/// Your themes (from Settings, kept in the vault); set by [lcSetCustomThemes].
List<LcTheme> _custom = const [];
String _customKey = '';

/// Every theme: 'app', the four built in, then yours.
List<LcTheme> get lcThemes => [const LcTheme('app', 'Same as app', 'مثل التطبيق', null), ...lcBuiltInThemes, ..._custom];

/// Loads your themes from their JSON definitions (bad ones are skipped).
void lcSetCustomThemes(List<String> definitions) {
  final key = definitions.join('\u0000');
  if (key == _customKey) return;
  _customKey = key;
  _custom = [
    for (final d in definitions)
      if (lcParseTheme(d) case (final LcTheme theme, _)) theme,
  ];
}

/// Theme ids of earlier versions, mapped to their closest look today.
const _legacyThemes = {
  'paper': 'light', 'sky': 'light', 'studio': 'light', 'sepia': 'softlight', //
  'linen': 'softlight', 'sunrise': 'softlight', 'tide': 'softlight', 'sage': 'softlight', 'fern': 'softlight', 'solarized': 'softlight',
  'graphite': 'softdark', 'nord': 'softdark', 'midnight': 'dark', 'ember': 'dark', 'dracula': 'dark',
};

LcTheme lcThemeById(String id) {
  final key = _legacyThemes[id] ?? id;
  return lcThemes.where((t) => t.id == key).firstOrNull ?? lcThemes.first;
}

/// The rules for a theme's JSON, to give an AI (or follow by hand).
const lcThemeRules = r"""Write a LearnCraft theme as one JSON object, and nothing else:

{
  "id": "ocean",            // lowercase letters, digits and dashes; unique
  "name": "Ocean",          // shown in Settings
  "dark": false,            // true for a dark theme
  "background": "#F4F7FA",  // behind everything
  "surface": "#FFFFFF",     // cards, the page, menus
  "text": "#0D1B2A",        // main text
  "muted": "#46525E",       // secondary text: dates, counts, hints
  "line": "#D9E1E8",        // borders and dividers
  "field": "#E8EEF3",       // text boxes, chips, the selected row
  "accent": "#1F6FB2"       // buttons, links, highlights
}

Rules:
- Colours are 6-digit hex like "#1F6FB2".
- Text must be very readable: "text" needs a contrast of at least 7:1 against
  "background", "surface" and "field" (dark text on light, or light on dark).
- "muted" needs at least 4.5:1 against "background", "surface" and "field".
- "line" and "field" should differ slightly from "surface" so cards and boxes show.
- For a dark theme set "dark": true, use dark background/surface/field and light text.
- "accent" must stand out on "surface" (at least 3:1).
- Do not add other keys. Do not write comments in the JSON.""";

Color? _hex(Object? v) {
  final s = '$v'.trim();
  final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(s);
  return m == null ? null : Color(0xFF000000 | int.parse(m[1]!, radix: 16));
}

/// Reads a theme from JSON. Returns the theme (or null) and what is wrong
/// with it (empty when it is fine).
(LcTheme?, List<String>) lcParseTheme(String text) {
  Object? j;
  try {
    j = jsonDecode(text);
  } catch (_) {
    return (null, ['It is not valid JSON (check commas and quotes; no comments).']);
  }
  if (j is! Map) return (null, ['It should be one JSON object { … }.']);
  final problems = <String>[];
  final id = '${j['id'] ?? ''}'.trim();
  final name = '${j['name'] ?? ''}'.trim();
  if (!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(id)) problems.add('"id": lowercase letters, digits and dashes.');
  if ([...lcBuiltInThemes.map((t) => t.id), 'app', ..._legacyThemes.keys].contains(id)) problems.add('"id": "$id" is a built-in theme; pick another.');
  if (name.isEmpty) problems.add('"name" is missing.');
  final colors = <String, Color>{};
  for (final k in ['background', 'surface', 'text', 'muted', 'line', 'field', 'accent']) {
    final c = _hex(j[k]);
    if (c == null) {
      problems.add('"$k" should be a colour like "#1F6FB2".');
    } else {
      colors[k] = c;
    }
  }
  if (problems.isNotEmpty) return (null, problems);
  String ratio(double r) => '${r.toStringAsFixed(1)}:1';
  for (final on in ['background', 'surface', 'field']) {
    final t = Palette.contrast(colors['text']!, colors[on]!);
    if (t < 7) problems.add('"text" on "$on" is ${ratio(t)}; it needs 7:1.');
    final m = Palette.contrast(colors['muted']!, colors[on]!);
    if (m < 4.5) problems.add('"muted" on "$on" is ${ratio(m)}; it needs 4.5:1.');
  }
  final a = Palette.contrast(colors['accent']!, colors['surface']!);
  if (a < 3) problems.add('"accent" on "surface" is ${ratio(a)}; it needs 3:1.');
  if (problems.isNotEmpty) return (null, problems);
  final dark = j['dark'] == true;
  final accent = colors['accent']!;
  final soft = Color.lerp(accent, dark ? Colors.black : Colors.white, .55)!;
  final palette = Palette(
    id: 'lc-$id',
    brightness: dark ? Brightness.dark : Brightness.light,
    ink: colors['text']!,
    bg: colors['background']!,
    surface: colors['surface']!,
    mute: colors['muted']!,
    line: colors['line']!,
    field: colors['field']!,
    g1: dark ? const [Color(0xFFFF9C9C), Color(0xFFFF7A7A)] : const [Color(0xFFFFA4A4), Color(0xFFE5484D)],
    g2: [soft, accent],
    g3: [soft, accent],
    g4: dark ? const [Color(0xFF9BE3B6), Color(0xFF6FD39A)] : const [Color(0xFF9BE3B6), Color(0xFF2F9E5B)],
    g5: dark ? const [Color(0xFFFFD99A), Color(0xFFF2BC52)] : const [Color(0xFFFFD99A), Color(0xFFE09A1B)],
  ).guarded();
  return (LcTheme(id, name, name, palette, custom: true, json: const JsonEncoder.withIndent('  ').convert(j)), const <String>[]);
}

/// Paints [child] in a notebook theme: palette and Material theme both, so
/// fields, menus and text all follow it.
class LcThemed extends StatelessWidget {
  const LcThemed({super.key, required this.theme, required this.child});
  final String theme;
  final Widget child;

  /// The theme id painting [context] ('app' outside any notebook theme), so
  /// sheets opened from a themed notebook use the same look.
  static String of(BuildContext context) => maybeOf(context) ?? 'app';

  /// Null outside LearnCraft's themed area (e.g. the screen's own context).
  static String? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_LcThemeId>()?.id;

  @override
  Widget build(BuildContext context) {
    final palette = lcThemeById(theme).palette;
    if (palette == null) return _LcThemeId(id: 'app', child: child);
    final settings = context.watch<AppSettings>();
    return _LcThemeId(
      id: theme,
      child: PaletteScope(
        palette: palette,
        child: Theme(
          data: buildTheme(palette, settings.font, arabicFont: settings.arabicFont),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: palette.ink),
            child: ColoredBox(color: palette.bg, child: child),
          ),
        ),
      ),
    );
  }
}

class _LcThemeId extends InheritedWidget {
  const _LcThemeId({required this.id, required super.child});
  final String id;
  @override
  bool updateShouldNotify(_LcThemeId old) => old.id != id;
}
