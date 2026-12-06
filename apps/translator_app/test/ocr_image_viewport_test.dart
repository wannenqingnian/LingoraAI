import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_processing/image_processing.dart';

void main() {
  testWidgets('comparison changes preview pixels without changing export', (
    tester,
  ) async {
    final controller = TransformationController();
    addTearDown(controller.dispose);
    final previewKey = GlobalKey();
    final captureKey = GlobalKey();
    Future<(int, int)> edges(GlobalKey key) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      final image = await boundary.toImage();
      try {
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        return (data.getUint32(0), data.getUint32((image.width - 1) * 4));
      } finally {
        image.dispose();
      }
    }

    for (final (fraction, expected) in [
      (0.0, (0x0000ffff, 0x0000ffff)),
      (0.5, (0xff0000ff, 0x0000ffff)),
      (1.0, (0xff0000ff, 0xff0000ff)),
    ]) {
      await tester.pumpWidget(
        Center(
          child: SizedBox(
            width: 200,
            height: 100,
            child: RepaintBoundary(
              key: previewKey,
              child: OcrImageViewport(
                controller: controller,
                captureKey: captureKey,
                originalFraction: fraction,
                original: const ColoredBox(color: Color(0xffff0000)),
                child: const ColoredBox(color: Color(0xff0000ff)),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        expect(await edges(previewKey), expected);
        expect(await edges(captureKey), (0x0000ffff, 0x0000ffff));
      });
    }
  });

  testWidgets(
    'pinch zoom keeps region taps aligned and exports the full image',
    (tester) async {
      final controller = TransformationController();
      addTearDown(controller.dispose);
      final captureKey = GlobalKey();
      final regionKey = GlobalKey();
      var regionTapped = false;
      await tester.pumpWidget(
        Center(
          child: SizedBox(
            width: 200,
            height: 100,
            child: OcrImageViewport(
              controller: controller,
              captureKey: captureKey,
              child: Row(
                textDirection: TextDirection.ltr,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Expanded(child: ColoredBox(color: Color(0xffff0000))),
                  Expanded(
                    child: GestureDetector(
                      key: regionKey,
                      onTap: () => regionTapped = true,
                      child: const ColoredBox(color: Color(0xff0000ff)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byKey(captureKey));
      final left = await tester.startGesture(center - const Offset(20, 0));
      final right = await tester.startGesture(center + const Offset(20, 0));
      await left.moveTo(center - const Offset(36, 0));
      await right.moveTo(center + const Offset(36, 0));
      await left.moveTo(center - const Offset(56, 0));
      await right.moveTo(center + const Offset(56, 0));
      await left.up();
      await right.up();
      await tester.pumpAndSettle();
      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1));

      final visibleRegion = tester
          .getRect(find.byKey(regionKey))
          .intersect(tester.getRect(find.byType(OcrImageViewport)));
      expect(visibleRegion.isEmpty, isFalse);
      await tester.tapAt(visibleRegion.center);
      expect(regionTapped, isTrue);

      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(captureKey),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          expect((image.width, image.height), (200, 100));
          final pixels = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          expect(pixels.getUint32(0), 0xff0000ff);
          expect(pixels.getUint32((image.width - 1) * 4), 0x0000ffff);
        } finally {
          image.dispose();
        }
      });
    },
  );
}
