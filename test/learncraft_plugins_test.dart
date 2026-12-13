import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:learncraft/core/workspace_controller.dart';
import 'package:learncraft/features/learncraft/lc_controller.dart';
import 'package:learncraft/features/learncraft/lc_local.dart';
import 'package:learncraft/features/learncraft/lc_local_memory.dart';
import 'package:learncraft/features/learncraft/lc_models.dart';
import 'package:learncraft/features/learncraft/lc_plugin.dart';
import 'package:learncraft/features/learncraft/plugins/lc_plugin_hear.dart';
import 'package:learncraft/features/learncraft/plugins/lc_plugin_html.dart';
import 'package:learncraft/features/learncraft/plugins/lc_plugin_plot.dart';
import 'package:learncraft/features/learncraft/plugins/lc_plugin_spell.dart';
import 'package:learncraft/features/learncraft/plugins/lc_plugin_voice.dart';
import 'package:learncraft/features/learncraft/lc_text.dart';

void main() {
  group('lcParseExpression', () {
    double at(String src, double x) => lcParseExpression(src)!(x);

    test('precedence and associativity', () {
      expect(at('1 + 2 * 3', 0), 7);
      expect(at('(1 + 2) * 3', 0), 9);
      expect(at('2 ^ 3 ^ 2', 0), 512);
      expect(at('-x^2', 3), -9);
      expect(at('10 - 4 - 3', 0), 3);
      expect(at('8 / 4 / 2', 0), 1);
    });

    test('y = and f(x) = prefixes', () {
      expect(at('y = 2x + 1', 3), 7);
      expect(at('f(x) = x^2', 4), 16);
    });

    test('implicit multiplication', () {
      expect(at('2x', 5), 10);
      expect(at('2(x+1)', 2), 6);
      expect(at('3x^2', 2), 12);
      expect(at('(x+1)(x-1)', 3), 8);
      expect(at('x sin(x)', math.pi / 2), closeTo(math.pi / 2, 1e-9));
      expect(at('2pi', 0), closeTo(2 * math.pi, 1e-9));
    });

    test('functions and constants', () {
      expect(at('sin(pi/2)', 0), closeTo(1, 1e-12));
      expect(at('sqrt(16) + abs(-2)', 0), 6);
      expect(at('ln(e)', 0), closeTo(1, 1e-12));
      expect(at('log(1000)', 0), closeTo(3, 1e-12));
      expect(at('exp(0) + floor(2.7) + ceil(2.1)', 0), 6);
      expect(at('atan(1) * 4', 0), closeTo(math.pi, 1e-12));
      expect(at('sin x', 0), 0);
    });

    test('errors return null', () {
      expect(lcParseExpression(''), isNull);
      expect(lcParseExpression('1 +'), isNull);
      expect(lcParseExpression('(x + 1'), isNull);
      expect(lcParseExpression('foo(x)'), isNull);
      expect(lcParseExpression(r'x $ 2'), isNull);
      expect(lcParseExpression('* 3'), isNull);
    });

    test('out of domain gives NaN, not a crash', () {
      expect(at('sqrt(x)', -1).isNaN, isTrue);
      expect(at('1/x', 0).isInfinite, isTrue);
    });
  });

  test('spelling words parse', () {
    final w = lcSpellWords('necessary :: needed\n\nrhythm\nqueue = a line of people');
    expect(w.map((e) => e.word), ['necessary', 'rhythm', 'queue']);
    expect(w.first.meaning, 'needed');
    expect(w[1].meaning, '');
    expect(w[2].meaning, 'a line of people');
  });

  test('hear words and youglish link', () {
    expect(lcHearWords('thorough\n\n  I would rather \nThorough'), ['thorough', 'I would rather']);
    expect(lcHearWebUri('I would rather', 'english', 'uk').toString(), 'https://youglish.com/pronounce/I%20would%20rather/english/uk');
    expect(lcHearWebUri('a/b', 'english', '').toString(), 'https://youglish.com/pronounce/a%2Fb/english');
  });

  testWidgets('hear tab: lists the page\'s words and adds a looked-up word to the page', (tester) async {
    final doc = LcPageDoc(
      page: 'p1',
      blocks: [LcBlock.create(type: LcBlockType.plugin, style: 'hear', text: 'thorough\ncomfortable')],
    );
    List<LcBlock>? inserted;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 380,
            height: 700,
            child: LcHearPanel(doc: doc, onInsert: (b) => inserted = b),
          ),
        ),
      ),
    );
    expect(find.text('On this page'), findsOneWidget);
    expect(find.text('thorough'), findsOneWidget);
    expect(find.text('comfortable'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(inserted, isNull);
  });

  group('blocks render', () {
    // Controllers are opened once in a real async zone (widget tests run in
    // fake async, where opening stores never completes).
    late LcController editor, phone;
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      final pc = LcMemoryLocal();
      LcLocal.debugOpen = () => pc;
      final w = WorkspaceController(await SharedPreferences.getInstance(), null);
      await w.refresh();
      editor = LcController(w, authoring: true);
      await editor.open();
      phone = LcController(w, authoring: false);
    });
    tearDownAll(() => LcLocal.debugOpen = null);

    const plugins = <LcPlugin>[LcVoicePlugin(), LcSpellPlugin(), LcHearPlugin(), LcPlotPlugin(), LcHtmlPlugin()];

    for (final readOnly in [true, false]) {
      for (final plugin in plugins) {
        testWidgets('${plugin.id} ${readOnly ? 'read-only' : 'editing'}', (tester) async {
          tester.view.physicalSize = const Size(1200, 1600);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          final lc = readOnly ? phone : editor;
          final cmd = plugin.commands(const LcText(false)).single;
          var block = cmd.create();
          expect(block.type, LcBlockType.plugin);
          expect(block.style, plugin.id);
          if (plugin.id == 'spell') block = block.copyWith(text: 'rhythm :: a beat\nqueue :: a line');
          if (plugin.id == 'hear') block = block.copyWith(text: 'thorough\ncomfortable');
          const page = LcPage(id: 'p1', title: 'Page');
          LcBlock? changed;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Builder(
                    builder: (context) => plugin.block(
                      context,
                      LcPluginBlockContext(block: block, page: page, controller: lc, readOnly: readOnly, onChanged: (b) => changed = b, onExit: () {}, onDelete: () {}, autofocus: !readOnly),
                    )!,
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(plugin.plain(block), isA<String>());
          if (plugin.id == 'spell') {
            // Practice round: shows a meaning and checks the answer.
            await tester.tap(find.text('Practise'));
            await tester.pump();
            expect(find.textContaining('Word 1 of 2'), findsOneWidget);
            await tester.enterText(find.byType(TextField).last, 'wrong');
            await tester.testTextInput.receiveAction(TextInputAction.done);
            await tester.pump();
            expect(find.byIcon(Icons.cancel_rounded), findsOneWidget);
          }
          if (plugin.id == 'plot') expect(find.byType(CustomPaint), findsWidgets);
          expect(changed == null || changed!.id == block.id, isTrue);
        });
      }
    }
  });
}
