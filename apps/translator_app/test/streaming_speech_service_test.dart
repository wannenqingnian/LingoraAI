import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/speech_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the streaming speech channel reports partials and confirmed text until stopped',
    () async {
      const events = MethodChannel('app.lingora/streaming_speech');
      const control = MethodChannel('app.lingora/speech');
      const codec = StandardMethodCodec();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final listening = Completer<void>();
      var stopped = false;
      messenger.setMockMethodCallHandler(events, (call) async {
        if (call.method == 'listen') {
          expect(call.arguments, {
            'encoder': 'test-model/encoder.int8.onnx',
            'decoder': 'test-model/decoder.onnx',
            'joiner': 'test-model/joiner.int8.onnx',
            'tokens': 'test-model/tokens.txt',
          });
          listening.complete();
        }
        return null;
      });
      messenger.setMockMethodCallHandler(control, (call) async {
        expect(call.method, 'stopStreamingRecognition');
        stopped = true;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(events, null);
        messenger.setMockMethodCallHandler(control, null);
      });

      const recognizer = AndroidStreamingSpeechRecognizer();
      final transcript = recognizer.recognize(Directory('test-model')).toList();
      await listening.future;
      Future<void> send(Map<String, String> event) async {
        await messenger.handlePlatformMessage(
          events.name,
          codec.encodeSuccessEnvelope(event),
          null,
        );
      }

      await send({'type': 'started'});
      await send({'type': 'partial', 'text': '昨天'});
      await send({'type': 'final', 'text': '昨天是 Monday。'});
      await recognizer.stop();
      await messenger.handlePlatformMessage(events.name, null, null);
      expect(stopped, isTrue);
      expect(await transcript, [
        (type: 'started', text: ''),
        (type: 'partial', text: '昨天'),
        (type: 'final', text: '昨天是 Monday。'),
      ]);
    },
  );
}
