// Shared helpers for widget tests that drive the whole app.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:learncraft/app.dart';
import 'package:learncraft/core/recurrence.dart';
import 'package:learncraft/core/settings.dart';
import 'package:learncraft/core/workspace_controller.dart';
import 'package:learncraft/features/learncraft/lc_screen.dart';
import 'package:learncraft/vault/vault_fs.dart';
import 'package:learncraft/vault/vault_manager.dart';
import 'package:learncraft/vault/vault_ref.dart';
import 'package:learncraft/features/learncraft/lc_controller.dart';
import 'package:learncraft/features/learncraft/lc_models.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';

/// Pumps the app on the vault chooser at [size].
Future<VaultManager> pumpVaultChooser(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final prefs = await SharedPreferences.getInstance();
  final settings = AppSettings(prefs);
  final vault = MemoryVaultFs('Test vault');
  final vaults = VaultManager(prefs, opener: (_) async => vault);
  await tester.pumpWidget(LearnCraftApp(preferences: prefs, settings: settings, vaults: vaults));
  await tester.pumpAndSettle();
  expect(find.text('Create a new vault'), findsOneWidget);
  return vaults;
}

/// Opens an in-memory vault from the chooser.
Future<WorkspaceController> openTestVault(WidgetTester tester, VaultManager vaults) async {
  await tester.runAsync(() => vaults.open(const VaultRef(VaultRef.folder, 'test-vault')));
  await tester.pumpAndSettle();
  return tester.element(find.byType(LcScreen)).read<WorkspaceController>();
}

/// The app on an open, empty vault.
Future<WorkspaceController> pumpApp(WidgetTester tester, Size size) async => openTestVault(tester, await pumpVaultChooser(tester, size));

/// Seeds a realistic notebook through a controller on the same PC folder.
Future<String> seed(WorkspaceController w, {String theme = ''}) async {
  final lc = LcController(w, authoring: true);
  await lc.open();
  final track = await lc.createTrack(name: 'Machine Learning', provider: 'Coursera', tone: 2);
  await lc.saveTrack(track.copyWith(theme: theme.isEmpty ? null : theme, icon: 'brain-circuit'));
  final m1 = await lc.createModule(track.id, 'Week 1 · Linear regression');
  await lc.createModule(track.id, 'Week 2 · Logistic regression');
  final page = await lc.createPage(
    title: 'Gradient descent',
    track: track.id,
    module: m1.id,
    blocks: [
      LcBlock.create(type: LcBlockType.heading, text: 'Idea', style: '2'),
      LcBlock.create(text: 'Move against the {{gradient}} of the [[Loss function]] #optimization'),
      LcBlock.create(text: 'Too big a step? :: It diverges.', indent: 1),
      LcBlock.create(type: LcBlockType.math, text: r'\theta := \theta - \alpha \nabla J(\theta)'),
      LcBlock.create(type: LcBlockType.code, text: 'for _ in range(100):\n    w -= lr * grad(w)', style: 'python'),
      LcBlock.create(type: LcBlockType.callout, text: 'Scale features first.', style: 'tip'),
      LcBlock.create(type: LcBlockType.cer, fields: const {'claim': 'Smaller steps converge', 'evidence': 'Plot', 'reasoning': 'Convex'}),
      LcBlock.create(type: LcBlockType.feynman, fields: const {'topic': 'Gradient', 'explain': 'Slope of a hill'}),
    ],
  );
  await lc.createPage(
    title: 'الانحدار التدريجي',
    track: track.id,
    module: m1.id,
    lang: 'ar',
    blocks: [LcBlock.create(text: 'نتحرك عكس اتجاه [[Gradient descent]] #تحسين')],
  );
  await lc.flush(page.id);
  final p = w.lcPage(page.id)!;
  final doc = await lc.doc(page.id);
  await lc.saveCards([for (final b in doc.blocks) ...lc.cardsFromBlock(p, b)]);
  await lc.addQuestion('Why does scaling help?', track: track.id, page: page.id);
  final now = DateTime.now();
  await w.save(
    lc.session(
      title: 'Lecture 3',
      track: track.id,
      start: DateTime(now.year, now.month, now.day, 18).add(const Duration(days: 1)),
      end: DateTime(now.year, now.month, now.day, 19, 30).add(const Duration(days: 1)),
      repeat: const RepeatRule(frequency: RepeatFrequency.weekly, weekdays: [DateTime.tuesday]),
      location: 'Hall B',
    ),
  );
  for (final id in [for (final x in w.lcPages) x.id]) {
    await lc.flush(id);
  }
  await lc.local!.close();
  lc.dispose();
  return track.id;
}

/// Runs [work] while time moves on (saves wait on short timers).
Future<T> drive<T>(WidgetTester tester, Future<T> work) async {
  var done = false;
  late T value;
  Object? error;
  work.then(
    (v) {
      value = v;
      done = true;
    },
    onError: (Object e) {
      error = e;
      done = true;
    },
  );
  for (var i = 0; i < 600 && !done; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  if (error != null) throw error!;
  expect(done, isTrue, reason: 'work did not finish');
  return value;
}

Future<void> tapFirst(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
  await tester.tap(f.first);
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}
