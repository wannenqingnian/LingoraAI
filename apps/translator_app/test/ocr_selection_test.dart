import 'package:flutter_test/flutter_test.dart';
import 'package:ocr_service/ocr_service.dart';

void main() {
  test(
    'cropped result retains its line metadata in full image coordinates',
    () {
      const result = OcrResult(
        width: 180,
        height: 60,
        modelFamily: 'PP-OCR',
        modelVersion: '6',
        engine: 'ONNX',
        lines: [
          OcrLine(
            id: 'crop-line',
            text: 'Selected line',
            language: 'en',
            confidence: 0.91,
            background: '#ffffff',
            points: [
              OcrPoint(5, 6),
              OcrPoint(115, 6),
              OcrPoint(115, 36),
              OcrPoint(5, 36),
            ],
            angleDegrees: 0,
            readingOrder: 1,
            paragraphIndex: 0,
            textDirection: 'ltr',
          ),
        ],
      );
      final full = result.offsetToImage(
        imageWidth: 600,
        imageHeight: 400,
        left: 220,
        top: 150,
      );
      final line = full.lines.single;
      expect((full.width, full.height), (600, 400));
      expect(
        (line.left, line.top, line.right, line.bottom),
        (225, 156, 335, 186),
      );
      expect(line.confidence, result.lines.single.confidence);
      expect(full.text, result.text);
      expect(result.lines.single.left, 5);
    },
  );
}
