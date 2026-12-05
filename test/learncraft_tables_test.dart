import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/features/learncraft/lc_companion.dart';
import 'package:learncraft/features/learncraft/lc_companion_jobs.dart';
import 'package:learncraft/features/learncraft/lc_find.dart';
import 'package:learncraft/features/learncraft/lc_history.dart';
import 'package:learncraft/features/learncraft/lc_markup.dart';
import 'package:learncraft/features/learncraft/lc_models.dart';
import 'package:learncraft/features/learncraft/lc_package.dart';
import 'package:learncraft/features/learncraft/lc_table.dart';

void main() {
  const flat =
      '| Everyday | Academic | |---|---| | Lots of people think social media is bad for kids. | A growing body of research suggests that heavy social media use may be associated with lower well-being among adolescents. | | Prices went up a lot last year. | Consumer prices rose by 8.2% in 2022. | | I think this theory doesn\'t really work. | This theory appears to have limited explanatory power in this context. |';

  group('Tables', () {
    test('a table squashed into one line comes back as a table', () {
      final fixed = LcTable.unflatten(flat)!;
      final t = LcTable.parse(fixed);
      expect(t.header, ['Everyday', 'Academic']);
      expect(t.rows.length, 3);
      expect(t.rows[1], ['Prices went up a lot last year.', 'Consumer prices rose by 8.2% in 2022.']);
      expect(LcTable.unflatten('Just | a sentence | with pipes'), isNull);
    });

    test('old pages holding a squashed table open with a table block', () {
      final doc = LcPageDoc.fromJson({
        'page': 'p',
        'v': 2,
        'blocks': [
          {'id': 'a', 't': 'text', 'text': flat},
          {'id': 'b', 't': 'text', 'text': 'normal text'},
        ],
      });
      expect(doc.blocks[0].type, LcBlockType.table);
      expect(doc.blocks[1].type, LcBlockType.text);
      expect(doc.blocks[0].plain, contains('Consumer prices rose'));
    });

    test('alignment, escaped pipes and round trip', () {
      final t = LcTable.parse('| A | B | C |\n|:---|:---:|---:|\n| 1 | x \\| y | 3 |\n| short |');
      expect(t.align, ['l', 'c', 'r']);
      expect(t.rows[0][1], 'x | y');
      expect(t.rows[1], ['short', '', '']);
      expect(LcTable.parse(t.toMarkdown()).toMarkdown(), t.toMarkdown());
    });

    test('Markdown import keeps tables, dividers and the lines around them', () {
      final blocks = lcBlocksFromMarkdown('Intro line\n\n| x | y |\n|---|---|\n| 1 | 2 |\n\n---\n\n1. first\n2. second\n');
      expect(blocks.map((b) => b.type), [LcBlockType.text, LcBlockType.table, LcBlockType.divider, LcBlockType.text, LcBlockType.text]);
      expect(LcTable.parse(blocks[1].text).rows.single, ['1', '2']);
      expect(blocks[3].numbered && blocks[4].numbered, isTrue);
    });
  });

  group('Inline marks', () {
    test('~~strike~~ and [text](url)', () {
      final tokens = lcTokens('a ~~gone~~ and [docs](https://x.y/z) or [[Page]]');
      expect(tokens.where((t) => t.kind == LcTok.strike).single.text, 'gone');
      final link = tokens.where((t) => t.kind == LcTok.weblink).single;
      expect((link.text, link.target), ('docs', 'https://x.y/z'));
      expect(tokens.where((t) => t.kind == LcTok.link).single.text, 'Page');
      expect(lcPlain('[docs](https://x.y)'), 'docs');
    });
  });

  group('Nested styles', () {
    test('strike around italic, bold around italic, underline', () {
      const line = '~~*Smith criticised Jones because he ignored the data.*~~ (who?)';
      final outer = lcTokens(line).first;
      expect(outer.kind, LcTok.strike);
      expect(lcTokens(outer.text).single.kind, LcTok.italic);
      expect(lcPlain(line), 'Smith criticised Jones because he ignored the data. (who?)');
      final both = lcTokens('***key idea***').single;
      expect(both.kind, LcTok.bold);
      expect(lcTokens(both.text).single.kind, LcTok.italic);
      expect(lcTokens('<u>under</u> and ++also++').where((t) => t.kind == LcTok.underline).map((t) => t.text), ['under', 'also']);
    });

    testWidgets('renders without the marks', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LcRichText('~~*Smith blamed Jones*~~ and <u>this</u>'))));
      final text = tester.widget<RichText>(find.byType(RichText).first).text.toPlainText();
      expect(text, 'Smith blamed Jones and this');
    });
  });

  group('AI Companion', () {
    test('the guide states the formatting and plugin rules', () {
      final guide = lcCompanionGuide(inbox: 'C:/inbox');
      expect(guide, allOf(contains('### Formatting rules'), contains('~~*Smith blamed Jones*~~'), contains('<u>underlined</u>'), contains('build one only when needed')));
    });

    test('a background run reports its steps and finish', () {
      final job = LcCompanionJob('Stats', 'C:/inbox/stats');
      job.read('{"type":"system","subtype":"init"}');
      job.read(
        r'{"type":"assistant","message":{"content":[{"type":"text","text":"Planning the modules"},{"type":"tool_use","name":"Write","input":{"file_path":"C:\\inbox\\stats\\pages\\01-mean.md"}}]}}',
      );
      job.read('not json');
      expect(job.steps, ['Started', 'Writing pages/01-mean.md']);
      expect(job.note, 'Planning the modules');
      expect(job.files, 1);
      job.read('{"type":"result","subtype":"success","is_error":false,"result":"Open LearnCraft and add it."}');
      expect(job.state, LcJobState.done);
      expect(job.result, 'Open LearnCraft and add it.');
    });
  });

  group('Find', () {
    test('matches ignore case and accents and point into the original text', () {
      expect(lcFindRanges('Café CAFE cafe', ['cafe']), [(0, 4), (5, 9), (10, 14)]);
      expect(lcFindRanges('nothing here', ['cafe']), isEmpty);
      expect(lcFindRanges('aaa', ['a', 'aa']), [(0, 3)]);
    });
  });

  group('Undo history', () {
    LcPageDoc doc(List<String> texts) => LcPageDoc(
      page: 'p',
      blocks: [for (final (i, t) in texts.indexed) LcBlock(id: 'b$i', type: LcBlockType.text, text: t)],
    );

    test('a deleted block comes back; typing is one step; redo works', () {
      var now = DateTime(2026, 1, 1, 9);
      final h = LcHistory(clock: () => now);
      final a = doc(['one', 'two']);
      final typed1 = doc(['one!', 'two']);
      final typed2 = doc(['one!!', 'two']);
      h.record(a, typed1);
      now = now.add(const Duration(milliseconds: 200));
      h.record(typed1, typed2); // same typing burst
      now = now.add(const Duration(seconds: 3));
      final deleted = doc(['one!!']);
      h.record(typed2, deleted);

      final back = h.undo(deleted)!;
      expect(back.blocks.length, 2, reason: 'the deleted block is back');
      final before = h.undo(back)!;
      expect(before.blocks.first.text, 'one', reason: 'the typing was one step');
      expect(h.undo(before), isNull);
      expect(h.redo(before)!.blocks.first.text, 'one!!');
    });

    test('keeps only the last 9 steps and forgets after 3 hours', () {
      var now = DateTime(2026, 1, 1, 9);
      final h = LcHistory(clock: () => now);
      var current = doc(['x']);
      for (var i = 0; i < 15; i++) {
        final next = doc(['x', for (var k = 0; k <= i; k++) 'n$k']);
        h.record(current, next);
        current = next;
        now = now.add(const Duration(seconds: 2));
      }
      var steps = 0;
      var d = current;
      while (true) {
        final b = h.undo(d);
        if (b == null) break;
        d = b;
        steps++;
      }
      expect(steps, LcHistory.depth);

      final h2 = LcHistory(clock: () => now);
      h2.record(doc(['a']), doc(['a', 'b']));
      now = now.add(const Duration(hours: 3, minutes: 1));
      expect(h2.canUndo('p'), isFalse);
    });
  });

  testWidgets('a table block edits cells with Tab and Enter', (tester) async {
    var block = LcBlock(id: 't', type: LcBlockType.table, text: LcTable.blank().toMarkdown());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => LcTableBlock(block: block, readOnly: false, onChanged: (b) => set(() => block = b)),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Column 1'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Word');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Meaning');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final t = LcTable.parse(block.text);
    expect(t.header, ['Word', 'Meaning']);
    expect(tester.takeException(), isNull);
  });
}
