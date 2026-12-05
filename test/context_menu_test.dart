import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/features/learncraft/lc_local.dart';
import 'package:learncraft/features/learncraft/lc_local_memory.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/harness.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'app.language': 'en'});
    final pc = LcMemoryLocal();
    LcLocal.debugOpen = () => pc;
  });
  tearDown(() => LcLocal.debugOpen = null);

  testWidgets('Right-click on a page opens its menu at the pointer; rename works', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final w = await pumpApp(tester, const Size(1440, 900));
      await drive(tester, seed(w));
      await settle(tester);
      await tapFirst(tester, find.text('Machine Learning'));
      await settle(tester);
      final row = find.text('Gradient descent').last;
      await tester.tap(row, buttons: kSecondaryButton);
      await settle(tester);
      expect(find.text('Rename…'), findsOneWidget);
      expect(find.text('Delete page…'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing, reason: 'a mouse gets the compact menu');
      await tester.tap(find.text('Rename…'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Gradient descent, explained');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      await drive(tester, Future<void>.delayed(const Duration(milliseconds: 300)));
      expect(w.lcPages.any((p) => p.title == 'Gradient descent, explained'), isTrue);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Long press on a space on a phone opens the menu as a sheet', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final w = await pumpApp(tester, const Size(412, 915));
      await drive(tester, seed(w));
      await settle(tester);
      await tester.longPress(find.text('Machine Learning').first);
      await settle(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('Edit space…'), findsOneWidget);
      expect(find.text('Delete space…'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Shift+F10 opens the menu of the focused page', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final w = await pumpApp(tester, const Size(1440, 900));
      await drive(tester, seed(w));
      await settle(tester);
      await tapFirst(tester, find.text('Machine Learning'));
      await settle(tester);
      // Focus the page row the way Tab would, then ask for its menu.
      final focus = Focus.of(tester.element(find.text('Gradient descent').last));
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await settle(tester);
      expect(find.text('Pin to sidebar'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
