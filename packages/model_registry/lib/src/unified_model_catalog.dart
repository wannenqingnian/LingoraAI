import 'dart:convert';

import 'package:cryptography/cryptography.dart';

enum ModelKind {
  translation,
  ocrDetector,
  ocrRecognizer,
  ocrOrientation,
  aiOcr,
  documentLayout,
  asr,
  tts,
  vad,
  languageDetection,
  audioDenoise,
  punctuation,
  imageInpainting,
  font,
  dictionary,
  voice,
}

enum ModelStage { stable, experimental }

enum ModelVerification { candidate, verified, deprecated }

class ModelArtifact {
  const ModelArtifact({
    required this.id,
    required this.name,
    required this.kind,
    required this.publisher,
    required this.version,
    required this.architecture,
    required this.runtime,
    required this.format,
    required this.quantization,
    required this.parameterCount,
    required this.sizeBytes,
    required this.downloadUrl,
    this.mirrorUrls = const [],
    required this.sha256,
    required this.dependencies,
    required this.minimumEngineVersion,
    required this.recommendedMemoryBytes,
    required this.recommendedDevice,
    required this.languages,
    required this.capabilities,
    required this.license,
    required this.releaseDate,
    required this.projectUrl,
    required this.changelog,
    required this.platforms,
    required this.stage,
    required this.verification,
    this.inferenceParameters = const {},
    this.promptTemplate,
  });

  final String id;
  final String name;
  final ModelKind kind;
  final String publisher;
  final String version;
  final String architecture;
  final String runtime;
  final String format;
  final String quantization;
  final String parameterCount;
  final int sizeBytes;
  final Uri downloadUrl;
  final List<Uri> mirrorUrls;
  final String sha256;
  final List<String> dependencies;
  final String minimumEngineVersion;
  final int recommendedMemoryBytes;
  final String recommendedDevice;
  final List<String> languages;
  final List<String> capabilities;
  final Map<String, Object?> inferenceParameters;
  final String? promptTemplate;
  final String license;
  final DateTime releaseDate;
  final Uri projectUrl;
  final String changelog;
  final Set<String> platforms;
  final ModelStage stage;
  final ModelVerification verification;

  factory ModelArtifact.fromJson(Map<String, dynamic> json) {
    return ModelArtifact(
      id: _string(json, 'id'),
      name: _string(json, 'name'),
      kind: ModelKind.values.byName(_string(json, 'kind')),
      publisher: _string(json, 'publisher'),
      version: _string(json, 'version'),
      architecture: _string(json, 'architecture'),
      runtime: _string(json, 'runtime'),
      format: _string(json, 'format'),
      quantization: _string(json, 'quantization'),
      parameterCount: _string(json, 'parameterCount'),
      sizeBytes: json['sizeBytes'] as int,
      downloadUrl: Uri.parse(_string(json, 'downloadUrl')),
      mirrorUrls: List.unmodifiable([
        for (final raw in (json['mirrorUrls'] as List?)?.cast<String>() ?? const <String>[])
          Uri.parse(raw),
      ]),
      sha256: _string(json, 'sha256'),
      dependencies: (json['dependencies'] as List).cast<String>(),
      minimumEngineVersion: _string(json, 'minimumEngineVersion'),
      recommendedMemoryBytes: json['recommendedMemoryBytes'] as int,
      recommendedDevice: _string(json, 'recommendedDevice'),
      languages: (json['languages'] as List).cast<String>(),
      capabilities: (json['capabilities'] as List).cast<String>(),
      inferenceParameters: Map<String, Object?>.unmodifiable(
        (json['inferenceParameters'] as Map?)?.cast() ?? const {},
      ),
      promptTemplate: json['promptTemplate'] as String?,
      license: _string(json, 'license'),
      releaseDate: DateTime.parse(_string(json, 'releaseDate')),
      projectUrl: Uri.parse(_string(json, 'projectUrl')),
      changelog: _string(json, 'changelog'),
      platforms: Set.unmodifiable((json['platforms'] as List).cast<String>()),
      stage: ModelStage.values.byName(_string(json, 'stage')),
      verification: ModelVerification.values.byName(
        _string(json, 'verification'),
      ),
    );
  }

  bool supportsPlatform(String platform) => platforms.contains(platform);

  /// Returns deduplicated HTTPS download URLs ordered by [mirrorPreference]
  /// (`auto`, `huggingface`, `modelscope`, `hfMirror`, `custom`) with automatic
  /// fallback across all remaining mirrors.
  List<Uri> downloadCandidates({String mirrorPreference = 'auto'}) {
    final all = <Uri>[downloadUrl, ...mirrorUrls];
    if (downloadUrl.host == 'huggingface.co') {
      final derived = downloadUrl.replace(host: 'hf-mirror.com');
      if (!all.contains(derived)) all.add(derived);
    }
    final unique = <Uri>[];
    for (final uri in all) {
      if (!unique.contains(uri)) unique.add(uri);
    }
    if (mirrorPreference == 'auto' || unique.length <= 1) {
      return List.unmodifiable(unique);
    }
    bool matches(Uri uri) => switch (mirrorPreference) {
      'huggingface' => uri.host.contains('huggingface.co'),
      'modelscope' => uri.host.contains('modelscope.cn'),
      'hfMirror' => uri.host.contains('hf-mirror.com'),
      'custom' =>
        !uri.host.contains('huggingface.co') &&
            !uri.host.contains('modelscope.cn') &&
            !uri.host.contains('hf-mirror.com') &&
            !uri.host.contains('github.com'),
      _ => false,
    };
    final preferred = unique.where(matches).toList();
    final rest = unique.where((u) => !matches(u)).toList();
    return List.unmodifiable([...preferred, ...rest]);
  }
}

class ModelBundle {
  const ModelBundle({
    required this.id,
    required this.name,
    required this.languages,
    required this.capabilities,
    required this.modelIds,
  });

  final String id;
  final String name;
  final List<String> languages;
  final List<String> capabilities;
  final List<String> modelIds;

  factory ModelBundle.fromJson(Map<String, dynamic> json) => ModelBundle(
    id: _string(json, 'id'),
    name: _string(json, 'name'),
    languages: (json['languages'] as List).cast<String>(),
    capabilities: (json['capabilities'] as List).cast<String>(),
    modelIds: (json['modelIds'] as List).cast<String>(),
  );
}

class ModelCatalogPayload {
  const ModelCatalogPayload({
    required this.schemaVersion,
    required this.generatedAt,
    required this.models,
    required this.bundles,
  });

  final int schemaVersion;
  final DateTime generatedAt;
  final List<ModelArtifact> models;
  final List<ModelBundle> bundles;

  factory ModelCatalogPayload.fromJson(Map<String, dynamic> json) {
    final models = json['models'];
    final bundles = json['bundles'];
    if (models is! List || bundles is! List) {
      throw const FormatException('模型目录缺少 models 或 bundles。');
    }
    if (models.length > 4096 || bundles.length > 512) {
      throw const FormatException('模型目录条目超过安全上限。');
    }
    return ModelCatalogPayload(
      schemaVersion: json['schemaVersion'] as int,
      generatedAt: DateTime.parse(_string(json, 'generatedAt')),
      models: List.unmodifiable([
        for (final model in models)
          ModelArtifact.fromJson((model as Map).cast()),
      ]),
      bundles: List.unmodifiable([
        for (final bundle in bundles)
          ModelBundle.fromJson((bundle as Map).cast()),
      ]),
    );
  }

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'generatedAt': generatedAt.toUtc().toIso8601String(),
    'models': [
      for (final model in models)
        {
          'id': model.id,
          'name': model.name,
          'kind': model.kind.name,
          'publisher': model.publisher,
          'version': model.version,
          'architecture': model.architecture,
          'runtime': model.runtime,
          'format': model.format,
          'quantization': model.quantization,
          'parameterCount': model.parameterCount,
          'sizeBytes': model.sizeBytes,
          'downloadUrl': model.downloadUrl.toString(),
          if (model.mirrorUrls.isNotEmpty)
            'mirrorUrls': [for (final m in model.mirrorUrls) m.toString()],
          'sha256': model.sha256,
          'dependencies': model.dependencies,
          'minimumEngineVersion': model.minimumEngineVersion,
          'recommendedMemoryBytes': model.recommendedMemoryBytes,
          'recommendedDevice': model.recommendedDevice,
          'languages': model.languages,
          'capabilities': model.capabilities,
          'inferenceParameters': model.inferenceParameters,
          'promptTemplate': model.promptTemplate,
          'license': model.license,
          'releaseDate': model.releaseDate.toUtc().toIso8601String(),
          'projectUrl': model.projectUrl.toString(),
          'changelog': model.changelog,
          'platforms': model.platforms.toList()..sort(),
          'stage': model.stage.name,
          'verification': model.verification.name,
        },
    ],
    'bundles': [
      for (final bundle in bundles)
        {
          'id': bundle.id,
          'name': bundle.name,
          'languages': bundle.languages,
          'capabilities': bundle.capabilities,
          'modelIds': bundle.modelIds,
        },
    ],
  };

  List<String> resolveDependencies(Iterable<String> requestedIds) {
    final byId = {for (final model in models) model.id: model};
    final ordered = <String>[];
    final visiting = <String>{};
    final visited = <String>{};

    void visit(String id) {
      if (visited.contains(id)) return;
      if (!visiting.add(id)) {
        throw FormatException('模型依赖存在循环：$id。');
      }
      final model = byId[id];
      if (model == null) throw FormatException('缺少模型依赖：$id。');
      for (final dependency in model.dependencies) {
        visit(dependency);
      }
      visiting.remove(id);
      visited.add(id);
      ordered.add(id);
    }

    for (final id in requestedIds) {
      visit(id);
    }
    return List.unmodifiable(ordered);
  }
}

typedef ModelCatalogUpdate = ({
  ModelArtifact artifact,
  String? previousVersion,
  String? previousSha256,
});

List<ModelCatalogUpdate> discoverModelCatalogUpdates({
  required ModelCatalogPayload previous,
  required ModelCatalogPayload current,
  required String platform,
  required bool includeExperimental,
}) {
  final previousById = {for (final model in previous.models) model.id: model};
  final updates = <ModelCatalogUpdate>[];
  for (final artifact in current.models) {
    if (!artifact.supportsPlatform(platform)) continue;
    if (artifact.stage == ModelStage.experimental && !includeExperimental) {
      continue;
    }
    if (artifact.verification == ModelVerification.deprecated) continue;
    final old = previousById[artifact.id];
    if (old != null &&
        old.version == artifact.version &&
        old.sha256 == artifact.sha256 &&
        old.stage == artifact.stage &&
        old.verification == artifact.verification) {
      continue;
    }
    updates.add((
      artifact: artifact,
      previousVersion: old?.version,
      previousSha256: old?.sha256,
    ));
  }
  updates.sort((left, right) {
    final releaseOrder = right.artifact.releaseDate.compareTo(
      left.artifact.releaseDate,
    );
    return releaseOrder != 0
        ? releaseOrder
        : left.artifact.id.compareTo(right.artifact.id);
  });
  return List.unmodifiable(updates);
}

class SignedModelCatalog {
  const SignedModelCatalog({required this.signature, required this.payload});

  final String signature;
  final ModelCatalogPayload payload;

  factory SignedModelCatalog.fromJson(Map<String, dynamic> json) {
    final signature = _string(json, 'signature');
    final payload = json['payload'];
    if (payload is! Map) throw const FormatException('签名模型目录缺少 payload。');
    return SignedModelCatalog(
      signature: signature,
      payload: ModelCatalogPayload.fromJson(payload.cast()),
    );
  }

  Future<void> verify(String publicKeyBase64) async {
    final keyBytes = base64Decode(publicKeyBase64);
    final signatureBytes = base64Decode(signature);
    if (keyBytes.length != 32 || signatureBytes.length != 64) {
      throw const FormatException('模型目录签名密钥或签名长度无效。');
    }
    final valid = await Ed25519().verify(
      utf8.encode(canonicalJson(payload.toJson())),
      signature: Signature(
        signatureBytes,
        publicKey: SimplePublicKey(keyBytes, type: KeyPairType.ed25519),
      ),
    );
    if (!valid) throw const FormatException('模型目录 Ed25519 签名校验失败。');
  }
}

String canonicalJson(Object? value) => jsonEncode(_canonicalize(value));

Object? _canonicalize(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((key) => key.toString()).toList()..sort();
    return {for (final key in keys) key: _canonicalize(value[key])};
  }
  if (value is Iterable) {
    return [for (final item in value) _canonicalize(item)];
  }
  return value;
}

String _string(Map<dynamic, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('模型目录字段 $key 无效。');
  }
  return value;
}
