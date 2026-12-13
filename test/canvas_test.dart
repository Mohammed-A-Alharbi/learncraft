import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/features/learncraft/lc_canvas.dart';
import 'package:learncraft/features/learncraft/lc_library_table.dart';
import 'package:learncraft/features/learncraft/lc_local.dart';
import 'package:learncraft/features/learncraft/lc_local_memory.dart';
import 'package:learncraft/features/learncraft/lc_models.dart';
import 'package:learncraft/features/learncraft/lc_sidebar.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/harness.dart';

late LcMemoryLocal pc;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'app.language': 'en'});
    pc = LcMemoryLocal();
    LcLocal.debugOpen = () => pc;
  });
  tearDown(() => LcLocal.debugOpen = null);

  test('canvas elements survive a save and read back', () {
    const a = CvEl(id: 'a', kind: CvKind.rect, x: 1, y: 2, w: 30, h: 40, color: 'blue', fill: 'green', text: 'Box');
    const b = CvEl(id: 'b', kind: CvKind.arrow, pts: [Offset(0, 0), Offset(200, 300)], from: 'a', stroke: 4);
    final els = cvRead({
      'v': 1,
      'els': [
        a.toJson(),
        b.toJson(),
        'junk',
        {'k': 'nope'},
      ],
    });
    expect(els.length, 2, reason: 'bad entries are skipped');
    expect(els[0].rect, const Rect.fromLTWH(1, 2, 30, 40));
    expect((els[0].color, els[0].fill, els[0].text), ('blue', 'green', 'Box'));
    expect(els[1].pts, const [Offset(0, 0), Offset(200, 300)]);
    expect((els[1].from, els[1].stroke), ('a', 4.0));
    expect(
      lcCanvasTexts({
        'els': [a.toJson()],
      }).toList(),
      ['Box'],
    );
    // A tied arrow starts at the edge of its box, not its centre.
    final (start, _) = cvEnds(els[1], {'a': els[0]});
    expect(els[0].rect.inflate(7).contains(start), isTrue);
    expect(els[0].rect.deflate(1).contains(start), isFalse);
  });

  testWidgets('a canvas: draw, write, link pages with an arrow, undo, and it is saved', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final w = await pumpApp(tester, const Size(1440, 1000));
      await drive(tester, seed(w));
      await settle(tester);

      // A new canvas from the space's page.
      await tester.tap(find.descendant(of: find.byType(LcSidebar), matching: find.text('Machine Learning')).first);
      await settle(tester);
      await tapFirst(tester, find.byKey(const ValueKey('new-canvas')));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Big picture');
      await tester.tap(find.text('Save').last);
      await settle(tester);
      expect(find.byType(LcCanvasView), findsOneWidget);
      final canvas = w.lcPages.firstWhere((x) => x.isCanvas);
      expect(canvas.title, 'Big picture');

      Future<List<CvEl>> saved() async {
        await tester.pump(const Duration(seconds: 1));
        await settle(tester);
        final doc = await drive(tester, pc.readDoc(canvas.id));
        return cvRead(doc?.canvas);
      }

      final c = tester.getCenter(find.byType(LcCanvasView));
      Future<void> drag(Offset from, Offset to) async {
        final g = await tester.startGesture(from, kind: PointerDeviceKind.mouse, buttons: kPrimaryMouseButton);
        for (var i = 1; i <= 6; i++) {
          await g.moveTo(Offset.lerp(from, to, i / 6)!);
          await tester.pump();
        }
        await g.up();
        await tester.pump();
      }

      // A rectangle.
      await tester.tap(find.byKey(const ValueKey('tool-rect')));
      await tester.pump();
      await drag(c + const Offset(250, -250), c + const Offset(400, -150));
      var els = await saved();
      expect(els.single.kind, CvKind.rect);
      expect(els.single.w, closeTo(150, 1));

      // Two page cards: one placed and moved left, then another.
      final gd = w.lcPageByTitle('Gradient descent')!;
      final ar = w.lcPages.firstWhere((x) => x.lang == 'ar');
      await tester.tap(find.byKey(const ValueKey('tool-page')));
      await settle(tester);
      await tester.tap(find.byKey(ValueKey('canvas-pick-${gd.id}')));
      await settle(tester);
      await drag(c, c - const Offset(300, 0));
      await tester.tap(find.byKey(const ValueKey('tool-page')));
      await settle(tester);
      await tester.tap(find.byKey(ValueKey('canvas-pick-${ar.id}')));
      await settle(tester);

      // An arrow from the first card to the second ties them together.
      await tester.tap(find.byKey(const ValueKey('tool-arrow')));
      await tester.pump();
      await drag(c - const Offset(300, 0), c);
      els = await saved();
      final cards = {for (final e in els.where((e) => e.kind == CvKind.page)) e.page: e.id};
      expect(cards.keys.toSet(), {gd.id, ar.id});
      final arrow = els.singleWhere((e) => e.kind == CvKind.arrow);
      expect((arrow.from, arrow.to), (cards[gd.id], cards[ar.id]));

      // Moving a card keeps the arrow tied to it.
      await drag(c, c + const Offset(0, 220));
      els = await saved();
      expect(els.singleWhere((e) => e.kind == CvKind.arrow).to, cards[ar.id]);
      expect(els.singleWhere((e) => e.id == cards[ar.id]).y, greaterThan(150));

      // Double-click an empty spot to write.
      final spot = c + const Offset(150, 150);
      await tester.tapAt(spot, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(spot, kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(find.byKey(const ValueKey('canvas-text')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('canvas-text')), 'See [[Loss function]] #big');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      els = await saved();
      expect(els.where((e) => e.kind == CvKind.text).single.text, 'See [[Loss function]] #big');

      // The canvas links to its pages and to [[links]] in its text.
      final meta = w.lcPage(canvas.id)!;
      expect(meta.links, containsAll(['loss function', gd.key, ar.key]));
      expect(meta.tags, contains('big'));
      expect(w.lcBacklinks(gd).map((x) => x.id), contains(canvas.id));

      // Undo takes the text away; select all + Delete clears; undo brings it back.
      await tester.tapAt(c + const Offset(500, 300), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      els = await saved();
      expect(els.any((e) => e.kind == CvKind.text), isFalse);
      final count = els.length;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expect(await saved(), isEmpty);
      await tester.tap(find.byKey(const ValueKey('canvas-undo')));
      expect((await saved()).length, count);

      // It shows as a canvas in the Library table, and opens again with its drawing.
      await tester.tap(find.descendant(of: find.byType(LcSidebar), matching: find.text('Library')).first);
      await settle(tester);
      await tester.tap(find.byTooltip('Table'));
      await settle(tester);
      expect(find.descendant(of: find.byType(LcLibraryTable), matching: find.text('Canvas')), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('row-${canvas.id}')));
      await settle(tester);
      expect(find.byType(LcCanvasView), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('canvas: copy, cut and paste items, paste text and pictures, with a notice', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    // A clipboard, and a picture reader that holds a 2×1 PNG when asked.
    String? clipboard;
    Uint8List? picture;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String?;
      if (call.method == 'Clipboard.getData') return clipboard == null ? null : {'text': clipboard};
      return null;
    });
    // On Windows the picture comes as a temporary file, deleted once read.
    final temp = Directory.systemTemp.createTempSync('lc-canvas-test');
    messenger.setMockMethodCallHandler(const MethodChannel('pasteboard'), (call) async {
      if (call.method == 'files') return <String>[];
      if (call.method != 'image' || picture == null) return null;
      // Elsewhere it comes as the bytes.
      if (!Platform.isWindows) return picture;
      final file = File('${temp.path}/clip.png')..writeAsBytesSync(picture);
      return file.path;
    });
    try {
      final w = await pumpApp(tester, const Size(1440, 1000));
      await drive(tester, seed(w));
      await settle(tester);
      await tester.tap(find.descendant(of: find.byType(LcSidebar), matching: find.text('Machine Learning')).first);
      await settle(tester);
      await tapFirst(tester, find.byKey(const ValueKey('new-canvas')));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Pasting');
      await tester.tap(find.text('Save').last);
      await settle(tester);
      final canvas = w.lcPages.firstWhere((x) => x.isCanvas);
      Future<List<CvEl>> saved() async {
        await tester.pump(const Duration(seconds: 1));
        await settle(tester);
        return cvRead((await drive(tester, pc.readDoc(canvas.id)))?.canvas);
      }

      Future<void> ctrl(LogicalKeyboardKey k) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(k);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
      }

      final c = tester.getCenter(find.byType(LcCanvasView));
      // Nothing on the clipboard: the notice says so.
      await tester.tapAt(c, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await ctrl(LogicalKeyboardKey.keyV);
      await settle(tester);
      expect(find.textContaining('Nothing to paste'), findsOneWidget);

      // Text on the clipboard becomes text on the canvas.
      clipboard = 'Hello canvas';
      await ctrl(LogicalKeyboardKey.keyV);
      var els = await saved();
      expect(els.single.text, 'Hello canvas');

      // Copy it (the text goes to the clipboard too), paste it twice.
      await ctrl(LogicalKeyboardKey.keyC);
      expect(clipboard, 'Hello canvas');
      expect(find.text('Copied 1 item'), findsOneWidget);
      await tester.sendEventToBinding(PointerHoverEvent(position: c + const Offset(0, 200), kind: PointerDeviceKind.mouse));
      await ctrl(LogicalKeyboardKey.keyV);
      await ctrl(LogicalKeyboardKey.keyV);
      els = await saved();
      expect(els.where((e) => e.text == 'Hello canvas').length, 3);
      expect(els.map((e) => e.id).toSet().length, 3, reason: 'pasted items get their own ids');

      // Cut removes the selection; paste brings it back.
      await ctrl(LogicalKeyboardKey.keyX);
      expect((await saved()).length, 2);
      await ctrl(LogicalKeyboardKey.keyV);
      expect((await saved()).length, 3);

      // A picture on the clipboard (and no text): a notice while it is added.
      clipboard = null;
      picture = base64.decode('iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAADklEQVR4nGP4z8AAQv8BD/kD/YURmXYAAAAASUVORK5CYII=');
      await ctrl(LogicalKeyboardKey.keyV);
      await tester.pump();
      expect(find.byKey(const ValueKey('canvas-notice')), findsOneWidget);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      for (var i = 0; i < 10 && !find.text('Image added').evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      expect(find.text('Image added'), findsOneWidget);
      els = await saved();
      final img = els.singleWhere((e) => e.kind == CvKind.image);
      expect(img.w / img.h, closeTo(2, .01), reason: 'keeps the picture\'s shape');
      final doc = await drive(tester, pc.readDoc(canvas.id));
      expect(doc!.files.map((f) => f.hash), contains(img.file!.hash), reason: 'the vault keeps the picture file');
      await tester.pump(const Duration(seconds: 2));
      expect(find.byKey(const ValueKey('canvas-notice')), findsNothing, reason: 'the notice goes away');
    } finally {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(const MethodChannel('pasteboard'), null);
      temp.deleteSync(recursive: true);
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
