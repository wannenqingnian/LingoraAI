import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/model_registry.dart';
import 'package:lingora_ai/translation_style.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ships the built-in translation styles', () {
    expect(
      TranslationStyle.values.map((style) => style.label),
      containsAllInOrder([
        '智能自然',
        '日常口语',
        '商务正式',
        '学术专业',
        '新闻报道',
        '文学表达',
        '旅行交流',
        '网络用语',
        '简洁直译',
        '自定义风格',
      ]),
    );
  });

  test('all styles and preferences survive JSON round trips', () {
    for (final style in TranslationStyle.values) {
      final preferences = TranslationPreferences(
        style: style,
        tone: 'warm',
        region: 'UK English',
        honorifics: 'formal',
        domain: 'legal',
        audience: 'clients',
        writingHabits: 'short sentences',
        bannedTerms: 'utilize',
        fixedTranslations: 'Orbit → 轨道',
        customInstruction: 'Use a measured, authoritative voice.',
      );

      final decoded = TranslationPreferences.decode(preferences.encode());
      expect(decoded.toJson(), preferences.toJson());
      expect(decoded.isDefault, isFalse);
    }
  });

  test('default preferences decode missing fields and reject bad values', () {
    expect(TranslationPreferences.decode('{}').isDefault, isTrue);
    expect(
      () => TranslationPreferences.decode('{"style":"unknown"}'),
      throwsFormatException,
    );
    expect(
      () => TranslationPreferences.decode('{"tone":42}'),
      throwsFormatException,
    );
  });

  test('style instructions include every non-empty preference', () {
    final instruction = TranslationPreferences(
      style: TranslationStyle.business,
      tone: 'direct',
      region: 'Canada',
      honorifics: 'formal',
      domain: 'finance',
      audience: 'investors',
      writingHabits: 'active voice',
      bannedTerms: 'guys',
      fixedTranslations: 'Orbit → 轨道',
    ).instruction();

    expect(instruction, contains(TranslationStyle.business.instruction));
    for (final value in [
      'direct',
      'Canada',
      'formal',
      'finance',
      'investors',
      'active voice',
      'guys',
      'Orbit → 轨道',
    ]) {
      expect(instruction, contains(value));
    }
  });

  test('style preferences use the model style template', () async {
    final model = await TranslationModel.load();
    final prompt = model.prompt(
      'zh',
      'Keep {target}, {text}, {terms}, and {style} literal.',
      source: 'en',
      preferences: const TranslationPreferences(
        style: TranslationStyle.custom,
        customInstruction: 'Use a restrained editorial voice.',
        tone: 'calm',
      ),
    );

    expect(prompt, contains('into Chinese.'));
    expect(prompt, contains('restrained editorial voice'));
    expect(prompt, contains('Tone: calm'));
    expect(prompt, contains('The source language is English.'));
    expect(
      prompt,
      contains('Keep {target}, {text}, {terms}, and {style} literal.'),
    );
    expect(prompt, contains('Translation preferences:'));
    expect(prompt, isNot(contains('Reference the following translations')));

    final withGlossary = model.prompt(
      'zh',
      'Orbit status',
      source: 'en',
      glossary: const [
        (
          source: 'Orbit',
          target: '轨道',
          sourceLanguage: 'en',
          targetLanguage: 'zh',
          domain: '',
          priority: 1,
        ),
      ],
      preferences: const TranslationPreferences(
        style: TranslationStyle.custom,
        customInstruction: 'Use a restrained editorial voice.',
        tone: 'calm',
      ),
    );
    expect(
      withGlossary,
      contains('Reference the following translations:\n`Orbit` translates to `轨道`'),
    );
  });
}
