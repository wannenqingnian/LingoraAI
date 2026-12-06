import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_processing/image_processing.dart';

void main() {
  OcrLayoutItem box(
    int index,
    String text,
    double left,
    double top,
    double right,
    double bottom, {
    double angle = 0,
    String dir = 'ltr',
  }) => OcrLayoutItem(
    index: index,
    text: text,
    points: [
      Offset(left, top),
      Offset(right, top),
      Offset(right, bottom),
      Offset(left, bottom),
    ],
    angleDegrees: angle,
    textDirection: dir,
  );

  test('OcrLayoutEngine orders 2-column document with header and footer', () {
    final items = [
      // Interleaved top-to-bottom raw detector output:
      box(0, 'Full Width Title', 40, 20, 960, 70),
      box(1, 'Right Col Line 1', 540, 120, 940, 160),
      box(2, 'Left Col Line 1', 40, 125, 440, 165),
      box(3, 'Right Col Line 2', 540, 200, 940, 240),
      box(4, 'Left Col Line 2', 40, 205, 440, 245),
      box(5, 'Full Width Footer', 50, 880, 950, 920),
    ];

    final ordered = OcrLayoutEngine.orderMultiColumn(items, imageWidth: 1000);
    expect(ordered, [0, 2, 4, 1, 3, 5]);
  });

  test('OcrLayoutEngine detects vertical CJK and rotated text boxes', () {
    final verticalCjk = box(0, '縦書き文章', 100, 50, 140, 310);
    final horizontalEn = box(1, 'Hello World', 100, 50, 360, 90);
    final explicitVertical = box(2, 'Menu', 10, 10, 80, 50, dir: 'vertical');

    expect(OcrLayoutEngine.isVertical(verticalCjk), isTrue);
    expect(OcrLayoutEngine.isVertical(horizontalEn), isFalse);
    expect(OcrLayoutEngine.isVertical(explicitVertical), isTrue);
  });

  test('OcrLayoutEngine computes non-identity matrix for skewed perspective quad', () {
    final skewed = [
      const Offset(100, 100),
      const Offset(300, 140),
      const Offset(290, 220),
      const Offset(80, 175),
    ];
    final matrix = OcrLayoutEngine.computeQuadMatrix(skewed);
    expect(matrix.isIdentity(), isFalse);
  });

  test('OcrLayoutEngine chooses contrasting ink for light vs dark background', () {
    final onLight = OcrLayoutEngine.adaptiveTextStyle(const Color(0xFFF5F5F5));
    final onDark = OcrLayoutEngine.adaptiveTextStyle(const Color(0xFF1A1F2B));
    expect(onLight.ink.computeLuminance(), lessThan(0.2));
    expect(onDark.ink.computeLuminance(), greaterThan(0.8));
  });

  test('OpenCvImageService returns safe fallback on non-Android host', () async {
    const service = OpenCvImageService();
    expect(await service.isAvailable(), isFalse);
    final result = await service.inpaintRegions(
      image: File('missing.png'),
      polygons: const [
        [(x: 0, y: 0), (x: 10, y: 0), (x: 10, y: 10), (x: 0, y: 10)],
      ],
      output: File('out.png'),
    );
    expect(result, isNull);
    final enhanced = await service.enhanceForOcr(
      image: File('missing.png'),
      output: File('enhanced.png'),
    );
    expect(enhanced, isNull);
  });

  test('OcrEnhancementResult parses native metrics and summarizes steps', () {
    final parsed = OcrEnhancementResult.fromMap({
      'outputPath': '/tmp/enhanced.png',
      'enhanced': true,
      'scaleFactor': 1.75,
      'sharpnessScore': 18.4,
      'meanLuma': 64.2,
      'contrastStd': 29.5,
      'isBlurry': true,
      'isSeverelyBlurry': true,
      'appliedSteps': ['upscale', 'clahe', 'denoise_sharpen'],
    });
    expect(parsed, isNotNull);
    expect(parsed!.enhanced, isTrue);
    expect(parsed.scaleFactor, closeTo(1.75, 0.001));
    expect(parsed.isBlurry, isTrue);
    expect(parsed.isSeverelyBlurry, isTrue);
    expect(parsed.describeStepsZh(), '分辨率放大 + 光照校正 + 去噪锐化');
  });
}
