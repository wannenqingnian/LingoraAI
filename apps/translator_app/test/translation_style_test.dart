import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/model_registry.dart';
import 'package:lingora_ai/translation_style.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
    expect(prompt, contains('Reference the following translations'));
  });
}
