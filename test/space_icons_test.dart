import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/features/learncraft/lc_local.dart';
import 'package:learncraft/features/learncraft/lc_local_memory.dart';
import 'package:learncraft/features/learncraft/lc_models.dart';
import 'package:learncraft/features/learncraft/lc_sidebar.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';
import 'package:learncraft/ui/icons/space_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the library is large and every icon has a name, glyph and search words', () async {
    await SpaceIcons.load();
    expect(SpaceIcons.all.length, greaterThan(1500));
    expect(SpaceIcons.all.map((i) => i.name).toSet().length, SpaceIcons.all.length, reason: 'names are unique');
    expect(SpaceIcons.all.where((i) => i.tags.isEmpty).length, lessThan(5), reason: 'nearly all have search words');
    expect(SpaceIcons.byName('sigma')?.label, 'Sigma');
  });

  test('search finds icons by topic, best matches first', () async {
    await SpaceIcons.load();
    List<String> top(String q, [int n = 120]) => SpaceIcons.search(q).take(n).map((i) => i.name).toList();
    expect(top('math'), containsAll(['sigma', 'divide', 'infinity']));
    expect(top('curve'), containsAll(['spline', 'chart-bell-curve']));
    expect(top('music'), containsAll(['eighth-notes', 'guitar']));
    expect(top('heart').first, 'heart', reason: 'the exact name wins');
    expect(top('book open'), contains('book-open'), reason: 'every word must match');
    expect(SpaceIcons.search('qqqzzz'), isEmpty);
    expect(SpaceIcons.search('').length, SpaceIcons.all.length);
  });

  test('a space keeps its icon through save and load', () {
    const t = LcTrack(id: 't', name: 'Calculus', icon: 'sigma');
    expect(LcTrack.fromJson(t.toJson()).icon, 'sigma');
    expect(LcTrack.fromJson(const LcTrack(id: 't', name: 'x').toJson()).icon, '');
  });

  group('in the app', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({'app.language': 'en'});
      final pc = LcMemoryLocal();
      LcLocal.debugOpen = () => pc;
    });
    tearDown(() => LcLocal.debugOpen = null);

    testWidgets('choose an icon from the space menu: search, pick, and it shows in the sidebar', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final w = await pumpApp(tester, const Size(1440, 900));
        final track = await drive(tester, seed(w));
        await tester.runAsync(SpaceIcons.load);
        await settle(tester);
        final row = find.descendant(of: find.byType(LcSidebar), matching: find.text('Machine Learning'));
        await tester.tap(row, buttons: 2); // right-click
        await settle(tester);
        await tester.tap(find.text('Change icon…'));
        await settle(tester);
        // The picker reads the library file (real I/O) before it opens.
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await settle(tester);
        expect(find.text('Space icon'), findsOneWidget);
        await tester.enterText(find.byType(TextField).last, 'curve');
        await settle(tester);
        final sigma = SpaceIcons.byName('chart-bell-curve')!;
        await tester.tap(find.text(String.fromCharCode(sigma.code)).first);
        await settle(tester);
        await drive(tester, Future<void>.delayed(const Duration(milliseconds: 300)));
        expect(w.lcTrack(track)!.icon, 'chart-bell-curve');
        expect(find.descendant(of: find.byType(LcSidebar), matching: find.text(String.fromCharCode(sigma.code))), findsWidgets);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
