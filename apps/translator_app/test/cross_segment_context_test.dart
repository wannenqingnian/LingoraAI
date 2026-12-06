import 'dart:convert';

import 'package:app_core/app_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inference_scheduler/inference_scheduler.dart';
import 'package:model_registry/model_registry.dart';
import 'package:translation_memory/translation_memory.dart';
import 'package:translation_service/translation_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CrossSegmentContextWindow bounds segment count and UTF-8 bytes', () {
    final window = CrossSegmentContextWindow(
      maxSegments: 2,
      maxContextBytes: 120,
    );
    window.record('First paragraph about Lingora.', '第一段关于 Lingora。');
    window.record('Second paragraph about ONNX.', '第二段关于 ONNX。');
    window.record('Third paragraph about Vulkan.', '第三段关于 Vulkan。');

    expect(window.entries, hasLength(2));
    expect(window.entries.first.source, contains('Second'));
    expect(window.entries.last.source, contains('Third'));
  });

  test('SessionTerminologyTracker carries over acronyms and avoids glossary conflict', () {
    final tracker = SessionTerminologyTracker();
    tracker.recordSegmentPair(
      source: 'The GGUF format runs locally.',
      target: 'GGUF 格式在本地运行。',
      sourceLanguage: 'en',
      targetLanguage: 'zh',
    );
    final carried = tracker.termsForSegment('Load another GGUF file.');
    expect(carried.map((t) => t.source), contains('GGUF'));

    final overridden = tracker.termsForSegment(
      'Load another GGUF file.',
      explicitGlossary: const [
        (
          source: 'GGUF',
          target: '量化权重格式',
          sourceLanguage: 'en',
          targetLanguage: 'zh',
          domain: 'ai',
          priority: 9,
        ),
      ],
    );
    expect(overridden, isEmpty);
  });

  test('translatePlanWithContext injects prior segment context into later prompts', () async {
    final model = await TranslationModel.load();
    final capturedPrompts = <String>[];
    final plan = splitTranslation('First line about GGUF.\nSecond line about GGUF.');
    expect(plan.segments.length, 2);

    final output = await translatePlanWithContext(
      engine: const LocalEngine(),
      modelPath: 'unused.gguf',
      model: model,
      plan: plan,
      sourceLanguage: 'en',
      targetLanguage: 'zh',
      segmentGlossary: const [[], []],
      baseMemories: const [],
      preferences: const TranslationPreferences(),
      enableCrossSegmentContext: true,
      allowReuse: true,
      runner: (modelPath, prompts, {onSegment, cancelSignal, allowReuse = false}) async* {
        capturedPrompts.add(prompts.segments.single.text);
        if (capturedPrompts.length == 1) {
          yield utf8.encode('关于 GGUF 的第一行。');
        } else {
          yield utf8.encode('关于 GGUF 的第二行。');
        }
      },
    ).join();

    expect(output, '关于 GGUF 的第一行。\n关于 GGUF 的第二行。');
    expect(capturedPrompts, hasLength(2));
    expect(capturedPrompts[1], contains('First line about GGUF.'));
    expect(capturedPrompts[1], contains('关于 GGUF 的第一行。'));
    expect(capturedPrompts[1], contains('`GGUF` translates to `GGUF`'));
  });
}
