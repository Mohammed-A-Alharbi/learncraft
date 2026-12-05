import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/features/learncraft/lc_theme.dart';
import 'package:learncraft/ui/design/design.dart';

/// Every theme, light and dark: text must stand clear of what it sits on.
/// 4.5 is the WCAG level for body text; muted text gets 3.5 (it is
/// secondary, and set at 12 px or more).
void main() {
  final palettes = <Palette>[
    Palette.calm,
    Palette.calmDark,
    for (final t in lcThemes)
      if (t.palette != null) t.palette!,
  ];

  for (final p in palettes) {
    test('${p.id}: text reads on every surface', () {
      final problems = <String>[];
      void need(String what, Color fg, Color bg, double min) {
        final c = Palette.contrast(fg, bg);
        if (c < min) problems.add('$what ${c.toStringAsFixed(2)} < $min');
      }

      for (final (name, bg) in [('bg', p.bg), ('surface', p.surface), ('field', p.field)]) {
        need('ink on $name', p.ink, bg, 7);
        need('mute on $name', p.mute, bg, 3.5);
      }
      need('onInk on ink (selected chips, buttons)', p.onInk, p.ink, 4.5);
      for (var i = 0; i < p.gradients.length; i++) {
        need('text on accent shade $i', Palette.on(p.gradients[i][1]), p.gradients[i][1], 3);
      }
      for (final (name, g) in [('error', p.error), ('success', p.success), ('warning', p.warning)]) {
        need('text on $name', Palette.on(g[1]), g[1], 3);
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  }

  test('Palette.on picks dark text on light fills and white on dark ones', () {
    expect(Palette.on(const Color(0xFFFFE066)), isNot(Colors.white), reason: 'yellow');
    expect(Palette.on(const Color(0xFF8FD3FF)), isNot(Colors.white), reason: 'sky');
    expect(Palette.on(const Color(0xFF2B2B2B)), Colors.white);
    expect(Palette.on(const Color(0xFFC4472F)), Colors.white, reason: 'the default coral');
  });

  for (final p in [Palette.calm, Palette.calmDark]) {
    testWidgets('${p.id}: a selected chip has light text on its dark fill (and the reverse)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(p, 'Inter'),
          home: Scaffold(
            body: Row(
              children: [
                ChoiceChip(label: const Text('On'), selected: true, onSelected: (_) {}),
                ChoiceChip(label: const Text('Off'), selected: false, onSelected: (_) {}),
                FilterChip(label: const Text('Filter'), selected: true, onSelected: (_) {}),
              ],
            ),
          ),
        ),
      );
      Color textOf(String s) => tester.renderObject<RenderParagraph>(find.text(s)).text.style!.color!;
      expect(Palette.contrast(textOf('On'), p.ink), greaterThanOrEqualTo(4.5));
      expect(Palette.contrast(textOf('Filter'), p.ink), greaterThanOrEqualTo(4.5));
      expect(Palette.contrast(textOf('Off'), p.field), greaterThanOrEqualTo(4.5));
    });
  }
}
