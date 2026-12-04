import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/speech_service.dart';
import 'package:lingora_ai/tts_playback.dart';

void main() {
  test(
    'splits long text on sentence boundaries without exceeding the limit',
    () {
      final text = '${'你好，世界。' * 80}\n${'A' * 700}';
      final chunks = splitSpeechText(text);
      expect(chunks.length, greaterThan(3));
      expect(chunks.every((chunk) => chunk.length <= speechChunkLimit), isTrue);
      expect(chunks.join(), contains('你好，世界。'));
    },
  );

  test('plays queued chunks and resumes from the interrupted chunk', () async {
    final service = _FakeSpeechService(block: true);
    late TtsPlaybackController controller;
    controller = TtsPlaybackController(service);
    final playing = controller.play(
      '第一句。第二句。第三句。',
      'zh',
      rate: 1.2,
      volume: 0.7,
    );
    await Future<void>.delayed(Duration.zero);
    await controller.pause();
    await playing;
    expect(controller.paused, isTrue);
    await controller.resume();
    expect(service.spoken, ['第一句。', '第一句。', '第二句。', '第三句。']);
    expect(service.rates, everyElement(1.2));
    expect(service.volumes, everyElement(0.7));
  });

  test('stop clears the queue and prevents more speech', () async {
    final service = _FakeSpeechService(block: true);
    final controller = TtsPlaybackController(service);
    final playing = controller.play('One. Two.', 'en');
    await Future<void>.delayed(Duration.zero);
    await controller.stop();
    service.release();
    await playing;
    expect(service.spoken, ['One.']);
    expect(controller.playing, isFalse);
    expect(controller.paused, isFalse);
  });
}

final class _FakeSpeechService implements SpeechService {
  _FakeSpeechService({this.block = false});

  final bool block;
  final spoken = <String>[];
  final rates = <double>[];
  final volumes = <double>[];
  Completer<void>? _pending;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> speak(
    String text,
    String language, {
    double rate = 1,
    double volume = 1,
    String? voice,
  }) async {
    spoken.add(text);
    rates.add(rate);
    volumes.add(volume);
    if (block && spoken.length == 1) {
      _pending = Completer<void>();
      await _pending!.future;
    }
  }

  @override
  Future<void> stopSpeaking() async {
    if (_pending case final pending? when !pending.isCompleted) {
      pending.complete();
    }
  }

  void release() {
    if (_pending case final pending? when !pending.isCompleted) {
      pending.complete();
    }
  }
}
