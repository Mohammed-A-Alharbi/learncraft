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

import 'support/harness.dart';

Finder inSidebar(String text) => find.descendant(of: find.byType(LcSidebar), matching: find.text(text));

/// Drags [from] onto [to] like a person would: press, move a little so the
/// drag starts (after a long press on touch), hover, release.
Future<void> dragOnto(WidgetTester tester, Finder from, Finder Function() to, {PointerDeviceKind kind = PointerDeviceKind.mouse}) async {
  final g = await tester.startGesture(tester.getCenter(from), kind: kind);
  if (kind == PointerDeviceKind.touch) await tester.pump(const Duration(milliseconds: 700));
  await g.moveBy(const Offset(0, 24));
  await tester.pump();
  await g.moveBy(const Offset(0, 4));
  await tester.pump();
  final target = to();
  expect(target, findsOneWidget);
  await g.moveTo(tester.getCenter(target));
  await tester.pump();
  await g.moveBy(const Offset(1, 0));
  await tester.pump();
  await g.up();
  await settle(tester);
  await drive(tester, Future<void>.delayed(const Duration(milliseconds: 300)));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'app.language': 'en'});
    final pc = LcMemoryLocal();
    LcLocal.debugOpen = () => pc;
  });
  tearDown(() => LcLocal.debugOpen = null);

  /// A widget test that runs as [platform] (desktop drags at once, touch
  /// devices after a long press).
  void on(TargetPlatform platform, String name, Future<void> Function(WidgetTester) body) => testWidgets(name, (tester) async {
    debugDefaultTargetPlatformOverride = platform;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  Future<(WorkspaceController, String)> open(WidgetTester tester, Size size) async {
    final w = await pumpApp(tester, size);
    final track = await drive(tester, seed(w));
    await settle(tester);
    await tapFirst(tester, inSidebar('Machine Learning'));
    await settle(tester);
    await tester.tap(inSidebar('Week 1 · Linear regression'));
    await settle(tester);
    return (w, track);
  }

  on(TargetPlatform.windows, 'a page dragged onto another module moves there', (tester) async {
    final (w, _) = await open(tester, const Size(1440, 900));
    final week2 = w.lcModules.firstWhere((m) => m.name.startsWith('Week 2'));
    await dragOnto(tester, inSidebar('Gradient descent'), () => inSidebar('Week 2 · Logistic regression'));
    expect(w.lcPages.firstWhere((p) => p.title == 'Gradient descent').module, week2.id);
  });

  on(TargetPlatform.windows, 'a page dropped on another page goes just above it', (tester) async {
    final (w, _) = await open(tester, const Size(1440, 900));
    List<String> order() => [for (final p in w.lcPages.where((p) => p.module != null)) p.title];
    expect(order(), ['Gradient descent', 'الانحدار التدريجي']);
    await dragOnto(tester, inSidebar('الانحدار التدريجي'), () => inSidebar('Gradient descent'));
    expect(order(), ['الانحدار التدريجي', 'Gradient descent']);
  });

  on(TargetPlatform.windows, 'a page dropped on its space leaves its module', (tester) async {
    final (w, track) = await open(tester, const Size(1440, 900));
    await dragOnto(tester, inSidebar('Gradient descent'), () => inSidebar('Machine Learning'));
    final page = w.lcPages.firstWhere((p) => p.title == 'Gradient descent');
    expect((page.track, page.module), (track, null));
  });

  on(TargetPlatform.windows, 'dragging a space shows the statuses; dropping on one moves it', (tester) async {
    final (w, track) = await open(tester, const Size(1440, 900));
    expect(inSidebar('Archived'), findsNothing, reason: 'the status bar only shows while dragging');
    await dragOnto(tester, inSidebar('Machine Learning'), () => inSidebar('Archived'));
    expect(w.lcTrack(track)!.status, LcTrackStatus.archived);
    expect(find.text('Archived · 1'), findsOneWidget, reason: 'the space now sits in the Archived group');
  });

  on(TargetPlatform.iOS, 'on a tablet a long press lifts a space, and a still long press still opens the menu', (tester) async {
    final (w, track) = await open(tester, const Size(1180, 820));
    await dragOnto(tester, inSidebar('Machine Learning'), () => inSidebar('Paused'), kind: PointerDeviceKind.touch);
    expect(w.lcTrack(track)!.status, LcTrackStatus.paused);

    await tester.longPress(inSidebar('Machine Learning'));
    await settle(tester);
    expect(find.text('Edit space…'), findsOneWidget);
  });

  on(TargetPlatform.windows, 'every status group folds; Active starts open, the others folded', (tester) async {
    final w = await pumpApp(tester, const Size(1440, 900));
    await drive(tester, seed(w));
    await settle(tester);
    final lc = tester.element(find.byType(LcSidebar)).read<LcController>();
    final old = await drive(tester, lc.createTrack(name: 'Old course'));
    await drive(tester, lc.saveTrack(old.copyWith(status: LcTrackStatus.archived)));
    await settle(tester);

    expect(inSidebar('Machine Learning'), findsOneWidget);
    expect(inSidebar('Archived · 1'), findsOneWidget);
    expect(inSidebar('Old course'), findsNothing, reason: 'Archived starts folded');

    await tester.tap(inSidebar('Active · 1'));
    await settle(tester);
    expect(inSidebar('Machine Learning'), findsNothing, reason: 'Active folds too');
    await tester.tap(inSidebar('Active · 1'));
    await settle(tester);
    expect(inSidebar('Machine Learning'), findsOneWidget);

    await tester.tap(inSidebar('Archived · 1'));
    await settle(tester);
    expect(inSidebar('Old course'), findsOneWidget);
    await tester.tap(inSidebar('Archived · 1'));
    await settle(tester);
    expect(inSidebar('Old course'), findsNothing);

    // The group holding the open space can still be folded.
    await tester.tap(inSidebar('Machine Learning'));
    await settle(tester);
    await tester.tap(inSidebar('Active · 1'));
    await settle(tester);
    expect(inSidebar('Week 1 · Linear regression'), findsNothing);
  });
}
