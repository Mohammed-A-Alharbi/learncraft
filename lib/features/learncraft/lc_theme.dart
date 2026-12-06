import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/settings.dart';
import '../../ui/design/design.dart';

/// Space themes. A space can look different from the rest of the app: a
/// dark Midnight space inside a light app, or the other way round. 'app'
/// follows the app's own colours (light or dark with the system).
class LcTheme {
  const LcTheme(this.id, this.name, this.nameAr, this.palette);
  final String id, name, nameAr;

  /// Null for 'app'.
  final Palette? palette;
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

final lcThemes = <LcTheme>[
  const LcTheme('app', 'Same as app', 'مثل التطبيق', null),
  // Light.
  LcTheme(
    'paper',
    'Paper',
    'ورق',
    _p('paper', Brightness.light, bg: 0xFFF7F5F1, surface: 0xFFFFFFFF, ink: 0xFF111111, mute: 0xFF6A6864, line: 0xFFE6E2DA, field: 0xFFECE9E3, accent: [0xFF9A9A9A, 0xFF3D3D3D]),
  ),
  LcTheme(
    'linen',
    'Linen',
    'كتان',
    _p('linen', Brightness.light, bg: 0xFFF3EFE6, surface: 0xFFFAF8F3, ink: 0xFF1A1A1A, mute: 0xFF6B665C, line: 0xFFE0D9C9, field: 0xFFE8E2D4, accent: [0xFF8E8A80, 0xFF2B2B2B]),
  ),
  LcTheme(
    'sunrise',
    'Sunrise',
    'شروق',
    _p(
      'sunrise',
      Brightness.light,
      bg: 0xFFFFF4E0,
      surface: 0xFFFFFAF0,
      ink: 0xFF3A1A0A,
      mute: 0xFF8A5E40,
      line: 0xFFF6DDB4,
      field: 0xFFFFE9C4,
      accent: [0xFFFFB27A, 0xFFEF6F26],
      third: [0xFFFFD23F, 0xFFA32D0C],
      amber: [0xFFFFE08A, 0xFFC98A00],
    ),
  ),
  LcTheme(
    'tide',
    'Tide',
    'مدّ',
    _p(
      'tide',
      Brightness.light,
      bg: 0xFFF3ECE0,
      surface: 0xFFFAF6EF,
      ink: 0xFF1A2440,
      mute: 0xFF5E6478,
      line: 0xFFE4D9C4,
      field: 0xFFEFE2CC,
      accent: [0xFFF2A193, 0xFFE2452F],
      third: [0xFF8E9BC4, 0xFF1A2440],
      amber: [0xFFFFE08A, 0xFFC99A00],
    ),
  ),
  LcTheme(
    'studio',
    'Studio',
    'ستوديو',
    _p(
      'studio',
      Brightness.light,
      bg: 0xFFF6F1E7,
      surface: 0xFFFCFAF5,
      ink: 0xFF1F2340,
      mute: 0xFF66687A,
      line: 0xFFE6DECD,
      field: 0xFFF1E9DA,
      accent: [0xFFAFC0FF, 0xFF3A5BFF],
      third: [0xFFFF9CB4, 0xFFFF4F7B],
      amber: [0xFFFFDA7A, 0xFFFFB800],
    ),
  ),
  LcTheme(
    'sky',
    'Sky',
    'سماء',
    _p(
      'sky',
      Brightness.light,
      bg: 0xFFF7FAFF,
      surface: 0xFFFFFFFF,
      ink: 0xFF0B2A5C,
      mute: 0xFF5A6B88,
      line: 0xFFDDE8F6,
      field: 0xFFEEF6FF,
      accent: [0xFF8FD6F0, 0xFF0B7FB0],
      third: [0xFFFFB0D6, 0xFFFF5CAE],
    ),
  ),
  LcTheme(
    'sage',
    'Sage',
    'مريمية',
    _p(
      'sage',
      Brightness.light,
      bg: 0xFFEEF0E6,
      surface: 0xFFF7F8F2,
      ink: 0xFF1F3328,
      mute: 0xFF5C6B5F,
      line: 0xFFDADFCB,
      field: 0xFFE3E7D6,
      accent: [0xFFA8C79A, 0xFF5C8A6B],
      third: [0xFFA8C79A, 0xFF2F4A3A],
    ),
  ),
  LcTheme(
    'fern',
    'Fern',
    'سرخس',
    _p('fern', Brightness.light, bg: 0xFFEEF3E4, surface: 0xFFF8FAF3, ink: 0xFF16341F, mute: 0xFF556B58, line: 0xFFD7E2C5, field: 0xFFDFE9D0, accent: [0xFFB8E04B, 0xFF2F7A44]),
  ),
  // Dark.
  LcTheme(
    'graphite',
    'Graphite',
    'جرافيت',
    _p('graphite', Brightness.dark, bg: 0xFF1A1A1A, surface: 0xFF222222, ink: 0xFFECE9E3, mute: 0xFF9A9A9A, line: 0xFF333333, field: 0xFF2B2B2B, accent: [0xFFD8D4CC, 0xFF6E6A64]),
  ),
  LcTheme(
    'midnight',
    'Midnight',
    'منتصف الليل',
    _p(
      'midnight',
      Brightness.dark,
      bg: 0xFF08090C,
      surface: 0xFF0F1218,
      ink: 0xFFE4F6FF,
      mute: 0xFF8A97A8,
      line: 0xFF1E2430,
      field: 0xFF161A22,
      accent: [0xFF47C6FF, 0xFF1F3FFF],
      third: [0xFFD9FBFF, 0xFF47C6FF],
    ),
  ),
  LcTheme(
    'ember',
    'Ember',
    'جمر',
    _p(
      'ember',
      Brightness.dark,
      bg: 0xFF120806,
      surface: 0xFF1A0B07,
      ink: 0xFFFFE1B8,
      mute: 0xFFB08B6E,
      line: 0xFF2E1A12,
      field: 0xFF241109,
      accent: [0xFFFF9B3D, 0xFFD9481A],
      third: [0xFFFFE1B8, 0xFFFF9B3D],
      amber: [0xFFFFD08A, 0xFFFF9B3D],
    ),
  ),
];

/// Theme ids of earlier versions, mapped to their closest look today.
const _legacyThemes = {'light': 'paper', 'sepia': 'linen', 'solarized': 'sunrise', 'dark': 'graphite', 'dracula': 'midnight', 'nord': 'midnight'};

LcTheme lcThemeById(String id) {
  final key = _legacyThemes[id] ?? id;
  return lcThemes.where((t) => t.id == key).firstOrNull ?? lcThemes.first;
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
