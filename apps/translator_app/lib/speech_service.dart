import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'device_resources.dart';
import 'network_policy.dart';
import 'speech_resources.dart';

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
    final localCandidates = Platform.isAndroid
        ? await (await SpeechResources.load()).installedTtsForLanguage(
            language,
            voice: voice,
          )
        : const <InstalledTts>[];
    final local = localCandidates.isEmpty ? null : localCandidates.first;
    if (NetworkPolicy.strictOffline && local == null) {
      throw StateError(
        '严格离线模式下没有匹配的本地 TTS 资源。'
        '请先在模型中心下载对应语言的 VITS 音色。',
      );
    }
    await InferenceRuntime.schedule(
      InferenceTaskKind.tts,
      () => _channel.invokeMethod<void>('speak', {
        'text': text,
        'language': language,
        'rate': rate.clamp(0.5, 2.0),
        'volume': volume.clamp(0.0, 1.0),
        if (local != null) ...{
          'ttsModelPath': local.model.path,
          'ttsTokensPath': local.tokens.path,
          if (local.lexicon case final lexicon?) 'ttsLexiconPath': lexicon.path,
          if (local.dataDir case final dataDir?) 'ttsDataDir': dataDir.path,
          if (local.ruleFsts case final ruleFsts?) 'ttsRuleFsts': ruleFsts,
          'ttsSpeakerId': local.speakerId,
        },
      }),
    );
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
