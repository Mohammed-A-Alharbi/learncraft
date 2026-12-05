import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:learncraft/features/learncraft/lc_controller.dart';
import 'package:learncraft/features/learncraft/lc_local.dart';
import 'package:learncraft/features/learncraft/lc_local_memory.dart';
import 'package:learncraft/features/learncraft/lc_models.dart';
import 'package:learncraft/features/learncraft/lc_sources.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';
import 'package:learncraft/features/learncraft/lc_track_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/harness.dart';

void main() {
  group('model', () {
    test('a source keeps title, description, link and file through save and load', () {
      const file = LcFileRef(hash: 'h', name: 'notes.pdf', size: 2048, mime: 'application/pdf');
      const s = LcSource(id: 's', title: 'Notes', kind: LcSourceKind.article, url: 'https://www.example.org/x', about: 'Chapter 3 matters', file: file);
      final back = LcSource.fromJson(s.toJson());
      expect((back.title, back.kind, back.url, back.about, back.file?.name), ('Notes', LcSourceKind.article, 'https://www.example.org/x', 'Chapter 3 matters', 'notes.pdf'));
      expect(back.host, 'example.org');
      expect(back.copyWith(clearFile: true).file, isNull);
      expect(back.copyWith(about: '').about, '');
    });

    test('titles come from links and file names', () {
      expect(lcTitleFromUrl('https://www.coursera.org/learn/machine-learning'), 'Machine learning (coursera.org)');
      expect(lcTitleFromUrl('https://ocw.mit.edu/'), 'ocw.mit.edu');
      expect(lcTitleFromUrl('example.com/guide_to_calculus.html'), 'Guide to calculus (example.com)');
      expect(lcTitleFromFile('lecture-notes_week-1.pdf'), 'Lecture notes week 1');
      expect(lcFileSize(1536), '2 KB');
      expect(lcFileSize(5 * 1024 * 1024), '5.0 MB');
    });
  });

  group('in the app', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({'app.language': 'en'});
      final pc = LcMemoryLocal();
      LcLocal.debugOpen = () => pc;
    });
    tearDown(() => LcLocal.debugOpen = null);

    Future<String> openSpace(WidgetTester tester) async {
      final w = await pumpApp(tester, const Size(1440, 900));
      final track = await drive(tester, seed(w));
      await settle(tester);
      await tapFirst(tester, find.text('Machine Learning'));
      await settle(tester);
      return track;
    }

    Finder sourceButton() => find.widgetWithText(TextButton, 'Source');

    testWidgets('add a link with a description; the title comes from the link', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final track = await openSpace(tester);
        final w = tester.element(find.byType(LcTrackView)).read<LcController>().workspace;
        await tester.ensureVisible(sourceButton());
        await tester.tap(sourceButton());
        await settle(tester);
        expect(find.text('New source'), findsOneWidget);
        await tester.enterText(find.widgetWithText(TextField, 'Link (optional)'), 'https://www.coursera.org/learn/machine-learning');
        await tester.enterText(find.widgetWithText(TextField, 'Description (optional)'), 'Andrew Ng. Weeks 1 to 3 cover this space.');
        await tester.tap(find.text('Video'));
        await settle(tester);
        await tester.tap(find.text('Save'));
        await settle(tester);
        await drive(tester, Future<void>.delayed(const Duration(milliseconds: 300)));

        final s = w.lcSources.singleWhere((x) => x.track == track);
        expect((s.title, s.kind, s.about), ('Machine learning (coursera.org)', LcSourceKind.video, 'Andrew Ng. Weeks 1 to 3 cover this space.'));
        expect(find.text('Andrew Ng. Weeks 1 to 3 cover this space.'), findsOneWidget, reason: 'the card shows the description');
        expect(find.textContaining('coursera.org'), findsWidgets);

        // Right-click: copy the link.
        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
          return null;
        });
        await tester.tap(find.text('Machine learning (coursera.org)'), buttons: kSecondaryButton);
        await settle(tester);
        await tester.tap(find.text('Copy the link'));
        await settle(tester);
        expect(copied, 'https://www.coursera.org/learn/machine-learning');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('dropped files become sources; a file can be removed from a source later', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final track = await openSpace(tester);
        final lc = tester.element(find.byType(LcTrackView)).read<LcController>();
        final context = tester.element(find.byType(LcSourcesSection));
        final bytes = Uint8List.fromList(List.generate(3000, (i) => i % 200));
        await drive(tester, lcAddFileSources(context, track, [LcPick('lecture-notes_week-1.pdf', read: () async => bytes)]));
        await settle(tester);
        final s = lc.workspace.lcSources.singleWhere((x) => x.track == track);
        expect((s.title, s.kind, s.file?.name, s.file?.size), ('Lecture notes week 1', LcSourceKind.file, 'lecture-notes_week-1.pdf', 3000));
        expect(find.textContaining('lecture-notes_week-1.pdf · 3 KB'), findsOneWidget);

        // Edit: add a link and remove the file.
        await tester.ensureVisible(find.text('Lecture notes week 1'));
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
        await settle(tester);
        await tester.tap(find.text('Lecture notes week 1'), buttons: kSecondaryButton);
        await settle(tester);
        await tester.tap(find.text('Edit source…'));
        await settle(tester);
        await tester.enterText(find.widgetWithText(TextField, 'Link (optional)'), 'https://example.org/notes');
        await tester.tap(find.byTooltip('Remove the file'));
        await settle(tester);
        await tester.tap(find.text('Save'));
        await settle(tester);
        await drive(tester, Future<void>.delayed(const Duration(milliseconds: 300)));
        final edited = lc.workspace.lcSources.singleWhere((x) => x.track == track);
        expect((edited.title, edited.file, edited.url), ('Lecture notes week 1', null, 'https://example.org/notes'));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
