import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:learncraft/features/learncraft/lc_controller.dart';
import 'package:learncraft/features/learncraft/lc_local.dart';
import 'package:learncraft/features/learncraft/lc_local_memory.dart';
import 'package:learncraft/features/learncraft/lc_sidebar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/harness.dart';

Finder inSidebar(String text) => find.descendant(of: find.byType(LcSidebar), matching: find.text(text));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'app.language': 'en'});
    final pc = LcMemoryLocal();
    LcLocal.debugOpen = () => pc;
  });
  tearDown(() => LcLocal.debugOpen = null);

  testWidgets('spaces, modules and folders expand and collapse; Collapse all folds them all', (tester) async {
    final w = await pumpApp(tester, const Size(1440, 900));
    final track = await drive(tester, seed(w));
    await settle(tester);
    final lc = tester.element(find.byType(LcSidebar)).read<LcController>();
    final other = await drive(tester, lc.createTrack(name: 'Second course'));
    await settle(tester);

    // Opening a space unfolds it.
    await tapFirst(tester, inSidebar('Machine Learning'));
    await settle(tester);
    expect(inSidebar('Week 1 · Linear regression'), findsOneWidget);

    // A module unfolds to its pages, and folds again.
    await tester.tap(inSidebar('Week 1 · Linear regression'));
    await settle(tester);
    expect(inSidebar('Gradient descent'), findsOneWidget);
    await tester.tap(inSidebar('Week 1 · Linear regression'));
    await settle(tester);
    expect(inSidebar('Gradient descent'), findsNothing);

    // The space's arrow folds it without leaving it.
    await tester.tap(find.byKey(ValueKey('twisty-t:$track')));
    await settle(tester);
    expect(inSidebar('Week 1 · Linear regression'), findsNothing);
    await tester.tap(find.byKey(ValueKey('twisty-t:$track')));
    await settle(tester);
    expect(inSidebar('Week 1 · Linear regression'), findsOneWidget);

    // Another space unfolds from its arrow, without opening it.
    await tester.tap(find.byKey(ValueKey('twisty-t:${other.id}')));
    await settle(tester);
    expect(inSidebar('No pages yet'), findsOneWidget);
    expect(inSidebar('Week 1 · Linear regression'), findsOneWidget, reason: 'both stay unfolded');

    // Collapse all.
    await tester.tap(find.byKey(const ValueKey('side-collapse-all')));
    await settle(tester);
    expect(inSidebar('Week 1 · Linear regression'), findsNothing);
    expect(inSidebar('No pages yet'), findsNothing);
    expect(inSidebar('Machine Learning'), findsOneWidget, reason: 'the spaces themselves stay listed');

    expect(LcSidePrefs(w).open, isEmpty, reason: 'folds are remembered');
  });
}
