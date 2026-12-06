import 'dart:convert';

import 'package:app_core/app_core.dart';
import 'package:inference_scheduler/inference_scheduler.dart';
import 'package:model_registry/model_registry.dart';
import 'package:translation_memory/translation_memory.dart';

typedef LocalSegmentRunner =
    Stream<List<int>> Function(
      String modelPath,
      TranslationPlan prompts, {
      void Function(int)? onSegment,
      Future<void>? cancelSignal,
      bool allowReuse,
    });

/// Streams a multi-segment [TranslationPlan] with optional cross-segment
/// sliding context window and session-level terminology consistency.
Stream<String> translatePlanWithContext({
  required LocalEngine engine,
  required String modelPath,
  required TranslationModel model,
  required TranslationPlan plan,
  required String sourceLanguage,
  required String targetLanguage,
  required List<List<GlossaryTerm>> segmentGlossary,
  required List<({String source, String target})> baseMemories,
  required TranslationPreferences preferences,
  required bool enableCrossSegmentContext,
  required bool allowReuse,
  void Function(int segmentIndex)? onSegment,
  Future<void>? cancelSignal,
  LocalSegmentRunner? runner,
}) async* {
  final run = runner ?? engine.translatePlan;
  if (!enableCrossSegmentContext || plan.segments.length <= 1) {
    final prompts = (
      segments: [
        for (var i = 0; i < plan.segments.length; i++)
          (
            before: plan.segments[i].before,
            text: model.prompt(
              targetLanguage,
              plan.segments[i].text,
              source: sourceLanguage,
              glossary: segmentGlossary[i],
              memories: [
                for (final entry in filterConflictingMemories(
                  baseMemories,
                  segmentGlossary[i],
                ))
                  '`${entry.source}` translates to `${entry.target}`',
              ],
              preferences: preferences,
            ),
          ),
      ],
      after: plan.after,
    );
    yield* run(
      modelPath,
      prompts,
      onSegment: onSegment,
      cancelSignal: cancelSignal,
      allowReuse: allowReuse,
    ).transform(utf8.decoder);
    return;
  }

  var cancelled = false;
  cancelSignal?.then((_) => cancelled = true);

  final contextWindow = CrossSegmentContextWindow();
  final sessionTerms = SessionTerminologyTracker();

  for (var i = 0; i < plan.segments.length; i++) {
    if (cancelled) return;
    onSegment?.call(i + 1);
    final segment = plan.segments[i];
    if (segment.before.isNotEmpty) yield segment.before;

    final explicitTerms = segmentGlossary[i];
    final carriedTerms = sessionTerms.termsForSegment(
      segment.text,
      explicitGlossary: explicitTerms,
    );
    final mergedGlossary = [...explicitTerms, ...carriedTerms];

    final combinedMemories = <({String source, String target})>[
      ...contextWindow.entries,
      ...baseMemories,
    ];
    final filteredMemories = filterConflictingMemories(
      combinedMemories,
      mergedGlossary,
    );
    final memoryLines = [
      for (final entry in filteredMemories)
        '`${entry.source}` translates to `${entry.target}`',
    ];

    final prompt = model.prompt(
      targetLanguage,
      segment.text,
      source: sourceLanguage,
      glossary: mergedGlossary,
      memories: memoryLines,
      preferences: preferences,
    );

    final segmentOutput = StringBuffer();
    final singlePlan = (segments: [(before: '', text: prompt)], after: '');
    await for (final chunk
        in run(
          modelPath,
          singlePlan,
          cancelSignal: cancelSignal,
          allowReuse: true,
        ).transform(utf8.decoder)) {
      if (cancelled) return;
      segmentOutput.write(chunk);
      yield chunk;
    }

    final translated = segmentOutput.toString().trim();
    if (translated.isNotEmpty) {
      contextWindow.record(segment.text, translated);
      sessionTerms.recordMatchedGlossary(explicitTerms);
      sessionTerms.recordSegmentPair(
        source: segment.text,
        target: translated,
        sourceLanguage: sourceLanguage,
        targetLanguage: targetLanguage,
      );
    }
  }

  if (!cancelled && plan.after.isNotEmpty) {
    yield plan.after;
  }
}
