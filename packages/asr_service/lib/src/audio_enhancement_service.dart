import 'dart:io';

import 'package:audio_processing/audio_processing.dart';
import 'package:flutter/services.dart';

/// Bridges Dart ASR workflows to native GTCRN speech denoising, CT-Transformer
/// punctuation restoration, WebRTC/hardware AEC, and Bluetooth headset routing.
final class AudioEnhancementService {
  const AudioEnhancementService();

  static const _channel = MethodChannel('app.lingora/speech');

  /// Runs offline GTCRN neural speech denoising on a 16 kHz mono PCM16 file.
  /// Returns [outputPcm] on success, or `null` if unavailable/failed.
  Future<File?> denoisePcmWithGtcrn({
    required File modelFile,
    required File inputPcm,
    required File outputPcm,
  }) async {
    if (!Platform.isAndroid || !await modelFile.exists()) return null;
    try {
      final ok =
          await _channel.invokeMethod<bool>('denoiseAudio', {
            'modelPath': modelFile.path,
            'inputPcmPath': inputPcm.path,
            'outputPcmPath': outputPcm.path,
          }) ??
          false;
      return ok && await outputPcm.exists() ? outputPcm : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Restores punctuation on an ASR transcript using an installed offline
  /// CT-Transformer ONNX model, falling back to [PunctuationNormalizer] when
  /// the model is absent or unsupported on the current platform.
  Future<String> restorePunctuation({
    required String text,
    File? modelFile,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return trimmed;
    if (!Platform.isAndroid || modelFile == null || !await modelFile.exists()) {
      return PunctuationNormalizer.ensureTerminalPunctuation(trimmed);
    }
    try {
      final restored = await _channel.invokeMethod<String>(
        'restorePunctuation',
        {'modelPath': modelFile.path, 'text': trimmed},
      );
      if (restored != null && restored.trim().isNotEmpty) {
        return restored.trim();
      }
    } on MissingPluginException {
      // Fallback below.
    } on PlatformException {
      // Fallback below.
    }
    return PunctuationNormalizer.ensureTerminalPunctuation(trimmed);
  }

  /// Queries live Bluetooth headset and hardware AEC/NS status.
  Future<AudioRouteState> audioRouteStatus() async {
    if (!Platform.isAndroid) return const AudioRouteState.fallback();
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'audioRouteStatus',
      );
      if (raw == null) return const AudioRouteState.fallback();
      return AudioRouteState.fromMap(raw);
    } on MissingPluginException {
      return const AudioRouteState.fallback();
    } on PlatformException {
      return const AudioRouteState.fallback();
    }
  }

  /// Updates native AEC and Bluetooth headset routing preferences.
  Future<AudioRouteState> configure({
    required bool aecEnabled,
    required bool preferBluetooth,
  }) async {
    if (!Platform.isAndroid) return const AudioRouteState.fallback();
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'configureAudioPreprocessing',
        {'aecEnabled': aecEnabled, 'preferBluetooth': preferBluetooth},
      );
      if (raw == null) return const AudioRouteState.fallback();
      return AudioRouteState.fromMap(raw);
    } on MissingPluginException {
      return const AudioRouteState.fallback();
    } on PlatformException {
      return const AudioRouteState.fallback();
    }
  }
}
