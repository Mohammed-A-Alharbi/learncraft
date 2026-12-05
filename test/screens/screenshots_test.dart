// Renders the app with its real fonts and saves screenshots to
// docs/screenshots. Skipped unless LC_SHOTS is set:
//
//   LC_SHOTS=1 flutter test test/screens --update-goldens
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/core/settings.dart';
import 'package:learncraft/core/workspace_controller.dart';
import 'package:learncraft/features/learncraft/lc_local.dart';
import 'package:learncraft/features/learncraft/lc_local_memory.dart';
import 'package:learncraft/features/learncraft/lc_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/harness.dart';

import 'package:learncraft/features/learncraft/lc_controller.dart';
import 'package:learncraft/features/learncraft/lc_models.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';
import 'package:learncraft/features/learncraft/lc_track_view.dart';

import 'package:flutter/gestures.dart';
import 'package:learncraft/features/learncraft/lc_sidebar.dart';
import 'package:learncraft/ui/icons/space_icons.dart';

Future<void> _loadFonts() async {
  // Every family the app bundles, package fonts (KaTeX for math) included.
  final manifest = json.decode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
  // Fonts picked in Settings are loaded on demand by the app; load them here.
  for (final file in Directory('assets/fonts').listSync().whereType<File>().where((f) => f.path.endsWith('.ttf'))) {
    final family = file.uri.pathSegments.last.replaceAll('.ttf', '');
    final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }
  // Material icons come with the Flutter SDK.
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = File('$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
  if (root != null && icons.existsSync()) {
    final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await loader.load();
  }
}

void main() {
  final enabled = Platform.environment['LC_SHOTS'] != null;
  setUp(() {
    SharedPreferences.setMockInitialValues({'app.language': 'en'});
    final pc = LcMemoryLocal();
    LcLocal.debugOpen = () => pc;
  });
  tearDown(() => LcLocal.debugOpen = null);

  for (final (name, size, mode, platform) in [
    ('desktop-light', const Size(1440, 900), ThemeMode.light, TargetPlatform.windows),
    ('desktop-dark', const Size(1440, 900), ThemeMode.dark, TargetPlatform.windows),
    ('tablet', const Size(1180, 820), ThemeMode.light, TargetPlatform.iOS),
    ('phone', const Size(412, 915), ThemeMode.light, TargetPlatform.android),
  ]) {
    testWidgets('screenshots: $name', skip: !enabled, (tester) async {
      await tester.runAsync(_loadFonts);
      await tester.runAsync(SpaceIcons.load);
      debugDefaultTargetPlatformOverride = platform;
      try {
        await tester.runAsync(() async => (await SharedPreferences.getInstance()).setString('appearance.mode', mode.name));
        final shot = find.byType(MaterialApp);
        final vaultsFirst = await pumpVaultChooser(tester, size);
        await expectLater(shot, matchesGoldenFile('../../docs/screenshots/$name-vaults.png'));
        if (name == 'desktop-light') {
          await tester.tap(find.text('Create a new vault'));
          await tester.pumpAndSettle();
          await expectLater(shot, matchesGoldenFile('../../docs/screenshots/$name-new-vault.png'));
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        }
        final w = await openTestVault(tester, vaultsFirst);
        await drive(tester, seed(w));
        await settle(tester);
        await expectLater(shot, matchesGoldenFile('../../docs/screenshots/$name-home.png'));
        await tapFirst(tester, find.text('Machine Learning'));
        await settle(tester);
        await expectLater(shot, matchesGoldenFile('../../docs/screenshots/$name-space.png'));
        if (name == 'desktop-light') {
          await tester.tap(
            find.descendant(of: find.byType(LcSidebar), matching: find.text('Machine Learning')),
            buttons: kSecondaryButton,
          );
          await settle(tester);
          await tester.tap(find.text('Change icon…'));
          await settle(tester);
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
          await settle(tester);
          await tester.enterText(find.byType(TextField).last, 'math');
          await settle(tester);
          await expectLater(shot, matchesGoldenFile('../../docs/screenshots/$name-space-icon.png'));
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await settle(tester);
          // Sources: a described link, a book, and a PDF kept in the vault.
          final lc = tester.element(find.byType(LcTrackView)).read<LcController>();
          final track = w.lcTracks.first.id;
          await drive(tester, () async {
            await lc.saveSource(
              LcSource(
                id: 's1',
                title: 'Machine Learning Specialization',
                track: track,
                kind: LcSourceKind.video,
                url: 'https://www.coursera.org/specializations/machine-learning-introduction',
                about: 'Andrew Ng. Weeks 1–3 match the modules here; the optional labs are worth doing.',
              ),
            );
            await lc.saveSource(
              LcSource(
                id: 's2',
                title: 'Pattern Recognition and Machine Learning',
                track: track,
                kind: LcSourceKind.book,
                about: 'Bishop. Chapter 3 for linear regression, chapter 4 for classification.',
              ),
            );
            final pdf = await lc.addFile('gradient-descent-cheatsheet.pdf', Uint8List.fromList(List.generate(184000, (i) => i % 256)));
            await lc.saveSource(LcSource(id: 's3', title: 'Gradient descent cheat sheet', track: track, kind: LcSourceKind.file, file: pdf, url: 'https://example.org/cheatsheet'));
          }());
          await settle(tester);
          await tester.ensureVisible(find.text('Gradient descent cheat sheet'));
          await tester.drag(find.byType(Scrollable).first, const Offset(0, -260));
          await settle(tester);
          await expectLater(shot, matchesGoldenFile('../../docs/screenshots/$name-sources.png'));
          await tester.tap(find.text('Machine Learning Specialization'), buttons: kSecondaryButton);
          await settle(tester);
          await tester.tap(find.text('Edit source…'));
          await settle(tester);
          await expectLater(shot, matchesGoldenFile('../../docs/screenshots/$name-source-editor.png'));
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await settle(tester);
          // Sidebar organised with a heading and a divider.
          await drive(tester, () async {
            final ml = lc.workspace.lcTracks.first;
            await lc.addMark(LcMarkKind.heading, title: 'Work', before: ml);
            await lc.addMark(LcMarkKind.line);
            await lc.addMark(LcMarkKind.heading, title: 'Languages');
            for (final (n, icon) in [('Spanish B1', 'languages'), ('Arabic calligraphy', 'pen-tool')]) {
              final tr = await lc.createTrack(name: n);
              await lc.saveTrack(tr.copyWith(icon: icon));
            }
            final aws = await lc.createTrack(name: 'AWS Solutions Architect');
            await lc.placeTrack(
              aws.copyWith(icon: 'cloud'),
              status: LcTrackStatus.active,
              before: lc.workspace.lcMarks.firstWhere((m) => m.kind == LcMarkKind.line),
            );
            final ids = {for (final x in lc.workspace.lcTracks) x.name: x.id};
            await lc.setTagSpaces('Exams', {ids['Machine Learning']!, ids['AWS Solutions Architect']!});
            await lc.setTagSpaces('Weekend', {ids['Spanish B1']!, ids['Arabic calligraphy']!});
          }());
          await settle(tester);
          await tester.tap(find.text('Exams · 2'));
          await settle(tester);
          await expectLater(shot, matchesGoldenFile('../../docs/screenshots/$name-sidebar-headings.png'));
        }
        await tapFirst(tester, find.text('Gradient descent'));
        await settle(tester);
        await expectLater(shot, matchesGoldenFile('../../docs/screenshots/$name-page.png'));
        expect(tester.element(find.byType(LcScreen)).read<WorkspaceController>(), isNotNull);
        expect(tester.element(find.byType(LcScreen)).read<AppSettings>().mode, mode);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
