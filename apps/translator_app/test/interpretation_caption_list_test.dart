import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/interpretation_caption_list.dart';
import 'package:audio_processing/audio_processing.dart';

void main() {
  testWidgets('shows temporary and confirmed captions with clear control', (
    tester,
  ) async {
    var cleared = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InterpretationCaptionList(
            captions: const [
              InterpretationCaption(
                source: 'draft',
                translation: '',
                confirmed: false,
              ),
              InterpretationCaption(
                source: 'final',
                translation: '确认译文',
                confirmed: true,
              ),
            ],
            clearEnabled: true,
            onClear: () => cleared = true,
          ),
        ),
      ),
    );

    expect(find.text('临时'), findsOneWidget);
    expect(find.text('已确认'), findsOneWidget);
    expect(find.text('正在生成译文…'), findsOneWidget);
    await tester.tap(find.text('清空字幕'));
    expect(cleared, isTrue);
  });

  testWidgets('disables clearing while interpretation is active', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InterpretationCaptionList(
            captions: const [],
            clearEnabled: false,
            onClear: () => fail('must not clear while active'),
          ),
        ),
      ),
    );

    expect(
      tester.widget<TextButton>(find.byType(TextButton)).onPressed,
      isNull,
    );
  });
}
