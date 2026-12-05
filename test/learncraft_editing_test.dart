import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:learncraft/ui/icons/lc_icons.dart';
import 'package:learncraft/core/workspace_controller.dart';
import 'package:learncraft/features/learncraft/lc_controller.dart';
import 'package:learncraft/features/learncraft/lc_editing.dart';
import 'package:learncraft/features/learncraft/lc_editor.dart';
import 'package:learncraft/features/learncraft/lc_markup.dart';
import 'package:learncraft/features/learncraft/lc_models.dart';
import 'package:learncraft/features/learncraft/lc_store.dart';

KeyEvent _down(LogicalKeyboardKey key, [String? ch]) => KeyDownEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, character: ch, timeStamp: Duration.zero);

/// Types [ch] the way the editor does: auto-pair first, else plain insert.
void _type(TextEditingController c, String ch, {bool code = false}) {
  if (lcAutoPair(c, _down(LogicalKeyboardKey.keyA, ch), code: code)) return;
  final s = c.selection.isValid ? c.selection : TextSelection.collapsed(offset: c.text.length);
  c.value = TextEditingValue(
    text: c.text.replaceRange(s.start, s.end, ch),
    selection: TextSelection.collapsed(offset: s.start + 1),
  );
}

String _shown(TextEditingController c) => '${c.text.substring(0, c.selection.start)}|${c.text.substring(c.selection.start)}';

void main() {
  group('Auto-closed pairs', () {
    test('[[ gives [[|]] and typing ]] steps out', () {
      final c = TextEditingController();
      _type(c, '[');
      _type(c, '[');
      expect(_shown(c), '[[|]]');
      for (final ch in 'Loss'.split('')) {
        _type(c, ch);
      }
      expect(_shown(c), '[[Loss|]]');
      _type(c, ']');
      _type(c, ']');
      expect(_shown(c), '[[Loss]]|');
    });

    test('{{ }}, ( ), quotes and backticks', () {
      final c = TextEditingController();
      _type(c, '{');
      _type(c, '{');
      expect(_shown(c), '{{|}}');
      final q = TextEditingController();
      _type(q, '"');
      expect(_shown(q), '"|"');
      final b = TextEditingController();
      _type(b, '`');
      expect(_shown(b), '`|`');
    });

    test('quotes stay single inside words; ( before a word does not pair', () {
      final c = TextEditingController(text: 'don')..selection = const TextSelection.collapsed(offset: 3);
      _type(c, '"');
      expect(c.text, 'don"');
      final p = TextEditingController(text: 'x')..selection = const TextSelection.collapsed(offset: 0);
      _type(p, '(');
      expect(c.text.contains(')'), isFalse);
      expect(p.text, '(x');
    });

    test('Backspace inside an empty pair deletes both', () {
      final c = TextEditingController(text: 'a()')..selection = const TextSelection.collapsed(offset: 2);
      expect(lcAutoPair(c, _down(LogicalKeyboardKey.backspace)), isTrue);
      expect(_shown(c), 'a|');
    });

    test('a selection is wrapped', () {
      final c = TextEditingController(text: 'see word')..selection = const TextSelection(baseOffset: 4, extentOffset: 8);
      _type(c, '[');
      _type(c, '[');
      expect(c.text, 'see [[word]]');
    });

    test("single quotes pair only in code", () {
      final c = TextEditingController();
      _type(c, "'");
      expect(c.text, "'");
      final code = TextEditingController();
      _type(code, "'", code: true);
      expect(_shown(code), "'|'");
    });
  });

  group('Code', () {
    test('Enter keeps indentation and opens braces', () {
      final c = TextEditingController(text: '  if (x) {}')..selection = const TextSelection.collapsed(offset: 10);
      lcCodeNewline(c, unit: '  ');
      expect(_shown(c), '  if (x) {\n    |\n  }');
      final py = TextEditingController(text: 'def f():')..selection = const TextSelection.collapsed(offset: 8);
      lcCodeNewline(py, unit: '    ');
      expect(_shown(py), 'def f():\n    |');
    });

    test('beautify re-indents brace code and ignores braces in strings', () {
      const ugly = 'void main() {\nif (a) {\n\t\tprint("{ not a brace");\n}\n\n\n\n}   ';
      expect(lcBeautify(ugly, 'dart'), 'void main() {\n  if (a) {\n    print("{ not a brace");\n  }\n\n}');
    });

    test('beautify pretty-prints JSON and keeps Python structure', () {
      expect(lcBeautify('{"a":1,"b":[1,2]}', 'json'), '{\n  "a": 1,\n  "b": [\n    1,\n    2\n  ]\n}');
      const py = '    def f():\n        return 1   \n\n\n    x = f()';
      expect(lcBeautify(py, 'python'), 'def f():\n    return 1\n\nx = f()');
    });

    test('every highlighter language is searchable', () {
      expect(lcAllCodeLanguages.length, greaterThan(150));
      expect(lcAllCodeLanguages.take(lcCodeLanguages.length), lcCodeLanguages);
      expect(lcAllCodeLanguages.toSet().length, lcAllCodeLanguages.length);
      expect(lcAllCodeLanguages, containsAll(['haskell', 'dockerfile', 'lua']));
    });
  });

  testWidgets('image preview closes with Esc and with the X button', (tester) async {
    final png = Uint8List.fromList(_png);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(onPressed: () => lcImagePreview(context, png), child: const Text('open')),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close (Esc)'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close (Esc)'), findsNothing);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LcIcons.close));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close (Esc)'), findsNothing);
  });

  test('archived spaces rest out of the daily review queue', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final w = WorkspaceController(await SharedPreferences.getInstance(), null);
    await w.refresh();
    final dir = await Directory.systemTemp.createTemp('learncraft_edit_');
    addTearDown(() => dir.delete(recursive: true).catchError((_) => dir));
    final lc = LcController(w, authoring: true);
    await lc.open();
    final track = await lc.createTrack(name: 'Old course');
    final page = await lc.createPage(title: 'P', track: track.id);
    await lc.saveCards([LcCard(id: 'c1', page: page.id, track: track.id, front: 'Q', back: 'A')]);
    expect(lc.dueCount(), 1);
    await lc.saveTrack(w.lcTrack(track.id)!.copyWith(status: LcTrackStatus.archived));
    expect(lc.dueCount(), 0);
    expect(lc.dueCount(track: track.id), 1, reason: 'still reviewable from inside the space');
    await lc.saveTrack(w.lcTrack(track.id)!.copyWith(status: LcTrackStatus.paused));
    expect(lc.dueCount(), 1);
    lc.dispose();
  });
}

// 1×1 transparent PNG.
const _png = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];
