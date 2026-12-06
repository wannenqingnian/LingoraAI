import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_processing/image_processing.dart';

void main() {
  testWidgets('region edits apply, cancel and restore independently', (
    tester,
  ) async {
    const original = Rect.fromLTWH(0.2, 0.25, 0.4, 0.4);
    var saved = original;
    Future<void> open() async {
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
    }

    Future<void> press(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final result = await showDialog<Rect>(
                  context: context,
                  builder: (_) => OcrRegionEditor(
                    image: const ColoredBox(color: Colors.white),
                    aspectRatio: 3,
                    angle: 0,
                    original: original,
                    initial: saved,
                  ),
                );
                if (result != null) saved = result;
              },
              child: const Text('编辑'),
            ),
          ),
        ),
      ),
    );

    await open();
    final region = find.descendant(
      of: find.byType(OcrRegionEditor),
      matching: find.byWidgetPredicate(
        (widget) => widget is GestureDetector && widget.onPanUpdate != null,
      ),
    );
    final drag = await tester.startGesture(tester.getCenter(region));
    await drag.moveBy(const Offset(25, 0));
    await drag.moveBy(const Offset(30, 0));
    await drag.moveBy(const Offset(20, 0));
    await drag.moveBy(const Offset(20, 0));
    await drag.up();
    await tester.pump();
    tester.widget<Slider>(find.byType(Slider).at(2)).onChanged!(0.3);
    await tester.pumpAndSettle();
    await press('应用调整');
    expect(saved.left, greaterThan(original.left));
    expect(saved.width, closeTo(0.3, 1e-10));
    final edited = saved;

    await open();
    await press('恢复原位置');
    await press('取消');
    expect(saved, edited);

    await open();
    await press('恢复原位置');
    await press('应用调整');
    expect(saved, original);
  });
}
