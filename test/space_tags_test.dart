import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:learncraft/core/workspace_controller.dart';
import 'package:learncraft/features/learncraft/lc_controller.dart';
import 'package:learncraft/features/learncraft/lc_local.dart';
import 'package:learncraft/features/learncraft/lc_local_memory.dart';
import 'package:learncraft/features/learncraft/lc_models.dart';
import 'package:learncraft/features/learncraft/lc_sidebar.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sidebar_drag_test.dart' show dragOnto, inSidebar;
import 'support/harness.dart';

void main() {
  test('tags are cleaned and kept through save and load', () {
    expect(lcCleanTags([' Work ', '#exams', 'work', '', '##', 'Languages']), ['Work', 'exams', 'Languages']);
    const t = LcTrack(id: 't', name: 'x', tags: ['Work', 'Exams']);
    final back = LcTrack.fromJson(t.toJson());
    expect(back.tags, ['Work', 'Exams']);
    expect(back.hasTag('work'), isTrue);
    expect(LcTrack.fromJson(const LcTrack(id: 'u', name: 'y').toJson()).tags, isEmpty);
  });

  group('in the app', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({'app.language': 'en'});
      final pc = LcMemoryLocal();
      LcLocal.debugOpen = () => pc;
    });
    tearDown(() => LcLocal.debugOpen = null);

    Future<(WorkspaceController, LcController)> open(WidgetTester tester) async {
      final w = await pumpApp(tester, const Size(1440, 1100));
      final lc = tester.element(find.byType(LcSidebar)).read<LcController>();
      await drive(tester, () async {
        for (final n in ['Algebra', 'Biology', 'Chemistry']) {
          await lc.createTrack(name: n);
        }
      }());
      await settle(tester);
      return (w, lc);
    }

    LcTrack named(LcController lc, String n) => lc.workspace.lcTracks.firstWhere((t) => t.name == n);

    void desktop(String name, Future<void> Function(WidgetTester) body) => testWidgets(name, (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    Future<void> wait(WidgetTester tester) async {
      await settle(tester);
      await drive(tester, Future<void>.delayed(const Duration(milliseconds: 200)));
      await settle(tester);
    }

    desktop('tags added, renamed (merging) and deleted across spaces', (tester) async {
      final (w, lc) = await open(tester);
      await drive(tester, lc.setTagSpaces('Sciences', {named(lc, 'Biology').id, named(lc, 'Chemistry').id}));
      await drive(tester, lc.setTagSpaces('Maths', {named(lc, 'Algebra').id, named(lc, 'Chemistry').id}));
      expect(w.lcSpaceTags, ['Maths', 'Sciences']);
      expect(w.tags, containsAll(['Maths', 'Sciences']), reason: 'space tags join the app-wide tag list');

      await drive(tester, lc.renameSpaceTag('maths', 'Sciences'));
      expect(w.lcSpaceTags, ['Sciences']);
      expect(named(lc, 'Chemistry').tags, ['Sciences'], reason: 'merged, not doubled');
      expect(named(lc, 'Algebra').tags, ['Sciences']);

      await drive(tester, lc.setTagSpaces('Sciences', {named(lc, 'Biology').id}));
      expect([for (final t in w.lcTracks) t.tags.length], [0, 1, 0]);
      await drive(tester, lc.deleteSpaceTag('Sciences'));
      expect(w.lcSpaceTags, isEmpty);
    });

    desktop('the sidebar lists spaces by tag below the status groups', (tester) async {
      final (_, lc) = await open(tester);
      expect(inSidebar('TAGS'), findsOneWidget);
      expect(inSidebar('Tag spaces to group them here.'), findsOneWidget);
      await drive(tester, lc.setTagSpaces('Work', {named(lc, 'Algebra').id}));
      await settle(tester);
      expect(inSidebar('Work · 1'), findsOneWidget);
      expect(inSidebar('No tag · 2'), findsOneWidget);

      // Folded at first; open shows the space (twice now: Active and Work).
      expect(inSidebar('Algebra'), findsOneWidget);
      await tester.tap(inSidebar('Work · 1'));
      await settle(tester);
      expect(inSidebar('Algebra'), findsNWidgets(2));

      // Drop a space on a tag to tag it.
      await dragOnto(tester, inSidebar('Biology').first, () => inSidebar('Work · 1'));
      expect(named(lc, 'Biology').tags, ['Work']);
      expect(inSidebar('Work · 2'), findsOneWidget);
    });

    desktop('right-click a tag to rename or delete it', (tester) async {
      final (_, lc) = await open(tester);
      await drive(tester, lc.setTagSpaces('Work', {named(lc, 'Algebra').id, named(lc, 'Biology').id}));
      await settle(tester);

      await tester.tap(inSidebar('Work · 2'), buttons: kSecondaryButton);
      await settle(tester);
      await tester.tap(find.text('Rename tag…'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Job');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await wait(tester);
      expect(named(lc, 'Biology').tags, ['Job']);
      expect(inSidebar('Job · 2'), findsOneWidget);

      await tester.tap(inSidebar('Job · 2'), buttons: kSecondaryButton);
      await settle(tester);
      await tester.tap(find.text('Delete tag'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete').hitTestable().evaluate().isEmpty ? find.text('Delete').last : find.widgetWithText(FilledButton, 'Delete'));
      await wait(tester);
      expect(lc.workspace.lcSpaceTags, isEmpty);
      expect(lc.workspace.lcTracks, hasLength(3), reason: 'spaces stay');
    });

    desktop('New tag picks its spaces; the space menu edits one space\'s tags', (tester) async {
      final (_, lc) = await open(tester);
      await tester.tap(find.byKey(const ValueKey('side-new-tag')));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Exams');
      await tester.tap(find.byKey(ValueKey('tag-space-${named(lc, 'Chemistry').id}')));
      await settle(tester);
      await tester.tap(find.text('Save'));
      await wait(tester);
      expect(named(lc, 'Chemistry').tags, ['Exams']);
      expect(named(lc, 'Algebra').tags, isEmpty);

      await tester.tap(inSidebar('Algebra'), buttons: kSecondaryButton);
      await settle(tester);
      await tester.tap(find.text('Add tags…'));
      await settle(tester);
      await tester.tap(find.text('Add tags'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Exams');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await wait(tester);
      expect(named(lc, 'Algebra').tags, ['Exams']);
    });

    desktop('the space editor sets tags when creating a space', (tester) async {
      final (_, lc) = await open(tester);
      await tester.tap(find.byKey(const ValueKey('side-add')));
      await settle(tester);
      await tester.tap(find.text('New space').last);
      await settle(tester);
      await tester.enterText(find.byType(TextField).first, 'Spanish');
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('space-tags')), matching: find.text('Add tags')));
      await settle(tester);
      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('space-tags')), matching: find.byType(TextField)), 'Languages');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(find.text('#Languages'), findsOneWidget, reason: 'Enter adds the tag; it does not save the sheet');
      await tester.ensureVisible(find.text('Save'));
      await settle(tester);
      await tester.tap(find.text('Save'));
      await wait(tester);
      expect(named(lc, 'Spanish').tags, ['Languages']);
    });
  });
}
