import 'dart:convert';

enum TranslationStyle {
  natural(
    '智能自然',
    'Translate naturally and fluently while preserving the meaning.',
  ),
  conversational(
    '日常口语',
    'Use everyday spoken language that sounds natural in conversation.',
  ),
  business(
    '商务正式',
    'Use formal, polished business language appropriate for professional communication.',
  ),
  academic(
    '学术专业',
    'Use precise academic language with clear, rigorous terminology.',
  ),
  news(
    '新闻报道',
    'Use concise, neutral journalistic language suitable for a news report.',
  ),
  literary(
    '文学表达',
    'Use expressive literary language while preserving the original meaning and imagery.',
  ),
  travel(
    '旅行交流',
    'Use clear, practical language suitable for travel situations.',
  ),
  internet(
    '网络用语',
    'Use current, natural internet slang only where it fits the context.',
  ),
  literal(
    '简洁直译',
    'Translate concisely and literally while remaining grammatical.',
  ),
  custom('自定义风格', '');

  const TranslationStyle(this.label, this.instruction);

  final String label;
  final String instruction;
}

class TranslationPreferences {
  const TranslationPreferences({
    this.style = TranslationStyle.natural,
    this.tone = '',
    this.region = '',
    this.honorifics = '',
    this.domain = '',
    this.audience = '',
    this.writingHabits = '',
    this.bannedTerms = '',
    this.fixedTranslations = '',
    this.customInstruction = '',
  });

  final TranslationStyle style;
  final String tone;
  final String region;
  final String honorifics;
  final String domain;
  final String audience;
  final String writingHabits;
  final String bannedTerms;
  final String fixedTranslations;
  final String customInstruction;

  bool get isDefault =>
      style == TranslationStyle.natural &&
      tone.trim().isEmpty &&
      region.trim().isEmpty &&
      honorifics.trim().isEmpty &&
      domain.trim().isEmpty &&
      audience.trim().isEmpty &&
      writingHabits.trim().isEmpty &&
      bannedTerms.trim().isEmpty &&
      fixedTranslations.trim().isEmpty &&
      customInstruction.trim().isEmpty;

  TranslationPreferences copyWith({
    TranslationStyle? style,
    String? tone,
    String? region,
    String? honorifics,
    String? domain,
    String? audience,
    String? writingHabits,
    String? bannedTerms,
    String? fixedTranslations,
    String? customInstruction,
  }) => TranslationPreferences(
    style: style ?? this.style,
    tone: tone ?? this.tone,
    region: region ?? this.region,
    honorifics: honorifics ?? this.honorifics,
    domain: domain ?? this.domain,
    audience: audience ?? this.audience,
    writingHabits: writingHabits ?? this.writingHabits,
    bannedTerms: bannedTerms ?? this.bannedTerms,
    fixedTranslations: fixedTranslations ?? this.fixedTranslations,
    customInstruction: customInstruction ?? this.customInstruction,
  );

  Map<String, Object> toJson() => {
    'style': style.name,
    'tone': tone,
    'region': region,
    'honorifics': honorifics,
    'domain': domain,
    'audience': audience,
    'writingHabits': writingHabits,
    'bannedTerms': bannedTerms,
    'fixedTranslations': fixedTranslations,
    'customInstruction': customInstruction,
  };

  String encode() => jsonEncode(toJson());

  factory TranslationPreferences.decode(String source) {
    final value = jsonDecode(source);
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Translation preferences must be an object.');
    }
    String field(String name) {
      final item = value[name];
      if (item == null) return '';
      if (item is! String) {
        throw FormatException('Translation preference "$name" must be text.');
      }
      return item;
    }

    final styleName = field('style');
    return TranslationPreferences(
      style: styleName.isEmpty
          ? TranslationStyle.natural
          : TranslationStyle.values.firstWhere(
              (style) => style.name == styleName,
              orElse: () => throw FormatException(
                'Unknown translation style "$styleName".',
              ),
            ),
      tone: field('tone'),
      region: field('region'),
      honorifics: field('honorifics'),
      domain: field('domain'),
      audience: field('audience'),
      writingHabits: field('writingHabits'),
      bannedTerms: field('bannedTerms'),
      fixedTranslations: field('fixedTranslations'),
      customInstruction: field('customInstruction'),
    );
  }

  String instruction() {
    final lines = <String>[];
    final styleText = style == TranslationStyle.custom
        ? customInstruction.trim()
        : style.instruction;
    if (styleText.isNotEmpty) lines.add('Style: $styleText');
    void add(String label, String value) {
      final text = value.trim();
      if (text.isNotEmpty) lines.add('$label: $text');
    }

    add('Tone', tone);
    add('Regional usage', region);
    add('Honorific level', honorifics);
    add('Domain', domain);
    add('Target audience', audience);
    add('Writing habits', writingHabits);
    add('Avoid these terms', bannedTerms);
    add('Use these fixed translations', fixedTranslations);
    return lines.join('\n');
  }
}
