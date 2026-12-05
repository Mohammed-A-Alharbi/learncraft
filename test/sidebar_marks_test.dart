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

/// Space names and mark labels of the Active group, top to bottom.
List<String> activeOrder(LcController lc) => [
  for (final x in lc.sideItems)
    if (x is LcTrack && x.status == LcTrackStatus.active) x.name else if (x is LcSideMark && x.status == LcTrackStatus.active) x.kind == LcMarkKind.line ? '---' : '# ${x.title}',
];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'app.language': 'en'});
    final pc = LcMemoryLocal();
    LcLocal.debugOpen = () => pc;
  });
  tearDown(() => LcLocal.debugOpen = null);

  Future<(WorkspaceController, LcController)> open(WidgetTester tester) async {
    final w = await pumpApp(tester, const Size(1440, 900));
    final lc = tester.element(find.byType(LcSidebar)).read<LcController>();
    await drive(tester, () async {
      for (final n in ['Algebra', 'Biology', 'Chemistry']) {
        await lc.createTrack(name: n);
      }
    }());
    await settle(tester);
    return (w, lc);
  }

  void desktop(String name, Future<void> Function(WidgetTester) body) => testWidgets(name, (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('a mark keeps its kind, title, status and order through save and load', () {
    final m = LcSideMark(id: 'm', kind: LcMarkKind.heading, title: 'Work', status: LcTrackStatus.paused, order: 4, created: DateTime(2026));
    final back = LcSideMark.fromJson(m.toJson());
    expect((back.kind, back.title, back.status, back.order, back.created), (LcMarkKind.heading, 'Work', LcTrackStatus.paused, 4, DateTime(2026)));
    expect(LcSideMark.fromJson({'id': 'x', 'kind': 'nonsense'}).kind, LcMarkKind.heading);
  });

  desktop('headings and dividers sit among spaces; spaces and marks move up and down', (tester) async {
    final (_, lc) = await open(tester);
    final biology = lc.workspace.lcTracks.firstWhere((t) => t.name == 'Biology');
    await drive(tester, () async {
      await lc.addMark(LcMarkKind.heading, title: 'Sciences', before: biology);
      await lc.addMark(LcMarkKind.line);
    }());
    await settle(tester);
    expect(activeOrder(lc), ['Algebra', '# Sciences', 'Biology', 'Chemistry', '---']);
    expect(inSidebar('SCIENCES'), findsOneWidget, reason: 'headings show in small capitals');

    await drive(tester, lc.nudgeSide(lc.workspace.lcTracks.firstWhere((t) => t.name == 'Chemistry'), -1));
    expect(activeOrder(lc), ['Algebra', '# Sciences', 'Chemistry', 'Biology', '---']);
    await drive(tester, lc.nudgeSide(lc.workspace.lcTracks.firstWhere((t) => t.name == 'Algebra'), 1));
    expect(activeOrder(lc), ['# Sciences', 'Algebra', 'Chemistry', 'Biology', '---']);
    await drive(tester, lc.nudgeSide(lc.workspace.lcMarks.firstWhere((m) => m.kind == LcMarkKind.line), -1));
    expect(activeOrder(lc), ['# Sciences', 'Algebra', 'Chemistry', '---', 'Biology']);
    // Already first: nothing moves.
    await drive(tester, lc.nudgeSide(lc.workspace.lcMarks.firstWhere((m) => m.kind == LcMarkKind.heading), -1));
    expect(activeOrder(lc), ['# Sciences', 'Algebra', 'Chemistry', '---', 'Biology']);
  });

  desktop('dragging a space onto another reorders, and switches the sort to your order', (tester) async {
    final (w, lc) = await open(tester);
    LcSidePrefs(w).sort = 'name';
    await drive(tester, lc.addMark(LcMarkKind.heading, title: 'Later'));
    await settle(tester);
    expect(inSidebar('LATER'), findsNothing, reason: 'marks only show in your own order');

    await dragOnto(tester, inSidebar('Chemistry'), () => inSidebar('Algebra'));
    expect(LcSidePrefs(w).sort, 'manual');
    expect(activeOrder(lc), ['Chemistry', 'Algebra', 'Biology', '# Later']);

    // A space dropped on a heading goes just above it; a heading dropped on a space too.
    await dragOnto(tester, inSidebar('Algebra'), () => inSidebar('LATER'));
    expect(activeOrder(lc), ['Chemistry', 'Biology', 'Algebra', '# Later']);
    await dragOnto(tester, inSidebar('LATER'), () => inSidebar('Biology'));
    expect(activeOrder(lc), ['Chemistry', '# Later', 'Biology', 'Algebra']);
  });

  desktop('the + menu adds a heading; right-click renames and deletes it', (tester) async {
    final (_, lc) = await open(tester);
    await tester.tap(find.byKey(const ValueKey('side-add')));
    await settle(tester);
    await tester.tap(find.text('Heading').last);
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'Languages');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    await drive(tester, Future<void>.delayed(const Duration(milliseconds: 200)));
    expect(activeOrder(lc).last, '# Languages');
    expect(inSidebar('LANGUAGES'), findsOneWidget);

    await tester.tap(inSidebar('LANGUAGES'), buttons: kSecondaryButton);
    await settle(tester);
    await tester.tap(find.text('Rename…'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'Words');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    await drive(tester, Future<void>.delayed(const Duration(milliseconds: 200)));
    expect(inSidebar('WORDS'), findsOneWidget);

    await tester.tap(inSidebar('WORDS'), buttons: kSecondaryButton);
    await settle(tester);
    await tester.tap(find.text('Delete heading'));
    await settle(tester);
    await drive(tester, Future<void>.delayed(const Duration(milliseconds: 200)));
    expect(lc.workspace.lcMarks, isEmpty);
    expect(inSidebar('WORDS'), findsNothing);
  });

  desktop('a space menu moves it up and adds a divider above it', (tester) async {
    final (_, lc) = await open(tester);
    await tester.tap(inSidebar('Biology'), buttons: kSecondaryButton);
    await settle(tester);
    await tester.tap(find.text('Move up'));
    await settle(tester);
    await drive(tester, Future<void>.delayed(const Duration(milliseconds: 200)));
    expect(activeOrder(lc), ['Biology', 'Algebra', 'Chemistry']);

    await tester.tap(inSidebar('Chemistry'), buttons: kSecondaryButton);
    await settle(tester);
    await tester.tap(find.text('Add a divider above'));
    await settle(tester);
    await drive(tester, Future<void>.delayed(const Duration(milliseconds: 200)));
    expect(activeOrder(lc), ['Biology', 'Algebra', '---', 'Chemistry']);
  });
}
