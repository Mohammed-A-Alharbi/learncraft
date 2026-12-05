import 'package:flutter/material.dart';

import 'palette.dart';

/// Non-colour design constants (docs/DESIGN.md §4, §7). Stay on these scales.
abstract final class K {
  // Radii.
  // Small, quiet corners: the content is the interface.
  static const rCard = 10.0, rTile = 8.0, rChip = 6.0;
  static const rInput = 8.0, rButton = 8.0, rSheet = 14.0;

  // Spacing scale: 6, 12, 14, 18, 22, 26, 32, 40.
  static const s6 = 6.0, s12 = 12.0, s14 = 14.0, s18 = 18.0;
  static const s22 = 22.0, s26 = 26.0, s32 = 32.0, s40 = 40.0;

  // Navigation.
  static const nav = 82.0, navEdge = 16.0, navSpace = 124.0;

  // Max content widths.
  static const formWidth = 420.0, pageWidth = 640.0, dashWidth = 1200.0;

  // Motion.
  static const press = Duration(milliseconds: 120);
  static const state = Duration(milliseconds: 280);
  static const screen = Duration(milliseconds: 450);
  static const ease = Curves.easeOutCubic;

  /// Accent fill. Flat on purpose: one solid colour reads calmer than a
  /// gradient (the pair's strong shade).
  static LinearGradient grad(List<Color> g) => LinearGradient(colors: [g[1], g[1]]);

  /// Cards sit on a hairline border, not a shadow (see [hairline]).
  static List<BoxShadow> shadow(Palette p) => const [];

  /// Accent surfaces carry no glow.
  static List<BoxShadow> glow(List<Color> g) => const [];

  /// The 1 px border that separates surfaces.
  static Border hairline(Palette p) => Border.all(color: p.line);
}

/// Breakpoints by available width (docs/DESIGN.md §3.1).
enum Bp { compact, medium, expanded }

extension ResponsiveX on BuildContext {
  Bp get bp {
    final w = MediaQuery.sizeOf(this).width;
    if (w >= 1024) return Bp.expanded;
    if (w >= 600) return Bp.medium;
    return Bp.compact;
  }

  bool get sideNav => bp == Bp.expanded || MediaQuery.sizeOf(this).height < 500;

  /// True when the phone's navigation is the edge tab instead of the bottom
  /// bar (nothing sits at the bottom of the screen then).
  bool get edgeNav => EdgeNavScope.of(this);

  /// Room to leave under content for the navigation.
  double get navBottomSpace => sideNav || edgeNav ? K.s22 : K.navSpace;

  T pick<T>({required T compact, T? medium, T? expanded}) => switch (bp) {
    Bp.compact => compact,
    Bp.medium => medium ?? compact,
    Bp.expanded => expanded ?? medium ?? compact,
  };

  /// Space between the screen edges and content, left and right.
  double get gutter => pick(compact: 12.0, medium: 20.0, expanded: 28.0);

  /// Space above page content (kept roomier than the sides).
  double get topGutter => pick(compact: 22.0, medium: 32.0, expanded: 40.0);

  bool get reduceMotion => MediaQuery.disableAnimationsOf(this);
}

/// Material theme derived from the palette so stock widgets stay on-system.
ThemeData buildTheme(Palette p, String font, {String? arabicFont}) {
  final scheme = ColorScheme(
    brightness: p.brightness,
    primary: p.ink,
    onPrimary: p.onInk,
    secondary: p.g2[1],
    onSecondary: Palette.on(p.g2[1]),
    tertiary: p.g4[1],
    onTertiary: Palette.on(p.g4[1]),
    error: p.g1[1],
    onError: Palette.on(p.g1[1]),
    surface: p.surface,
    onSurface: p.ink,
    onSurfaceVariant: p.mute,
    outline: p.line,
    outlineVariant: p.line,
    surfaceContainerLowest: p.surface,
    surfaceContainerLow: p.field,
    surfaceContainer: p.field,
    surfaceContainerHigh: p.field,
    surfaceContainerHighest: p.line,
    primaryContainer: p.g2[0],
    onPrimaryContainer: p.ink,
    secondaryContainer: p.field,
    onSecondaryContainer: p.ink,
  );
  final radius = BorderRadius.circular(K.rInput);
  final base = ThemeData(
    useMaterial3: true,
    brightness: p.brightness,
    colorScheme: scheme,
    fontFamily: font,
    // Arabic letters use the chosen Arabic font, whatever the main font.
    fontFamilyFallback: [?arabicFont],
  );
  return base.copyWith(
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.bg,
    splashFactory: NoSplash.splashFactory,
    hoverColor: p.ink.withAlpha(p.isDark ? 18 : 10),
    highlightColor: p.ink.withAlpha(p.isDark ? 26 : 14),
    textTheme: base.textTheme.apply(bodyColor: p.ink, displayColor: p.ink),
    iconTheme: IconThemeData(color: p.ink, size: 22),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(7),
      radius: const Radius.circular(4),
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.dragged) || s.contains(WidgetState.hovered) ? p.mute : p.mute.withValues(alpha: .45)),
    ),
    // Selected text: a clear accent wash that keeps the text readable.
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: p.ink,
      selectionColor: p.g2[1].withValues(alpha: p.isDark ? .50 : .32),
      selectionHandleColor: p.g2[1],
    ),
    dividerTheme: DividerThemeData(color: p.line, space: 1, thickness: 1),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(K.rCard),
        side: BorderSide(color: p.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.field,
      hintStyle: TextStyle(color: p.mute, fontSize: 14),
      labelStyle: TextStyle(color: p.mute),
      floatingLabelStyle: TextStyle(color: p.ink, fontWeight: FontWeight.w600),
      prefixIconColor: p.mute,
      suffixIconColor: p.mute,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.ink.withAlpha(90), width: 1.2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.g1[1], width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.g1[1], width: 1.2),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.g2[1], linearTrackColor: p.line, linearMinHeight: 4, borderRadius: BorderRadius.circular(4)),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.onInk : p.mute),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.ink : p.field),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      modalBackgroundColor: p.surface,
      showDragHandle: true,
      dragHandleColor: p.line,
      elevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(K.rSheet))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(K.rSheet),
        side: BorderSide(color: p.line),
      ),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: p.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(K.rSheet)),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: p.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(K.rSheet)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.surface,
      elevation: 6,
      shadowColor: Colors.black.withAlpha(p.isDark ? 120 : 40),
      menuPadding: const EdgeInsets.symmetric(vertical: 4),
      textStyle: TextStyle(fontFamily: font, fontFamilyFallback: [?arabicFont], color: p.ink, fontSize: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(K.rInput),
        side: BorderSide(color: p.line),
      ),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(p.surface),
        elevation: const WidgetStatePropertyAll(6),
        shadowColor: WidgetStatePropertyAll(Colors.black.withAlpha(p.isDark ? 120 : 40)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 4)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(K.rInput),
            side: BorderSide(color: p.line),
          ),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.ink,
        foregroundColor: p.onInk,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(K.rButton)),
        textStyle: TextStyle(fontFamily: font, fontFamilyFallback: [?arabicFont], fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(K.rButton)),
        textStyle: TextStyle(fontFamily: font, fontFamilyFallback: [?arabicFont], fontWeight: FontWeight.w500, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.ink,
        side: BorderSide(color: p.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(K.rButton)),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: p.mute,
      textColor: p.ink,
      dense: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(K.rTile)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: p.ink, borderRadius: BorderRadius.circular(6)),
      waitDuration: const Duration(milliseconds: 500),
      textStyle: TextStyle(color: p.onInk, fontSize: 12),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.field,
      selectedColor: p.ink,
      // Selected chips are filled with ink, so their label flips colour.
      labelStyle: TextStyle(color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? p.onInk : p.ink)),
      secondaryLabelStyle: TextStyle(color: p.onInk),
      checkmarkColor: p.onInk,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(K.rChip)),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: _SoftTransition(),
        TargetPlatform.iOS: _SoftTransition(),
        TargetPlatform.windows: _SoftTransition(),
        TargetPlatform.macOS: _SoftTransition(),
        TargetPlatform.linux: _SoftTransition(),
        TargetPlatform.fuchsia: _SoftTransition(),
      },
    ),
  );
}

/// Screen change: fade + 2% slide (docs/DESIGN.md §7).
class _SoftTransition extends PageTransitionsBuilder {
  const _SoftTransition();
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final curved = CurvedAnimation(parent: animation, curve: K.ease);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, .02), end: Offset.zero).animate(curved),
        child: child,
      ),
    );
  }
}

/// Tells screens below the app shell that navigation is the edge tab.
class EdgeNavScope extends InheritedWidget {
  const EdgeNavScope({super.key, required this.edge, required super.child});
  final bool edge;
  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<EdgeNavScope>()?.edge ?? false;
  @override
  bool updateShouldNotify(EdgeNavScope old) => old.edge != edge;
}
