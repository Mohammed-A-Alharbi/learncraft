import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/ui/design/design.dart';

void main() {
  Future<ScrollController> pumpWide(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              child: HScroll(
                child: Row(children: [for (var i = 1; i <= 9; i++) SizedBox(width: 130, height: 60, child: Text('Column $i'))]),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester.widget<SingleChildScrollView>(find.byType(SingleChildScrollView)).controller!;
  }

  testWidgets('wide content scrolls sideways with a finger', (tester) async {
    final c = await pumpWide(tester);
    expect(c.position.maxScrollExtent, greaterThan(0));
    await tester.drag(find.text('Column 2'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(c.offset, greaterThan(200));
  });

  testWidgets('Shift + mouse wheel scrolls it sideways', (tester) async {
    final c = await pumpWide(tester);
    final at = tester.getCenter(find.byType(HScroll));
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendEventToBinding(mouse.hover(at));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(c.offset, greaterThan(0));
  });
}
