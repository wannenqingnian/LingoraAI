import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/live_ocr_page.dart';
import 'package:ocr_service/ocr_service.dart';

void main() {
  testWidgets('pausing ignores an in-flight frame and releases the camera', (
    tester,
  ) async {
    const channel = MethodChannel('app.lingora/live_camera');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final frame = Completer<Uint8List>();
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'start' => {'textureId': 12, 'width': 720, 'height': 1280},
        'snapshot' => frame.future,
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      MaterialApp(
        home: LiveOcrPage(
          recognize: (_) async => fail('A stale frame reached OCR.'),
          translate: (_) async => fail('A stale frame reached translation.'),
          cancelTranslation: () async {},
          textDirection: TextDirection.ltr,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 450));
    expect(calls, ['start', 'snapshot']);

    await tester.tap(find.text('暂停取景'));
    await tester.pump();
    frame.complete(Uint8List(1));
    await tester.pump(const Duration(seconds: 3));
    expect(calls, ['start', 'snapshot', 'stop']);
    expect(find.byType(Texture), findsNothing);
    expect(find.text('取景已暂停'), findsOneWidget);

    await tester.tap(find.text('继续取景'));
    await tester.pump();
    expect(find.byType(Texture), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(calls, ['start', 'snapshot', 'stop', 'start', 'stop']);
  });

  testWidgets('translation overlay is high contrast and expands full text', (
    tester,
  ) async {
    const camera = MethodChannel('app.lingora/live_camera');
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final temporary = Directory.systemTemp.createTempSync('lingora-live-test-');
    const translated = '高对比译文可读';
    var recognized = false;
    var translationCalls = 0;
    const result = OcrResult(
      width: 720,
      height: 1280,
      modelFamily: 'PP-OCRv6 Small',
      modelVersion: '3.10.0',
      engine: 'onnxruntime',
      lines: [
        OcrLine(
          id: 'line-1',
          text: '清晰显示测试',
          language: 'zh',
          confidence: 0.98,
          background: '#808080',
          points: [
            OcrPoint(80, 600),
            OcrPoint(640, 600),
            OcrPoint(640, 660),
            OcrPoint(80, 660),
          ],
          angleDegrees: 0,
          readingOrder: 0,
          paragraphIndex: 0,
          textDirection: 'ltr',
        ),
      ],
    );
    messenger.setMockMethodCallHandler(camera, (call) async {
      return switch (call.method) {
        'start' => {'textureId': 12, 'width': 720, 'height': 1280},
        'snapshot' => Uint8List.fromList([1]),
        _ => null,
      };
    });
    messenger.setMockMethodCallHandler(pathProvider, (call) async {
      return call.method == 'getTemporaryDirectory' ? temporary.path : null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(camera, null);
      messenger.setMockMethodCallHandler(pathProvider, null);
      temporary.deleteSync(recursive: true);
    });

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: LiveOcrPage(
            recognize: (_) async {
              recognized = true;
              return result;
            },
            translate: (_) async {
              translationCalls++;
              return const [translated];
            },
            cancelTranslation: () async {},
            textDirection: TextDirection.ltr,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await tester.pump();
    });
    await tester.pump();

    expect(
      tester
          .widgetList<Text>(find.textContaining('取景识别失败'))
          .map((text) => text.data)
          .toList(),
      isEmpty,
    );
    expect((recognized, translationCalls), (true, 1));
    final text = find.text(translated);
    expect(text, findsOneWidget);
    final style = tester.widget<Text>(text).style!;
    expect(style.color, Colors.white);
    expect(style.fontSize, greaterThanOrEqualTo(13));
    final overlay = tester.widget<DecoratedBox>(
      find.ancestor(of: text, matching: find.byType(DecoratedBox)).first,
    );
    final decoration = overlay.decoration as BoxDecoration;
    expect(decoration.color, const Color(0xff102a3a));
    expect(decoration.border, isNotNull);

    await tester.tap(text);
    await tester.pumpAndSettle();
    expect(find.text('完整译文'), findsOneWidget);
    expect(find.text('清晰显示测试'), findsOneWidget);
  });

  testWidgets('stale translation overlay shows a visible update status', (
    tester,
  ) async {
    const camera = MethodChannel('app.lingora/live_camera');
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final temporary = Directory.systemTemp.createTempSync(
      'lingora-live-stale-',
    );
    var recognizeCalls = 0;
    const result = OcrResult(
      width: 720,
      height: 1280,
      modelFamily: 'PP-OCRv6 Small',
      modelVersion: '3.10.0',
      engine: 'onnxruntime',
      lines: [
        OcrLine(
          id: 'line-1',
          text: '旧帧文字',
          language: 'zh',
          confidence: 0.98,
          background: '#808080',
          points: [
            OcrPoint(80, 600),
            OcrPoint(640, 600),
            OcrPoint(640, 660),
            OcrPoint(80, 660),
          ],
          angleDegrees: 0,
          readingOrder: 0,
          paragraphIndex: 0,
          textDirection: 'ltr',
        ),
      ],
    );
    messenger.setMockMethodCallHandler(camera, (call) async {
      return switch (call.method) {
        'start' => {'textureId': 12, 'width': 720, 'height': 1280},
        'snapshot' => {
          'image': Uint8List.fromList([recognizeCalls + 1]),
          'signature': recognizeCalls == 0
              ? const [10, 20, 30, 40]
              : const [90, 80, 70, 60],
        },
        _ => null,
      };
    });
    messenger.setMockMethodCallHandler(pathProvider, (call) async {
      return call.method == 'getTemporaryDirectory' ? temporary.path : null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(camera, null);
      messenger.setMockMethodCallHandler(pathProvider, null);
      temporary.deleteSync(recursive: true);
    });

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: LiveOcrPage(
            recognize: (_) async {
              recognizeCalls++;
              return recognizeCalls == 1
                  ? result
                  : const OcrResult(
                      width: 720,
                      height: 1280,
                      modelFamily: 'PP-OCRv6 Small',
                      modelVersion: '3.10.0',
                      engine: 'onnxruntime',
                      lines: [],
                    );
            },
            translate: (_) async => const ['旧帧译文'],
            cancelTranslation: () async {},
            textDirection: TextDirection.ltr,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      await tester.pump();
    });

    expect(recognizeCalls, 2);
    expect(find.text('旧帧译文'), findsOneWidget);
    expect(find.text('待更新'), findsOneWidget);
  });

  testWidgets('similar camera signatures skip repeated OCR work', (
    tester,
  ) async {
    const camera = MethodChannel('app.lingora/live_camera');
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final temporary = Directory.systemTemp.createTempSync('lingora-live-gate-');
    var snapshotCalls = 0;
    var recognizeCalls = 0;
    var translationCalls = 0;
    const result = OcrResult(
      width: 720,
      height: 1280,
      modelFamily: 'PP-OCRv6 Small',
      modelVersion: '3.10.0',
      engine: 'onnxruntime',
      lines: [
        OcrLine(
          id: 'line-1',
          text: 'Static frame',
          language: 'en',
          confidence: 0.98,
          background: '#ffffff',
          points: [
            OcrPoint(80, 600),
            OcrPoint(640, 600),
            OcrPoint(640, 660),
            OcrPoint(80, 660),
          ],
          angleDegrees: 0,
          readingOrder: 0,
          paragraphIndex: 0,
          textDirection: 'ltr',
        ),
      ],
    );
    messenger.setMockMethodCallHandler(camera, (call) async {
      return switch (call.method) {
        'start' => {'textureId': 12, 'width': 720, 'height': 1280},
        'snapshot' => {
          'image': Uint8List.fromList([snapshotCalls++]),
          'signature': const [10, 20, 30, 40],
        },
        _ => null,
      };
    });
    messenger.setMockMethodCallHandler(pathProvider, (call) async {
      return call.method == 'getTemporaryDirectory' ? temporary.path : null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(camera, null);
      messenger.setMockMethodCallHandler(pathProvider, null);
      temporary.deleteSync(recursive: true);
    });

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: LiveOcrPage(
            recognize: (_) async {
              recognizeCalls++;
              return result;
            },
            translate: (_) async {
              translationCalls++;
              return const ['静态画面'];
            },
            cancelTranslation: () async {},
            textDirection: TextDirection.ltr,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      await tester.pump();
    });
    await tester.pumpWidget(const SizedBox());

    expect(snapshotCalls, greaterThanOrEqualTo(2));
    expect(recognizeCalls, 1);
    expect(translationCalls, 1);
  });
}
