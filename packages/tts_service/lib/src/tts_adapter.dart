import 'package:model_registry/model_registry.dart';

/// Unified TTS model adapter contract covering VITS/Piper, Supertonic,
/// Kokoro, Matcha, and platform fallback voices.
abstract interface class TtsModelAdapter {
  String get architecture;
  bool get requiresNetwork;
  bool supportsArtifact(ModelArtifact artifact);
}

final class VitsTtsAdapter implements TtsModelAdapter {
  const VitsTtsAdapter();

  @override
  String get architecture => 'VITS';

  @override
  bool get requiresNetwork => false;

  @override
  bool supportsArtifact(ModelArtifact artifact) =>
      artifact.kind == ModelKind.tts &&
      (artifact.architecture.toLowerCase().contains('vits') ||
          artifact.architecture.toLowerCase().contains('piper'));
}

final class SupertonicTtsAdapter implements TtsModelAdapter {
  const SupertonicTtsAdapter();

  @override
  String get architecture => 'Supertonic 3';

  @override
  bool get requiresNetwork => false;

  @override
  bool supportsArtifact(ModelArtifact artifact) =>
      artifact.kind == ModelKind.tts &&
      artifact.architecture.toLowerCase().contains('supertonic');
}

final class KokoroTtsAdapter implements TtsModelAdapter {
  const KokoroTtsAdapter();

  @override
  String get architecture => 'Kokoro';

  @override
  bool get requiresNetwork => false;

  @override
  bool supportsArtifact(ModelArtifact artifact) =>
      artifact.kind == ModelKind.tts &&
      artifact.architecture.toLowerCase().contains('kokoro');
}

final class MatchaTtsAdapter implements TtsModelAdapter {
  const MatchaTtsAdapter();

  @override
  String get architecture => 'Matcha';

  @override
  bool get requiresNetwork => false;

  @override
  bool supportsArtifact(ModelArtifact artifact) =>
      artifact.kind == ModelKind.tts &&
      artifact.architecture.toLowerCase().contains('matcha');
}

final class PlatformTtsAdapter implements TtsModelAdapter {
  const PlatformTtsAdapter();

  @override
  String get architecture => 'platform';

  @override
  bool get requiresNetwork => false;

  @override
  bool supportsArtifact(ModelArtifact artifact) =>
      artifact.kind == ModelKind.tts && artifact.runtime == 'platform';
}

final class TtsAdapterRegistry {
  const TtsAdapterRegistry({
    this.adapters = const [
      VitsTtsAdapter(),
      SupertonicTtsAdapter(),
      KokoroTtsAdapter(),
      MatchaTtsAdapter(),
      PlatformTtsAdapter(),
    ],
  });

  final List<TtsModelAdapter> adapters;

  TtsModelAdapter? resolve(ModelArtifact artifact) {
    for (final adapter in adapters) {
      if (adapter.supportsArtifact(artifact)) return adapter;
    }
    return null;
  }
}
