import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// One icon a space can wear: its name, glyph and search words.
@immutable
class SpaceIcon {
  const SpaceIcon(this.name, this.code, this.tags);
  final String name;
  final int code;

  /// Space-separated words ("math calculate formula …").
  final String tags;

  /// "chart-bell-curve" → "Chart bell curve".
  String get label {
    final words = name.replaceAll('-', ' ');
    return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
  }
}

/// The library of space icons: about 2,000 line icons from Lucide (ISC
/// licence, assets/fonts/Lucide-LICENSE.txt), each with search words, so
/// "math" or "curve" finds what fits. Built by
/// tool/icons/build_space_icons.py.
///
/// Glyphs are drawn as text in the `Lucide` font, never as `IconData`, so
/// release builds keep the whole font (icon tree shaking only trims fonts
/// used through constant `IconData`).
abstract final class SpaceIcons {
  static const asset = 'assets/icons/space_icons.json';
  static const fontFamily = 'Lucide';

  /// Bumps when the library has loaded; widgets listen to redraw.
  static final ready = ValueNotifier<bool>(false);

  static List<SpaceIcon> _all = const [];
  static Map<String, SpaceIcon> _byName = const {};
  static Future<void>? _loading;

  static List<SpaceIcon> get all => _all;

  /// Loads the library once (cheap; safe to call often).
  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      final raw = jsonDecode(await rootBundle.loadString(asset)) as Map<String, dynamic>;
      final list = [
        for (final e in raw['icons'] as List)
          if (e is List && e.length == 3) SpaceIcon(e[0] as String, e[1] as int, e[2] as String),
      ];
      _all = List.unmodifiable(list);
      _byName = {for (final i in list) i.name: i};
      ready.value = true;
    } catch (e) {
      _loading = null; // try again next time
      debugPrint('Space icons did not load: $e');
    }
  }

  /// The icon called [name]; null when unknown or not loaded yet.
  static SpaceIcon? byName(String name) => name.isEmpty ? null : _byName[name];

  /// Icons for [query], best first. Every word must match the name or a
  /// search word; whole-name and whole-word matches rank highest.
  static List<SpaceIcon> search(String query) {
    final words = query.toLowerCase().split(RegExp(r'[\s,]+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return _all;
    final scored = <(SpaceIcon, int)>[];
    for (final icon in _all) {
      var total = 0;
      for (final w in words) {
        final s = _score(icon, w);
        if (s == 0) {
          total = 0;
          break;
        }
        total += s;
      }
      if (total > 0) scored.add((icon, total));
    }
    scored.sort((a, b) {
      final s = b.$2.compareTo(a.$2);
      return s != 0 ? s : a.$1.name.length.compareTo(b.$1.name.length);
    });
    return [for (final (icon, _) in scored) icon];
  }

  static int _score(SpaceIcon icon, String w) {
    final name = icon.name;
    if (name == w) return 100;
    final parts = name.split('-');
    if (parts.contains(w)) return 70;
    if (name.startsWith(w)) return 60;
    if (parts.any((p) => p.startsWith(w))) return 50;
    final tags = ' ${icon.tags} ';
    if (tags.contains(' $w ')) return 40;
    if (tags.contains(' $w')) return 25;
    if (name.contains(w)) return 20;
    if (tags.contains(w)) return 10;
    return 0;
  }
}

/// A space icon drawn at [size] in [color].
class SpaceGlyph extends StatelessWidget {
  const SpaceGlyph(this.icon, {super.key, required this.size, required this.color});
  final SpaceIcon icon;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Center(
      child: Text(
        String.fromCharCode(icon.code),
        textScaler: TextScaler.noScaling,
        textDirection: TextDirection.ltr,
        style: TextStyle(fontFamily: SpaceIcons.fontFamily, fontSize: size, height: 1, color: color, fontFeatures: const []),
      ),
    ),
  );
}
