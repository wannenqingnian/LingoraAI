import 'package:model_registry/model_registry.dart';

/// Unified OCR adapter contract decoupling PP-OCR, GLM-OCR, and future
/// visual OCR models (HunyuanOCR, MiniCPM-OCR, Surya) from UI/business logic.
abstract interface class OcrModelAdapter {
  String get architecture;
  bool get providesBoundingBoxes;
  bool supportsArtifact(ModelArtifact artifact);
}

final class PpOcrAdapter implements OcrModelAdapter {
  const PpOcrAdapter();

  @override
  String get architecture => 'PP-OCR';

  @override
  bool get providesBoundingBoxes => true;

  @override
  bool supportsArtifact(ModelArtifact artifact) =>
      (artifact.kind == ModelKind.ocrDetector ||
          artifact.kind == ModelKind.ocrRecognizer ||
          artifact.kind == ModelKind.ocrOrientation) &&
      artifact.architecture.toLowerCase().contains('pp-ocr');
}

final class GlmOcrAdapter implements OcrModelAdapter {
  const GlmOcrAdapter();

  @override
  String get architecture => 'GLM-OCR';

  @override
  bool get providesBoundingBoxes => false;

  @override
  bool supportsArtifact(ModelArtifact artifact) =>
      artifact.kind == ModelKind.aiOcr &&
      artifact.architecture.toLowerCase().contains('glm-ocr');
}

final class MultimodalVisualOcrAdapter implements OcrModelAdapter {
  const MultimodalVisualOcrAdapter(this.architecture);

  @override
  final String architecture;

  @override
  bool get providesBoundingBoxes => false;

  @override
  bool supportsArtifact(ModelArtifact artifact) =>
      artifact.kind == ModelKind.aiOcr &&
      artifact.architecture.toLowerCase().contains(architecture.toLowerCase());
}

final class OcrAdapterRegistry {
  const OcrAdapterRegistry({
    this.adapters = const [
      PpOcrAdapter(),
      GlmOcrAdapter(),
      MultimodalVisualOcrAdapter('HunyuanOCR'),
      MultimodalVisualOcrAdapter('MiniCPM-OCR'),
      MultimodalVisualOcrAdapter('Surya'),
    ],
  });

  final List<OcrModelAdapter> adapters;

  OcrModelAdapter? resolve(ModelArtifact artifact) {
    for (final adapter in adapters) {
      if (adapter.supportsArtifact(artifact)) return adapter;
    }
    return null;
  }
}
