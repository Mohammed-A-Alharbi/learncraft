import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:learncraft/features/learncraft/lc_screen.dart';
import 'package:learncraft/features/learncraft/lc_controller.dart';
import 'package:learncraft/features/learncraft/lc_editor.dart';
import 'package:learncraft/features/learncraft/lc_local.dart';
import 'package:learncraft/features/learncraft/lc_local_memory.dart';
import 'package:learncraft/features/learncraft/lc_pdf_export.dart';
import 'package:learncraft/features/learncraft/lc_text.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';

import 'support/harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({'app.language': 'en'}));

  // One in-memory "PC" per test (widget tests can't wait on the disk; the
  // disk store has its own tests in learncraft_test.dart).
  setUp(() {
    final pc = LcMemoryLocal();
    LcLocal.debugOpen = () => pc;
  });
  tearDown(() => LcLocal.debugOpen = null);

  for (final (name, size, theme) in [
    ('14-inch laptop', const Size(1536, 864), ''),
    ('laptop, Dracula space', const Size(1536, 864), 'dracula'),
    ('half-screen window', const Size(900, 900), 'light'),
  ]) {
    testWidgets('Windows: every LearnCraft view on $name', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final w = await pumpApp(tester, size);
        late String trackId;
        trackId = await drive(tester, seed(w, theme: theme));
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('Machine Learning'), findsWidgets);
        expect(find.text('Your learning'), findsWidgets);

        // Notebook.
        await tapFirst(tester, find.text('Machine Learning'));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'track');
        expect(find.text('Week 1 · Linear regression'), findsWidgets);
        expect(find.text('Why does scaling help?'), findsWidgets);

        // Page with every block type.
        await tapFirst(tester, find.text('Gradient descent'));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'page');
        expect(find.byType(LcEditor), findsOneWidget);
        expect(find.textContaining('Linked here'), findsOneWidget);
        expect(find.byTooltip('Questions'), findsWidgets);

        // Arabic page renders right to left.
        await tapFirst(tester, find.text('الانحدار التدريجي'));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'ar page');
        final editor = tester.element(find.byType(LcEditor));
        expect(Directionality.of(editor), TextDirection.rtl);

        final lcCtx = tester.element(find.byType(LcEditor));
        final lc = lcCtx.read<LcController>();
        expect(lc.local, isNotNull);
        expect(w.lcTrack(trackId), isNotNull);

        // Every other view.
        final wide = size.width >= 1100;
        // Sidebar rows scrolled out of view still count: tapFirst scrolls to them.
        Finder nav(String sidebar, String pill) => wide ? find.text(sidebar, skipOffstage: false) : find.byTooltip(pill);
        for (final (sidebar, pill) in [
          ('Open questions', 'Open questions'),
          ('Graph', 'Graph'),
          ('Progress', 'Progress'),
          ('Plugins', 'Plugins'),
          ('AI Companion', 'AI Companion'),
          ('Settings & backup', 'Settings & backup'),
          ('Library', 'Library'),
        ]) {
          final tip = sidebar;
          await tapFirst(tester, nav(sidebar, pill));
          await settle(tester);
          expect(tester.takeException(), isNull, reason: tip);
        }

        // Quick switcher.
        await tester.tap(find.byTooltip('Find (Ctrl+K)'));
        await settle(tester);
        await tester.enterText(find.byType(TextField).last, 'gradient');
        await settle(tester);
        expect(find.text('Gradient descent'), findsWidgets);
        await tester.tapAt(const Offset(5, 5));
        await settle(tester);

        // Leave for the vault chooser: the controller is disposed, nothing
        // keeps running.
        await tester.runAsync(() async => LcScreen.onSwitchVault?.call());
        await settle(tester);
        expect(find.text('Create a new vault'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  for (final (name, size) in [('Pixel 7', const Size(412, 915)), ('smallest phone', const Size(360, 640))]) {
    testWidgets('Phone: LearnCraft on $name', (tester) async {
      final w = await pumpApp(tester, size);
      await drive(tester, seed(w, theme: 'dark'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Read only here'), findsNothing);
      await tapFirst(tester, find.text('Machine Learning'));
      await settle(tester);
      expect(tester.takeException(), isNull, reason: 'track');
      await tapFirst(tester, find.text('Gradient descent'));
      await settle(tester);
      expect(tester.takeException(), isNull, reason: 'page');
      expect(find.textContaining('Move against the'), findsWidgets, reason: 'phones show page content from the vault');
      for (final tip in ['Open questions', 'Graph', 'Progress', 'Plugins', 'Settings & backup']) {
        final pill = find.byTooltip(tip);
        expect(pill, findsWidgets, reason: 'nav $tip');
        await tester.ensureVisible(pill.first);
        await tester.pumpAndSettle();
        await tester.tap(pill.first);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: tip);
      }
    });
  }

  testWidgets('Space exports to PDF with math, code and an Arabic page', (tester) async {
    final w = await pumpApp(tester, const Size(1536, 864));
    final trackId = await drive(tester, seed(w));
    final lc = LcController(w, authoring: true);
    await drive(tester, lc.open());
    final bytes = await tester.runAsync(() => lcNotebookPdf(lc, w.lcTrack(trackId)!, t: const LcText(false)));
    expect(bytes, isNotNull);
    expect(String.fromCharCodes(bytes!.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(5000));
    lc.dispose();
    // Close the app so LearnCraft's timers stop with it.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
