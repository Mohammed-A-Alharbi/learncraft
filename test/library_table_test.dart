import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/features/learncraft/lc_library_table.dart';
import 'package:learncraft/features/learncraft/lc_local.dart';
import 'package:learncraft/features/learncraft/lc_local_memory.dart';
import 'package:learncraft/features/learncraft/lc_sidebar.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';
import 'package:learncraft/features/learncraft/lc_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/harness.dart';

Finder inSidebar(String text) => find.descendant(of: find.byType(LcSidebar), matching: find.text(text));
Finder inTable(String text) => find.descendant(of: find.byType(LcLibraryTable), matching: find.text(text));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'app.language': 'en'});
    final pc = LcMemoryLocal();
    LcLocal.debugOpen = () => pc;
  });
  tearDown(() => LcLocal.debugOpen = null);

  void desktop(String name, Future<void> Function(WidgetTester) body) => testWidgets(name, (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  desktop('Library table lists spaces and pages; columns move and resize', (tester) async {
    final w = await pumpApp(tester, const Size(1440, 900));
    await drive(tester, seed(w));
    await settle(tester);
    await tester.tap(find.byTooltip('Table'));
    await settle(tester);
    expect(find.byType(LcLibraryTable), findsOneWidget);
    expect(inTable('Machine Learning'), findsWidgets);
    expect(inTable('Gradient descent'), findsOneWidget);
    expect(inTable('Space'), findsWidgets, reason: 'the Type column says space or page');
    expect(inTable('Page'), findsWidgets);

    // Only pages.
    await tester.tap(find.textContaining('Pages ·'));
    await settle(tester);
    expect(inTable('Gradient descent'), findsOneWidget);
    expect(find.byKey(ValueKey('row-${w.lcTracks.first.id}')), findsNothing);

    // Drag the Type header before Name.
    final prefs = LcLibraryTablePrefs(w);
    final g = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('col-type'))));
    await g.moveBy(const Offset(-20, 0));
    await tester.pump();
    await g.moveTo(tester.getCenter(find.byKey(const ValueKey('col-name'))));
    await tester.pump();
    await g.up();
    await settle(tester);
    expect(prefs.columns!.first.startsWith('type:'), isTrue, reason: '${prefs.columns}');

    // Drag the Name column's edge to make it wider.
    final before = double.parse(prefs.columns!.firstWhere((c) => c.startsWith('name:')).split(':').last);
    await tester.drag(find.byKey(const ValueKey('col-edge-name')), const Offset(80, 0));
    await settle(tester);
    final after = double.parse(prefs.columns!.firstWhere((c) => c.startsWith('name:')).split(':').last);
    expect(after, greaterThan(before + 40));
  });

  desktop('sidebar places reorder by dragging and hide from their menu', (tester) async {
    final w = await pumpApp(tester, const Size(1440, 900));
    await drive(tester, seed(w));
    await settle(tester);
    final g = await tester.startGesture(tester.getCenter(inSidebar('Graph')), kind: PointerDeviceKind.mouse);
    await g.moveBy(const Offset(0, -20));
    await tester.pump();
    await g.moveBy(const Offset(0, -4));
    await tester.pump();
    await g.moveTo(tester.getCenter(inSidebar('Library')));
    await tester.pump();
    await g.moveBy(const Offset(1, 0));
    await tester.pump();
    await g.up();
    await settle(tester);
    expect(LcSidePrefs(w).order.first, 'graph');
    expect(tester.getCenter(inSidebar('Graph')).dy, lessThan(tester.getCenter(inSidebar('Library')).dy));

    await tester.tap(inSidebar('Progress'), buttons: kSecondaryButton);
    await settle(tester);
    await tester.tap(find.text('Hide from the sidebar'));
    await settle(tester);
    expect(inSidebar('Progress'), findsNothing);
    expect(LcSidePrefs(w).hidden, contains('stats'));
  });

  test('a theme from JSON: checked for contrast, ids and colours', () {
    const good = '{"id":"ocean","name":"Ocean","dark":false,"background":"#F4F7FA","surface":"#FFFFFF","text":"#0D1B2A","muted":"#46525E","line":"#D9E1E8","field":"#E8EEF3","accent":"#1F6FB2"}';
    final (theme, problems) = lcParseTheme(good);
    expect(problems, isEmpty);
    expect(theme!.palette!.ink, const Color(0xFF0D1B2A));

    final (_, faint) = lcParseTheme(good.replaceFirst('#0D1B2A', '#9AA5B1'));
    expect(faint, isNotEmpty);
    expect(faint.first, contains('"text" on'));
    expect(lcParseTheme(good.replaceFirst('"ocean"', '"dark"')).$2.first, contains('built-in'));
    expect(lcParseTheme('{"id": "x"').$2.single, contains('not valid JSON'));

    lcSetCustomThemes([good]);
    expect(lcThemeById('ocean').name, 'Ocean');
    expect(lcThemeById('midnight').id, 'dark', reason: 'old theme ids map to the new four');
    lcSetCustomThemes(const []);
  });
}
