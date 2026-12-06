import 'dart:async';

import 'package:characters/characters.dart';

import 'package:asr_service/asr_service.dart';

const speechChunkLimit = 280;

List<String> splitSpeechText(String text) {
  final normalized = text.trim();
  if (normalized.isEmpty) return const [];
  final chunks = <String>[];
  final current = StringBuffer();
  var size = 0;

  void flush() {
    final value = current.toString().trim();
    if (value.isNotEmpty) chunks.add(value);
    current.clear();
    size = 0;
  }

  for (final character in normalized.characters) {
    final isBoundary = RegExp(r'[。！？.!?；;\n]').hasMatch(character);
    final nextSize = size + character.length;
    if (size > 0 && nextSize > speechChunkLimit) flush();
    current.write(character);
    size += character.length;
    if (isBoundary) flush();
  }
  flush();
  return chunks;
}

final class TtsPlaybackController {
  TtsPlaybackController(this.service, {this.onStateChanged, this.onError});

  final SpeechService service;
  final void Function(bool playing, bool paused)? onStateChanged;
  final void Function(Object error)? onError;

  var _generation = 0;
  var _index = 0;
  var _paused = false;
  var _playing = false;
  List<String> _chunks = const [];
  String _language = 'en';
  String? _voice;
  var _rate = 1.0;
  var _volume = 1.0;

  bool get playing => _playing;
  bool get paused => _paused;

  Future<void> play(
    String text,
    String language, {
    double rate = 1,
    double volume = 1,
    String? voice,
  }) async {
    await stop();
    final chunks = splitSpeechText(text);
    if (chunks.isEmpty) return;
    final generation = ++_generation;
    _chunks = chunks;
    _index = 0;
    _language = language;
    _voice = voice;
    _rate = rate.clamp(0.5, 2.0);
    _volume = volume.clamp(0.0, 1.0);
    _paused = false;
    _playing = true;
    onStateChanged?.call(true, false);
    try {
      while (_index < _chunks.length && generation == _generation && !_paused) {
        await service.speak(
          _chunks[_index],
          _language,
          rate: _rate,
          volume: _volume,
          voice: _voice,
        );
        if (generation != _generation || _paused) break;
        _index++;
      }
    } catch (error) {
      if (generation == _generation) {
        onError?.call(error);
      }
    } finally {
      if (generation == _generation) {
        _playing = false;
        onStateChanged?.call(false, _paused);
      }
    }
  }

  Future<void> pause() async {
    if (!_playing || _paused) return;
    _paused = true;
    await service.stopSpeaking();
    onStateChanged?.call(false, true);
  }

  Future<void> resume() async {
    if (!_paused || _chunks.isEmpty || _index >= _chunks.length) return;
    _paused = false;
    final generation = ++_generation;
    _playing = true;
    onStateChanged?.call(true, false);
    try {
      while (_index < _chunks.length && generation == _generation && !_paused) {
        final chunk = _chunks[_index];
        await service.speak(
          chunk,
          _language,
          rate: _rate,
          volume: _volume,
          voice: _voice,
        );
        if (generation != _generation || _paused) break;
        _index++;
      }
    } catch (error) {
      if (generation == _generation) onError?.call(error);
    } finally {
      if (generation == _generation) {
        _playing = false;
        onStateChanged?.call(false, _paused);
      }
    }
  }

  Future<void> stop() async {
    final wasActive = _playing || _paused;
    _generation++;
    _paused = false;
    _playing = false;
    _chunks = const [];
    _index = 0;
    if (wasActive) {
      await service.stopSpeaking();
      onStateChanged?.call(false, false);
    }
  }
}
