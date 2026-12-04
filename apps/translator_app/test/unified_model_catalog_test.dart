import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/model_catalog_repository.dart';
import 'package:lingora_ai/unified_model_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ModelCatalogPayload catalog;

  setUpAll(() async {
    catalog = await const ModelCatalogRepository().loadBundled();
  });

  test('bundled catalog covers all implemented Android model roles', () {
    expect(catalog.schemaVersion, 1);
    expect(
      catalog.models.map((model) => model.kind),
      containsAll([
        ModelKind.translation,
        ModelKind.ocrDetector,
        ModelKind.ocrRecognizer,
        ModelKind.ocrOrientation,
        ModelKind.asr,
        ModelKind.vad,
        ModelKind.tts,
        ModelKind.dictionary,
      ]),
    );
    expect(
      catalog.models
          .where((model) => model.verification == ModelVerification.verified)
          .every((model) => model.downloadUrl.scheme == 'https'),
      isTrue,
    );
  });

  test('dependency resolution installs dependencies before dependants', () {
    expect(catalog.resolveDependencies(['sensevoice-small-int8']), [
      'silero-vad',
      'sensevoice-small-int8',
    ]);
    expect(catalog.resolveDependencies(['vits-ljspeech-en-int8']), [
      'piper-en-us-lexicon',
      'vits-ljspeech-en-int8',
    ]);
  });

  test('dependency cycles are rejected', () {
    final invalid = ModelCatalogPayload(
      schemaVersion: 1,
      generatedAt: DateTime.utc(2026),
      models: [
        _model('a', dependencies: ['b']),
        _model('b', dependencies: ['a']),
      ],
      bundles: const [],
    );
    expect(
      () => invalid.resolveDependencies(['a']),
      throwsA(isA<FormatException>()),
    );
  });

  test('multiple bundles share one download for each model', () {
    final ids = catalog.resolveDependencies([
      for (final bundle in catalog.bundles) ...bundle.modelIds,
    ]);
    expect(ids, hasLength(ids.toSet().length));
    expect(ids.where((id) => id == 'hy-mt3-1.8b-q4-k-m'), hasLength(1));
    expect(
      ids.indexOf('piper-en-us-lexicon'),
      lessThan(ids.indexOf('vits-ljspeech-en-int8')),
    );
  });

  test('Ed25519 signature protects the canonical catalog payload', () async {
    final keyPair = await Ed25519().newKeyPair();
    final publicKey = await keyPair.extractPublicKey();
    final payload = catalog.toJson();
    final signature = await Ed25519().sign(
      utf8.encode(canonicalJson(payload)),
      keyPair: keyPair,
    );
    final signed = SignedModelCatalog.fromJson({
      'signature': base64Encode(signature.bytes),
      'payload': payload,
    });

    await signed.verify(base64Encode(publicKey.bytes));
    final tampered = SignedModelCatalog(
      signature: signed.signature,
      payload: ModelCatalogPayload(
        schemaVersion: catalog.schemaVersion,
        generatedAt: catalog.generatedAt.add(const Duration(seconds: 1)),
        models: catalog.models,
        bundles: catalog.bundles,
      ),
    );
    expect(
      () => tampered.verify(base64Encode(publicKey.bytes)),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'catalog updates retain and roll back the previous signed version',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'lingora-catalog-rollback-',
      );
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      });

      final keyPair = await Ed25519().newKeyPair();
      final publicKey = await keyPair.extractPublicKey();
      final first = await _signedCatalog(
        _catalogAt(catalog, DateTime.utc(2026, 1)),
        keyPair,
      );
      final second = await _signedCatalog(
        _catalogAt(catalog, DateTime.utc(2026, 2)),
        keyPair,
      );
      await first.verify(base64Encode(publicKey.bytes));
      await second.verify(base64Encode(publicKey.bytes));

      const repository = ModelCatalogRepository();
      await repository.saveLastGood(first);
      expect(
        await repository.canRollbackCatalog(
          publicKey: base64Encode(publicKey.bytes),
        ),
        isFalse,
      );

      await repository.saveLastGood(second);
      expect(
        await repository.canRollbackCatalog(
          publicKey: base64Encode(publicKey.bytes),
        ),
        isTrue,
      );
      final wrongKeyPair = await Ed25519().newKeyPair();
      final wrongPublicKey = await wrongKeyPair.extractPublicKey();
      await expectLater(
        repository.rollbackCatalog(
          publicKey: base64Encode(wrongPublicKey.bytes),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        (await repository.loadLastGood(
          publicKey: base64Encode(publicKey.bytes),
        ))!.payload.generatedAt,
        second.payload.generatedAt,
      );

      final rolledBack = await repository.rollbackCatalog(
        publicKey: base64Encode(publicKey.bytes),
      );
      expect(rolledBack.payload.generatedAt, first.payload.generatedAt);
      expect(
        (await repository.loadLastGood(
          publicKey: base64Encode(publicKey.bytes),
        ))!.payload.generatedAt,
        first.payload.generatedAt,
      );
      expect(
        await repository.canRollbackCatalog(
          publicKey: base64Encode(publicKey.bytes),
        ),
        isTrue,
      );

      final restored = await repository.rollbackCatalog(
        publicKey: base64Encode(publicKey.bytes),
      );
      expect(restored.payload.generatedAt, second.payload.generatedAt);
      expect(
        (await repository.loadLastGood(
          publicKey: base64Encode(publicKey.bytes),
        ))!.payload.generatedAt,
        second.payload.generatedAt,
      );
    },
  );

  test('catalog update discovery filters platform and release channel', () {
    final previous = ModelCatalogPayload(
      schemaVersion: 1,
      generatedAt: DateTime.utc(2026, 1),
      models: [
        _model('updated', version: '1'),
        _model('experimental', version: '1', stage: ModelStage.experimental),
        _model('ios-only', version: '1', platforms: const {'ios'}),
        _model('state-change', version: '1'),
      ],
      bundles: const [],
    );
    final current = ModelCatalogPayload(
      schemaVersion: 1,
      generatedAt: DateTime.utc(2026, 2),
      models: [
        _model('updated', version: '2'),
        _model('experimental', version: '2', stage: ModelStage.experimental),
        _model('ios-only', version: '2', platforms: const {'ios'}),
        _model(
          'new-candidate',
          version: '1',
          verification: ModelVerification.candidate,
        ),
        _model(
          'state-change',
          version: '1',
          verification: ModelVerification.candidate,
        ),
      ],
      bundles: const [],
    );

    final stable = discoverModelCatalogUpdates(
      previous: previous,
      current: current,
      platform: 'android',
      includeExperimental: false,
    );
    expect(stable, hasLength(3));
    expect(
      stable.map((update) => update.artifact.id),
      containsAll(['new-candidate', 'state-change', 'updated']),
    );
    expect(
      stable
          .firstWhere((update) => update.artifact.id == 'updated')
          .previousVersion,
      '1',
    );

    final all = discoverModelCatalogUpdates(
      previous: previous,
      current: current,
      platform: 'android',
      includeExperimental: true,
    );
    expect(all.map((update) => update.artifact.id), contains('experimental'));
    expect(
      all.map((update) => update.artifact.id),
      isNot(contains('ios-only')),
    );
  });
}

ModelCatalogPayload _catalogAt(
  ModelCatalogPayload source,
  DateTime generatedAt,
) => ModelCatalogPayload(
  schemaVersion: source.schemaVersion,
  generatedAt: generatedAt,
  models: source.models,
  bundles: source.bundles,
);

Future<SignedModelCatalog> _signedCatalog(
  ModelCatalogPayload payload,
  KeyPair keyPair,
) async {
  final signature = await Ed25519().sign(
    utf8.encode(canonicalJson(payload.toJson())),
    keyPair: keyPair,
  );
  return SignedModelCatalog(
    signature: base64Encode(signature.bytes),
    payload: payload,
  );
}

ModelArtifact _model(
  String id, {
  List<String> dependencies = const [],
  String version = '1',
  ModelStage stage = ModelStage.stable,
  ModelVerification verification = ModelVerification.verified,
  Set<String> platforms = const {'android'},
}) => ModelArtifact(
  id: id,
  name: id,
  kind: ModelKind.translation,
  publisher: 'test',
  version: version,
  architecture: 'test',
  runtime: 'test',
  format: 'test',
  quantization: 'none',
  parameterCount: 'test',
  sizeBytes: 1,
  downloadUrl: Uri.parse('https://example.com/$id'),
  sha256: List.filled(64, '0').join(),
  dependencies: dependencies,
  minimumEngineVersion: '1',
  recommendedMemoryBytes: 1,
  recommendedDevice: 'test',
  languages: const ['en'],
  capabilities: const ['test'],
  license: 'test',
  releaseDate: DateTime.utc(2026),
  projectUrl: Uri.parse('https://example.com'),
  changelog: 'test',
  platforms: platforms,
  stage: stage,
  verification: verification,
);
