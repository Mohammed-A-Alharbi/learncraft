import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/design/palette.dart';

class AppSettings extends ChangeNotifier {
  AppSettings(this._prefs) {
    accent = Color(_prefs.getInt('appearance.accent') ?? 0xff7360d5);
    final savedMode = _prefs.getString('appearance.mode');
    mode = ThemeMode.values.where((m) => m.name == savedMode).firstOrNull ?? ThemeMode.system;
    final savedFont = _prefs.getString('appearance.font');
    customFonts = _prefs.getStringList(_customKey) ?? [];
    font = allFonts.contains(savedFont) ? savedFont! : fonts.first;
    final savedArabic = _prefs.getString('appearance.arabicFont');
    arabicFont = arabicFonts.contains(savedArabic) ? savedArabic! : arabicFonts.first;
    avatar = _prefs.getString('profile.avatar');
    textScale = (_prefs.getDouble('appearance.textScale') ?? 1).clamp(.8, 1.4);
    servicesAsList = _prefs.getBool('services.list') ?? false;
    name = _prefs.getString('profile.name') ?? '';
    pinned = (_prefs.getStringList('home.pinned') ?? ['calendar', 'tasks', 'notes']).toSet();
    palette = _readPalette(_prefs.getString('appearance.palette'));
    language = _prefs.getString('app.language') == 'ar' ? 'ar' : 'en';
    homeOrder = _prefs.getStringList('home.order') ?? const [];
    homeSizes = _readSizes(_prefs.getString('home.sizes'));
  }
  static Map<String, String> _readSizes(Object? raw) {
    try {
      final map = raw is String ? jsonDecode(raw) : raw;
      return {
        for (final e in Map<String, dynamic>.from(map as Map).entries)
          if (e.value is String) e.key: e.value as String,
      };
    } catch (_) {
      return const {};
    }
  }

  static Palette _readPalette(Object? raw) {
    if (raw is String) {
      try {
        return Palette.fromJson(jsonDecode(raw));
      } catch (_) {
        return Palette.calm;
      }
    }
    return raw == null ? Palette.calm : Palette.fromJson(raw);
  }

  final SharedPreferences _prefs;

  /// English fonts (bundled). Imported fonts are added per device
  /// ([customFonts]). Ids are the asset file names in assets/fonts/.
  static const fonts = ['Inter', 'Manrope', 'Roboto', 'OpenSans', 'Nunito', 'Montserrat', 'DMSans', 'PlusJakartaSans', 'Lora', 'PlayfairDisplay'];

  /// Arabic fonts (bundled); used for Arabic letters in any text.
  static const arabicFonts = ['NotoNaskhArabic', 'Cairo', 'NotoSansArabic', 'NotoKufiArabic', 'ReadexPro', 'Vazirmatn', 'Alexandria', 'Changa', 'ElMessiri', 'ReemKufi'];

  /// Readable names for font ids.
  static String fontLabel(String id) =>
      const {
        'OpenSans': 'Open Sans',
        'DMSans': 'DM Sans',
        'PlusJakartaSans': 'Jakarta Sans',
        'PlayfairDisplay': 'Playfair',
        'NotoNaskhArabic': 'Noto Naskh',
        'NotoSansArabic': 'Noto Sans',
        'NotoKufiArabic': 'Noto Kufi',
        'ReadexPro': 'Readex Pro',
        'ElMessiri': 'El Messiri',
        'ReemKufi': 'Reem Kufi',
      }[id] ??
      id;

  /// Declared in pubspec (loaded at startup); the rest load on first use so
  /// the web app doesn't download every font.
  static const _eager = {'Inter', 'Manrope', 'Lora'};
  static final _loaded = <String>{..._eager};

  /// Loads a bundled font the first time it is needed.
  static Future<void> ensureFont(String family) async {
    if (_loaded.contains(family) || !(fonts.contains(family) || arabicFonts.contains(family))) {
      return;
    }
    _loaded.add(family);
    try {
      await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$family.ttf'))).load();
    } catch (_) {
      _loaded.remove(family);
    }
  }

  /// Loads the chosen fonts before the first frame.
  static Future<void> loadChosenFonts(SharedPreferences prefs) =>
      Future.wait([ensureFont(prefs.getString('appearance.font') ?? fonts.first), ensureFont(prefs.getString('appearance.arabicFont') ?? arabicFonts.first)]);
  static const _customKey = 'appearance.customFonts';

  /// Text size presets shown in Profile (multiplies the system text size).
  static const textScales = [(.9, 'Small'), (1.0, 'Default'), (1.15, 'Large'), (1.3, 'Larger')];

  /// Fonts imported on this device; their files are stored locally.
  late List<String> customFonts;
  List<String> get allFonts => [...fonts, ...customFonts];
  late double textScale;

  /// Services screen layout: list rows instead of grid tiles.
  late bool servicesAsList;

  /// Registers every imported font with the engine. Call before runApp.
  static Future<void> loadCustomFonts(SharedPreferences prefs) async {
    for (final family in prefs.getStringList(_customKey) ?? <String>[]) {
      final data = prefs.getString('appearance.fontFile.$family');
      if (data == null) continue;
      try {
        await _register(family, base64Decode(data));
      } catch (_) {
        // A damaged file falls back to the default font.
      }
    }
  }

  static Future<void> _register(String family, Uint8List bytes) => (FontLoader(family)..addFont(Future.value(ByteData.view(bytes.buffer)))).load();
  static const accents = [Color(0xff7360d5), Color(0xff26796b), Color(0xff3577c9), Color(0xffb64d79), Color(0xffa26b24)];
  late Color accent;
  late ThemeMode mode;
  late String font;
  late String arabicFont;

  /// Profile picture: small JPEG as base64 (synced with settings).
  String? avatar;
  late String name;
  late Set<String> pinned;

  /// Home card order (card ids; unknown cards follow in default order) and
  /// each card's size name ('small' | 'medium' | 'large'). Synced.
  late List<String> homeOrder;

  /// Interface language for translated services ('ar' or 'en'). Arabic
  /// first: services built bilingual (Car History) follow it, with RTL.
  late String language;
  bool get arabic => language == 'ar';
  late Map<String, String> homeSizes;

  /// The user's palette (light base); synced with the profile settings.
  late Palette palette;
  Timer? _paletteDebounce;
  Palette? _savedPalette;

  @override
  void dispose() {
    _paletteDebounce?.cancel();
    super.dispose();
  }

  Future<void> Function(Map<String, dynamic>)? persistSnapshot;
  Map<String, dynamic> toJson() => {
    'accent': accent.toARGB32(),
    'mode': mode.name,
    'font': font,
    'arabic_font': arabicFont,
    'avatar': avatar,
    'name': name,
    'pinned': pinned.toList()..sort(),
    'palette': palette.toJson(),
    'textScale': textScale,
    'services_list': servicesAsList,
    'home_order': homeOrder,
    'language': language,
    'home_sizes': homeSizes,
  };
  void applySnapshot(Map<String, dynamic> snapshot) {
    accent = Color((snapshot['accent'] as num?)?.toInt() ?? 0xff7360d5);
    mode = ThemeMode.values.where((m) => m.name == snapshot['mode']).firstOrNull ?? ThemeMode.system;
    // A font imported on another device may not exist here; the theme then
    // falls back to the default family until it is imported on this device.
    font = snapshot['font'] is String && (snapshot['font'] as String).isNotEmpty ? snapshot['font'] as String : fonts.first;
    final arabic = snapshot['arabic_font'];
    arabicFont = arabic is String && arabicFonts.contains(arabic) ? arabic : arabicFont;
    final picture = snapshot['avatar'];
    avatar = picture is String && picture.length < 400000 ? picture : null;
    unawaited(avatar == null ? _prefs.remove('profile.avatar') : _prefs.setString('profile.avatar', avatar!));
    // Fonts chosen on another device load, then the theme updates.
    unawaited(Future.wait([ensureFont(font), ensureFont(arabicFont)]).then((_) => notifyListeners()));
    servicesAsList = snapshot['services_list'] as bool? ?? servicesAsList;
    textScale = ((snapshot['textScale'] as num?)?.toDouble() ?? 1).clamp(.8, 1.4);
    name = snapshot['name'] as String? ?? '';
    pinned = (snapshot['pinned'] as List? ?? ['calendar', 'tasks', 'notes']).whereType<String>().toSet();
    if (snapshot['language'] case final String l when l == 'ar' || l == 'en') {
      language = l;
      unawaited(_prefs.setString('app.language', l));
    }
    if (snapshot['home_order'] is List) {
      homeOrder = (snapshot['home_order'] as List).whereType<String>().toList();
      unawaited(_prefs.setStringList('home.order', homeOrder));
    }
    if (snapshot['home_sizes'] != null) {
      homeSizes = _readSizes(snapshot['home_sizes']);
      unawaited(_prefs.setString('home.sizes', jsonEncode(homeSizes)));
    }
    if (snapshot['palette'] != null) {
      palette = Palette.fromJson(snapshot['palette']);
      unawaited(_prefs.setString('appearance.palette', jsonEncode(palette.toJson())));
    }
    notifyListeners();
  }

  Future<void> _writes = Future.value();
  Future<void> _serialize(Future<void> Function() write) {
    final next = _writes.then((_) => write());
    _writes = next.catchError((Object _) {});
    return next;
  }

  Future<void> setAccent(Color value) => _serialize(() async {
    await persistSnapshot?.call({...toJson(), 'accent': value.toARGB32()});
    await _prefs.setInt('appearance.accent', value.toARGB32());
    accent = value;
    notifyListeners();
  });

  Future<void> setMode(ThemeMode value) => _serialize(() async {
    await persistSnapshot?.call({...toJson(), 'mode': value.name});
    await _prefs.setString('appearance.mode', value.name);
    mode = value;
    notifyListeners();
  });

  Future<void> setFont(String value) => _serialize(() async {
    if (!allFonts.contains(value)) return;
    await ensureFont(value);
    await persistSnapshot?.call({...toJson(), 'font': value});
    await _prefs.setString('appearance.font', value);
    font = value;
    notifyListeners();
  });

  Future<void> setArabicFont(String value) => _serialize(() async {
    if (!arabicFonts.contains(value)) return;
    await ensureFont(value);
    await persistSnapshot?.call({...toJson(), 'arabic_font': value});
    await _prefs.setString('appearance.arabicFont', value);
    arabicFont = value;
    notifyListeners();
  });

  /// Re-lays out text after fonts finished loading.
  void refreshFonts() => notifyListeners();

  /// [value] is a base64 JPEG (null removes the picture).
  Future<void> setAvatar(String? value) => _serialize(() async {
    await persistSnapshot?.call({...toJson(), 'avatar': value});
    if (value == null) {
      await _prefs.remove('profile.avatar');
    } else {
      await _prefs.setString('profile.avatar', value);
    }
    avatar = value;
    notifyListeners();
  });

  Future<void> setServicesAsList(bool value) => _serialize(() async {
    await persistSnapshot?.call({...toJson(), 'services_list': value});
    await _prefs.setBool('services.list', value);
    servicesAsList = value;
    notifyListeners();
  });

  Future<void> setTextScale(double value) => _serialize(() async {
    final next = value.clamp(.8, 1.4).toDouble();
    await persistSnapshot?.call({...toJson(), 'textScale': next});
    await _prefs.setDouble('appearance.textScale', next);
    textScale = next;
    notifyListeners();
  });

  /// Imports a .ttf/.otf file, registers it and selects it. Returns the new
  /// family name, or null when the file is not a usable font.
  Future<String?> importFont(String fileName, Uint8List bytes) async {
    final base = fileName.replaceAll(RegExp(r'\.(ttf|otf)$', caseSensitive: false), '');
    final family = base.replaceAll(RegExp(r'[-_]+'), ' ').replaceAll(RegExp(r'[^A-Za-z0-9 ]'), '').trim();
    // Kept in preferences, so very large fonts would slow every start.
    if (family.isEmpty || bytes.lengthInBytes < 1000 || bytes.lengthInBytes > 5 * 1024 * 1024) {
      return null;
    }
    try {
      await _register(family, bytes);
    } catch (_) {
      return null;
    }
    await _prefs.setString('appearance.fontFile.$family', base64Encode(bytes));
    if (!customFonts.contains(family)) {
      customFonts = [...customFonts, family];
      await _prefs.setStringList(_customKey, customFonts);
    }
    await setFont(family);
    return family;
  }

  Future<void> removeFont(String family) async {
    customFonts = customFonts.where((f) => f != family).toList();
    await _prefs.setStringList(_customKey, customFonts);
    await _prefs.remove('appearance.fontFile.$family');
    if (font == family) {
      await setFont(fonts.first);
    } else {
      notifyListeners();
    }
  }

  Future<void> setName(String value) => _serialize(() async {
    await persistSnapshot?.call({...toJson(), 'name': value.trim()});
    await _prefs.setString('profile.name', value.trim());
    name = value.trim();
    notifyListeners();
  });

  Future<void> togglePin(String id) => _serialize(() async {
    final next = {...pinned};
    next.contains(id) ? next.remove(id) : next.add(id);
    await persistSnapshot?.call({...toJson(), 'pinned': next.toList()..sort()});
    await _prefs.setStringList('home.pinned', next.toList());
    pinned = next;
    notifyListeners();
  });

  Future<void> setLanguage(String value) => _serialize(() async {
    await persistSnapshot?.call({...toJson(), 'language': value});
    await _prefs.setString('app.language', value);
    language = value;
    notifyListeners();
  });

  Future<void> setHomeLayout({List<String>? order, Map<String, String>? sizes}) => _serialize(() async {
    final nextOrder = order ?? homeOrder;
    final nextSizes = sizes ?? homeSizes;
    await persistSnapshot?.call({...toJson(), 'home_order': nextOrder, 'home_sizes': nextSizes});
    await _prefs.setStringList('home.order', nextOrder);
    await _prefs.setString('home.sizes', jsonEncode(nextSizes));
    homeOrder = nextOrder;
    homeSizes = nextSizes;
    notifyListeners();
  });

  /// Optimistic: recolours instantly, then saves after 600 ms of quiet.
  /// A failed save rolls back to the last saved palette.
  void setPalette(Palette value) {
    final previous = _savedPalette ?? palette;
    _savedPalette ??= palette;
    palette = value;
    notifyListeners();
    _paletteDebounce?.cancel();
    _paletteDebounce = Timer(const Duration(milliseconds: 600), () {
      _serialize(() async {
        try {
          await persistSnapshot?.call(toJson());
          await _prefs.setString('appearance.palette', jsonEncode(palette.toJson()));
          _savedPalette = null;
        } catch (_) {
          palette = previous;
          _savedPalette = null;
          notifyListeners();
          rethrow;
        }
      });
    });
  }
}
