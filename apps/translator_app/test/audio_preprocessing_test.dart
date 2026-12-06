import 'dart:convert';
import 'dart:io';

import 'package:asr_service/asr_service.dart';
import 'package:audio_processing/audio_processing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:model_registry/model_registry.dart';

void main() {
  test('AudioPreprocessingConfig copyWith updates flags cleanly', () {
    const base = AudioPreprocessingConfig();
    expect(base.aecEnabled, isTrue);
    expect(base.gtcrnDenoiseEnabled, isTrue);
    expect(base.punctuationEnabled, isTrue);
    expect(base.preferBluetoothHeadset, isTrue);

    final updated = base.copyWith(aecEnabled: false, preferBluetoothHeadset: false);
    expect(updated.aecEnabled, isFalse);
    expect(updated.preferBluetoothHeadset, isFalse);
    expect(updated.gtcrnDenoiseEnabled, isTrue);
  });

  test('AudioRouteState parses platform route map accurately', () {
    final state = AudioRouteState.fromMap({
      'bluetoothConnected': true,
      'bluetoothDeviceName': 'AirPods Pro',
      'activeRoute': 'bluetooth',
      'aecAvailable': true,
      'nsAvailable': true,
      'aecEnabled': true,
      'preferBluetooth': true,
    });
    expect(state.bluetoothConnected, isTrue);
    expect(state.bluetoothDeviceName, 'AirPods Pro');
    expect(state.activeRoute, 'bluetooth');
    expect(state.aecAvailable, isTrue);
    expect(state.nsAvailable, isTrue);
  });

  test('PunctuationNormalizer adds locale-appropriate terminal punctuation', () {
    expect(PunctuationNormalizer.ensureTerminalPunctuation('你好世界'), '你好世界。');
    expect(PunctuationNormalizer.ensureTerminalPunctuation('Hello world'), 'Hello world.');
    expect(PunctuationNormalizer.ensureTerminalPunctuation('Already done!'), 'Already done!');
    expect(PunctuationNormalizer.ensureTerminalPunctuation('   '), '');
  });

  test('AudioEnhancementService gracefully falls back on non-Android host', () async {
    const service = AudioEnhancementService();
    final route = await service.audioRouteStatus();
    expect(route.bluetoothConnected, isFalse);
    expect(route.activeRoute, 'builtin');

    final restored = await service.restorePunctuation(text: '今天天气不错');
    expect(restored, '今天天气不错。');

    final denoised = await service.denoisePcmWithGtcrn(
      modelFile: File('missing_gtcrn.onnx'),
      inputPcm: File('in.pcm'),
      outputPcm: File('out.pcm'),
    );
    expect(denoised, isNull);
  });

  test('Bundled model catalog includes verified GTCRN and CT-Transformer models', () async {
    final raw = await File('assets/model_catalog.json').readAsString();
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final payload = ModelCatalogPayload.fromJson(decoded);

    final gtcrn = payload.models.firstWhere((m) => m.id == 'gtcrn-speech-denoiser-v1');
    expect(gtcrn.kind, ModelKind.audioDenoise);
    expect(gtcrn.verification, ModelVerification.verified);
    expect(gtcrn.sizeBytes, 535638);
    expect(gtcrn.sha256.length, 64);

    final punct = payload.models.firstWhere((m) => m.id == 'ct-transformer-punct-zh-en-int8');
    expect(punct.kind, ModelKind.punctuation);
    expect(punct.verification, ModelVerification.verified);
    expect(punct.sizeBytes, 64717756);
    expect(punct.sha256.length, 64);
  });
}
