import 'package:model_registry/model_registry.dart';

/// Unified ASR model adapter contract so SenseVoice, Whisper, Qwen3-ASR,
/// Zipformer, and future architectures share a single dispatch surface.
abstract interface class AsrModelAdapter {
  String get architecture;
  bool get isStreaming;
  bool supportsArtifact(ModelArtifact artifact);
}

final class SenseVoiceAsrAdapter implements AsrModelAdapter {
  const SenseVoiceAsrAdapter();

  @override
  String get architecture => 'SenseVoice';

  @override
  bool get isStreaming => false;

  @override
  bool supportsArtifact(ModelArtifact artifact) =>
      artifact.kind == ModelKind.asr &&
      artifact.architecture.toLowerCase().contains('sensevoice');
}

final class ZipformerStreamingAsrAdapter implements AsrModelAdapter {
  const ZipformerStreamingAsrAdapter();

  @override
  String get architecture => 'Zipformer Transducer';

  @override
  bool get isStreaming => true;

  @override
  bool supportsArtifact(ModelArtifact artifact) =>
      artifact.kind == ModelKind.asr &&
      artifact.architecture.toLowerCase().contains('zipformer');
}

final class WhisperAsrAdapter implements AsrModelAdapter {
  const WhisperAsrAdapter();

  @override
  String get architecture => 'Whisper';

  @override
  bool get isStreaming => false;

  @override
  bool supportsArtifact(ModelArtifact artifact) =>
      artifact.kind == ModelKind.asr &&
      artifact.architecture.toLowerCase().contains('whisper');
}

final class Qwen3AsrAdapter implements AsrModelAdapter {
  const Qwen3AsrAdapter();

  @override
  String get architecture => 'Qwen3-ASR';

  @override
  bool get isStreaming => false;

  @override
  bool supportsArtifact(ModelArtifact artifact) =>
      artifact.kind == ModelKind.asr &&
      artifact.architecture.toLowerCase().contains('qwen3-asr');
}

final class AsrAdapterRegistry {
  const AsrAdapterRegistry({
    this.adapters = const [
      SenseVoiceAsrAdapter(),
      ZipformerStreamingAsrAdapter(),
      WhisperAsrAdapter(),
      Qwen3AsrAdapter(),
    ],
  });

  final List<AsrModelAdapter> adapters;

  AsrModelAdapter? resolve(ModelArtifact artifact) {
    for (final adapter in adapters) {
      if (adapter.supportsArtifact(artifact)) return adapter;
    }
    return null;
  }
}
