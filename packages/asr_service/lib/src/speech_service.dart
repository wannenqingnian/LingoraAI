import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:platform_interface/platform_interface.dart';
import 'package:app_core/app_core.dart';
import 'package:model_registry/model_registry.dart';

abstract interface class SpeechService {
  Future<bool> isAvailable();
  Future<void> speak(
    String text,
    String language, {
    double rate = 1,
    double volume = 1,
    String? voice,
  });
  Future<void> stopSpeaking();
}

final class SpeechPlaybackException implements Exception {
  const SpeechPlaybackException(this.message);

  final String message;

  @override
  String toString() => message;
}

String speechPlaybackError(Object error) =>
    error is SpeechPlaybackException ? error.message : '朗读失败，请重试。';

final class AndroidSpeechService implements SpeechService {
  const AndroidSpeechService();

  static const _channel = MethodChannel('app.lingora/speech');

  @override
  Future<bool> isAvailable() async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    return await _channel.invokeMethod<bool>('isAvailable') ?? false;
  }

  @override
  Future<void> speak(
    String text,
    String language, {
    double rate = 1,
    double volume = 1,
    String? voice,
  }) async {
    final resources = Platform.isAndroid ? await SpeechResources.load() : null;
    final localCandidates =
        await resources?.installedTtsForLanguage(language, voice: voice) ??
        const <InstalledTts>[];
    final local = localCandidates.isEmpty ? null : localCandidates.first;
    final canDownload =
        resources?.resources.any(
          (resource) =>
              resource.type == SpeechResourceType.tts &&
              resource.downloadUrl != null &&
              resource.languages.contains(language),
        ) ??
        false;
    const downloadHint = '请在「AI 模型与资源」下载对应语言的离线音色。';
    if (NetworkPolicy.strictOffline && local == null) {
      throw SpeechPlaybackException(
        canDownload ? downloadHint : '当前语言暂无可用的离线音色。',
      );
    }
    try {
      await InferenceRuntime.schedule(
        InferenceTaskKind.tts,
        () => _channel.invokeMethod<void>('speak', {
          'text': text,
          'language': language,
          'rate': rate.clamp(0.5, 2.0),
          'volume': volume.clamp(0.0, 1.0),
          if (local != null) ...{
            'ttsModelPath': local.model.path,
            if (local.tokens case final tokens?) 'ttsTokensPath': tokens.path,
            if (local.tokens == null) 'ttsSupertonic': true,
            if (local.lexicon case final lexicon?)
              'ttsLexiconPath': lexicon.path,
            if (local.dataDir case final dataDir?) 'ttsDataDir': dataDir.path,
            if (local.ruleFsts case final ruleFsts?) 'ttsRuleFsts': ruleFsts,
            'ttsSpeakerId': local.speakerId,
          },
        }),
      );
    } on PlatformException catch (error) {
      throw SpeechPlaybackException(switch (error.code) {
        'tts_engine_unavailable' ||
        'tts_voice_unavailable' when canDownload => downloadHint,
        'tts_engine_unavailable' => '请在 Android 系统设置中启用文字转语音引擎。',
        'tts_voice_unavailable' => '请在 Android 的文字转语音设置中安装对应语言的音色。',
        _ when local != null => '本地朗读失败，请重试或重新下载音色。',
        _ => '朗读失败，请重试。',
      });
    }
  }

  Future<bool> offlineAvailable(String language) async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    final local = Platform.isAndroid
        ? await (await SpeechResources.load()).installedTtsForLanguage(language)
        : const <InstalledTts>[];
    if (local.isNotEmpty) {
      return true;
    }
    return await _channel.invokeMethod<bool>('offlineTtsAvailable', {
          'language': language,
        }) ??
        false;
  }

  @override
  Future<void> stopSpeaking() => _channel.invokeMethod<void>('stopSpeaking');
}

final class RecordedAudio {
  const RecordedAudio({
    required this.path,
    required this.sampleRate,
    required this.durationMillis,
    required this.bytes,
    required this.automaticStop,
    required this.speechDetected,
    required this.peakLevel,
  });

  final String path;
  final int sampleRate;
  final int durationMillis;
  final int bytes;
  final bool automaticStop;
  final bool speechDetected;
  final double peakLevel;
}

final class AndroidAudioRecorder {
  const AndroidAudioRecorder();

  static const _channel = MethodChannel('app.lingora/speech');

  Future<void> start({String? vadModelPath}) => _channel.invokeMethod<void>(
    'startRecording',
    {if (vadModelPath != null) 'vadModelPath': vadModelPath},
  );

  Future<bool> isRecording() async =>
      await _channel.invokeMethod<bool>('recordingActive') ?? false;

  Future<double> level() async =>
      await _channel.invokeMethod<double>('recordedLevel') ?? 0;

  Future<RecordedAudio> stop() async {
    final result = await _channel.invokeMapMethod<String, Object?>(
      'stopRecording',
    );
    if (result == null) throw StateError('录音结果不可用。');
    return RecordedAudio(
      path: result['path'] as String? ?? '',
      sampleRate: result['sampleRate'] as int? ?? 16000,
      durationMillis: result['durationMillis'] as int? ?? 0,
      bytes: result['bytes'] as int? ?? 0,
      automaticStop: result['automaticStop'] as bool? ?? false,
      speechDetected: result['speechDetected'] as bool? ?? true,
      peakLevel: result['peakLevel'] as double? ?? 0,
    );
  }
}

final class SpeechTranscript {
  const SpeechTranscript(this.text);

  final String text;
}

typedef StreamingSpeechEvent = ({String type, String text});

final class AndroidStreamingSpeechRecognizer {
  const AndroidStreamingSpeechRecognizer();

  static const _events = EventChannel('app.lingora/streaming_speech');
  static const _control = MethodChannel('app.lingora/speech');

  Stream<StreamingSpeechEvent> recognize(Directory model) => _events
      .receiveBroadcastStream({
        'encoder': '${model.path}/encoder.int8.onnx',
        'decoder': '${model.path}/decoder.onnx',
        'joiner': '${model.path}/joiner.int8.onnx',
        'tokens': '${model.path}/tokens.txt',
      })
      .map((event) {
        final data = event as Map<Object?, Object?>;
        return (
          type: data['type'] as String,
          text: data['text'] as String? ?? '',
        );
      });

  Future<void> stop() =>
      _control.invokeMethod<void>('stopStreamingRecognition');
}

final class AndroidSpeechRecognizer {
  const AndroidSpeechRecognizer();

  static const _channel = MethodChannel('app.lingora/speech');

  /// Preloads the SenseVoice ONNX session on a background native thread so the
  /// first spoken utterance decodes immediately without cold-load latency.
  Future<bool> warmup({
    required String modelPath,
    required String tokensPath,
    String language = 'auto',
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('warmupSenseVoice', {
            'modelPath': modelPath,
            'tokensPath': tokensPath,
            'language': language,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<SpeechTranscript> recognize({
    required String modelPath,
    required String tokensPath,
    required String audioPath,
    required String language,
  }) async {
    final result = await InferenceRuntime.schedule(
      InferenceTaskKind.asr,
      () => Platform.isIOS
          ? _channel.invokeMapMethod<String, Object?>('recognizeAppleSpeech', {
              'audioPath': audioPath,
              'language': language,
            })
          : _channel.invokeMapMethod<String, Object?>('recognizeSenseVoice', {
              'modelPath': modelPath,
              'tokensPath': tokensPath,
              'audioPath': audioPath,
              'language': language,
            }),
      priority: InferencePriority.userInitiated,
    );
    final text = result?['text'] as String?;
    if (text == null || text.trim().isEmpty) {
      throw StateError('ASR 未返回识别文本。');
    }
    return SpeechTranscript(text);
  }
}
