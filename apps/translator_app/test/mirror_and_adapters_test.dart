import 'dart:convert';
import 'dart:io';

import 'package:asr_service/asr_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:model_manager/model_manager.dart';
import 'package:model_registry/model_registry.dart';
import 'package:ocr_service/ocr_service.dart';
import 'package:tts_service/tts_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ModelArtifact derives hf-mirror and orders candidates by preference', () {
    final artifact = ModelArtifact(
      id: 'hy-mt3-1.8b-q8-0',
      name: 'Hy-MT3 1.8B Q8_0',
      kind: ModelKind.translation,
      publisher: 'Tencent',
      version: '1',
      architecture: 'Hy-MT3',
      runtime: 'llama.cpp',
      format: 'gguf',
      quantization: 'Q8_0',
      parameterCount: '1.8B',
      sizeBytes: 100,
      downloadUrl: Uri.parse(
        'https://huggingface.co/tencent/Hy-MT3-1.8B-GGUF/resolve/main/a.gguf',
      ),
      mirrorUrls: [
        Uri.parse('https://www.modelscope.cn/models/tencent/a.gguf'),
        Uri.parse('https://cdn.example.org/models/a.gguf'),
      ],
      sha256: '0' * 64,
      dependencies: const [],
      minimumEngineVersion: 'v1.1.0',
      recommendedMemoryBytes: 0,
      recommendedDevice: 'test',
      languages: const ['zh', 'en'],
      capabilities: const ['text-translation'],
      license: 'Apache-2.0',
      releaseDate: DateTime.utc(2026, 1, 1),
      projectUrl: Uri.parse('https://github.com/Tencent-Hunyuan/Hy-MT3'),
      changelog: 'test',
      platforms: const {'android'},
      stage: ModelStage.stable,
      verification: ModelVerification.verified,
    );

    final hfMirror = artifact.downloadCandidates(mirrorPreference: 'hfMirror');
    expect(hfMirror.first.host, 'hf-mirror.com');
    expect(hfMirror.length, 4);

    final modelScope = artifact.downloadCandidates(mirrorPreference: 'modelscope');
    expect(modelScope.first.host, 'www.modelscope.cn');

    final custom = artifact.downloadCandidates(mirrorPreference: 'custom');
    expect(custom.first.host, 'cdn.example.org');
  });

  test('Bundled catalog resolves ASR, TTS, and OCR adapters cleanly', () async {
    final catalog = await const ModelCatalogRepository().loadBundled();
    const asrRegistry = AsrAdapterRegistry();
    const ttsRegistry = TtsAdapterRegistry();
    const ocrRegistry = OcrAdapterRegistry();

    final qwenAsr = catalog.models.firstWhere((m) => m.id == 'qwen3-asr-0.6b-int8');
    expect(asrRegistry.resolve(qwenAsr), isA<Qwen3AsrAdapter>());

    final kokoro = catalog.models.firstWhere((m) => m.id == 'kokoro-int8-multi-lang-v1-1');
    expect(ttsRegistry.resolve(kokoro), isA<KokoroTtsAdapter>());

    final matcha = catalog.models.firstWhere((m) => m.id == 'matcha-icefall-zh-en');
    expect(ttsRegistry.resolve(matcha), isA<MatchaTtsAdapter>());

    final glmOcr = catalog.models.firstWhere((m) => m.id == 'glm-ocr-q8');
    expect(ocrRegistry.resolve(glmOcr), isA<GlmOcrAdapter>());

    final hyQ8 = catalog.models.firstWhere((m) => m.id == 'hy-mt3-1.8b-q8-0');
    expect(hyQ8.quantization, 'Q8_0');
    expect(hyQ8.verification, ModelVerification.verified);
  });

  test('sign_catalog.dart generates Ed25519 keys, signs, and verifies bundled catalog', () async {
    final temp = await Directory.systemTemp.createTemp('lingora_sign_test_');
    try {
      final repoRoot = Directory.current.parent.parent.path;
      final script = '$repoRoot${Platform.pathSeparator}scripts${Platform.pathSeparator}model_sync${Platform.pathSeparator}sign_catalog.dart';
      final catalogPath = '$repoRoot${Platform.pathSeparator}apps${Platform.pathSeparator}translator_app${Platform.pathSeparator}assets${Platform.pathSeparator}model_catalog.json';

      final keygen = await Process.run(
        'dart',
        ['run', script, '--keygen'],
        runInShell: Platform.isWindows,
      );
      expect(keygen.exitCode, 0, reason: keygen.stderr.toString());
      final keys = jsonDecode(keygen.stdout as String) as Map<String, dynamic>;
      final pubKey = keys['publicKey'] as String;
      final privSeed = keys['privateKeySeed'] as String;

      final signedPath = '${temp.path}${Platform.pathSeparator}signed.json';
      final sign = await Process.run(
        'dart',
        [
          'run',
          script,
          '--sign',
          '--input',
          catalogPath,
          '--private-key',
          privSeed,
          '--output',
          signedPath,
        ],
        runInShell: Platform.isWindows,
      );
      expect(sign.exitCode, 0, reason: sign.stderr.toString());

      final verify = await Process.run(
        'dart',
        [
          'run',
          script,
          '--verify',
          '--input',
          signedPath,
          '--public-key',
          pubKey,
        ],
        runInShell: Platform.isWindows,
      );
      expect(verify.exitCode, 0, reason: verify.stderr.toString());

      // Also verify directly with ModelCatalogRepository!
      final repo = const ModelCatalogRepository();
      final verified = await repo.verifyRemote(
        await File(signedPath).readAsString(),
        publicKey: pubKey,
      );
      expect(verified.payload.models, isNotEmpty);
    } finally {
      await temp.delete(recursive: true);
    }
  });
}
