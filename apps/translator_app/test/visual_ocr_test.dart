import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/ocr_service.dart';
import 'package:lingora_ai/visual_ocr.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'GLM OCR uses a pinned GGUF and its matching vision component',
    () async {
      final files = await VisualOcrModel.load();
      expect(files.model.dependencies, [files.projector.id]);
      expect(files.model.promptTemplate, contains('{image}Text Recognition:'));
      expect(files.model.downloadUrl.pathSegments.last, 'GLM-OCR-Q8_0.gguf');
      expect(
        files.projector.downloadUrl.pathSegments.last,
        'mmproj-GLM-OCR-Q8_0.gguf',
      );
      expect(
        files.model.downloadUrl.pathSegments[3],
        files.projector.downloadUrl.pathSegments[3],
      );
    },
  );

  test('smart mode limits re-recognition to eight uncertain regions', () {
    final result = _result([
      _line(0, 0.8),
      for (var id = 1; id <= 9; id++) _line(id, 0.7),
    ]);
    expect(visualOcrRegions(result, OcrRecognitionMode.fast), isEmpty);
    expect(visualOcrRegions(result, OcrRecognitionMode.precise), result.lines);
    expect(
      visualOcrRegions(result, OcrRecognitionMode.smart),
      result.lines.sublist(1, 9),
    );
  });

  test('refinement keeps position and marks the source of corrected text', () {
    final original = _result([_line(0, 0.6), _line(1, 0.7)]);
    final result = applyVisualOcr(original, {
      '0': '  improved  ',
      '1': '  ',
      'unmatched': 'ignore',
    });
    expect(result.text, 'improved\noriginal');
    expect(result.lines[0].textModel, 'GLM-OCR');
    expect(result.lines[0].confidence, original.lines[0].confidence);
    expect(result.lines[0].points, same(original.lines[0].points));
    expect(result.lines[0].readingOrder, original.lines[0].readingOrder);
    expect(result.lines[0].angleDegrees, original.lines[0].angleDegrees);
    expect(result.lines[1], same(original.lines[1]));
    final shifted = result.offsetToImage(
      imageWidth: 500,
      imageHeight: 400,
      left: 11,
      top: 19,
    );
    expect(shifted.lines[0].left, original.lines[0].left + 11);
    expect(shifted.lines[0].top, original.lines[0].top + 19);
    expect(shifted.lines[0].textModel, 'GLM-OCR');
    expect(applyVisualOcr(original, {'unmatched': 'ignore'}), same(original));
  });
}

OcrResult _result(List<OcrLine> lines) => OcrResult(
  width: 300,
  height: 200,
  lines: lines,
  modelFamily: 'PP-OCR',
  modelVersion: 'v6',
  engine: 'ONNX Runtime',
);

OcrLine _line(int id, double confidence) => OcrLine(
  id: '$id',
  text: 'original',
  language: 'en',
  confidence: confidence,
  background: '#ffffff',
  points: const [
    OcrPoint(1, 2),
    OcrPoint(21, 3),
    OcrPoint(21, 12),
    OcrPoint(1, 11),
  ],
  angleDegrees: 3,
  readingOrder: id,
  paragraphIndex: 0,
  textDirection: 'ltr',
);
