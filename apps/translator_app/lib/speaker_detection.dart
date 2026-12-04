typedef SpeakerLanguageDetection = ({
  String? language,
  double confidence,
  String reason,
});

SpeakerLanguageDetection detectSpeakerLanguage(
  String text,
  Set<String> candidates,
) {
  SpeakerLanguageDetection pick(
    String language,
    double confidence,
    String reason,
  ) => (
    language: candidates.contains(language) ? language : null,
    confidence: candidates.contains(language) ? confidence : 0,
    reason: candidates.contains(language) ? reason : '候选语种中没有识别结果',
  );

  if (RegExp(r'[\u3040-\u30ff]').hasMatch(text)) {
    return pick('ja', 0.98, '检测到日文假名');
  }
  if (RegExp(r'[\uac00-\ud7af]').hasMatch(text)) {
    return pick('ko', 0.98, '检测到韩文谚文');
  }
  if (RegExp(r'[\u0600-\u06ff]').hasMatch(text)) {
    return pick('ar', 0.95, '检测到阿拉伯字母');
  }
  if (RegExp(r'[\u0400-\u04ff]').hasMatch(text)) {
    return pick('ru', 0.92, '检测到西里尔字母');
  }
  if (RegExp(r'[\u4e00-\u9fff]').hasMatch(text)) {
    final chineseCandidates = candidates
        .where((language) => const {'zh', 'zh-TR', 'yue'}.contains(language))
        .toSet();
    if (chineseCandidates.length == 1) {
      return pick(chineseCandidates.single, 0.78, '检测到汉字，候选语种唯一');
    }
    return (
      language: null,
      confidence: 0.42,
      reason: '检测到汉字，但无法可靠区分普通话、粤语或书写变体',
    );
  }

  final lower = text.toLowerCase();
  final latinCandidates = candidates.where(
    (language) => const {'en', 'fr', 'de', 'es', 'pt', 'it'}.contains(language),
  );
  if (!RegExp(r'[A-Za-z]').hasMatch(text) || latinCandidates.isEmpty) {
    return (language: null, confidence: 0, reason: '没有足够的文字特征');
  }
  const markers = <String, Set<String>>{
    'en': {'the', 'and', 'you', 'please', 'thanks', 'what', 'where', 'have'},
    'fr': {'le', 'la', 'les', 'vous', 'merci', 'bonjour', 'avec', 'pour'},
    'de': {'der', 'die', 'das', 'und', 'bitte', 'danke', 'wo', 'haben'},
    'es': {'el', 'la', 'los', 'por', 'gracias', 'hola', 'dónde', 'tiene'},
    'pt': {'o', 'a', 'os', 'por', 'obrigado', 'olá', 'onde', 'tem'},
    'it': {'il', 'la', 'gli', 'per', 'grazie', 'ciao', 'dove', 'avere'},
  };
  final scores = <String, int>{};
  for (final language in latinCandidates) {
    final words = markers[language] ?? const <String>{};
    scores[language] = RegExp(
      r"[\p{L}']+",
      unicode: true,
    ).allMatches(lower).where((match) => words.contains(match[0])).length;
  }
  final ordered = scores.entries.toList()
    ..sort((left, right) => right.value.compareTo(left.value));
  if (ordered.isEmpty || ordered.first.value == 0) {
    return (language: null, confidence: 0.3, reason: '拉丁字母不足以可靠区分候选语种');
  }
  final second = ordered.length > 1 ? ordered[1].value : 0;
  final margin = ordered.first.value - second;
  final confidence = (0.52 + margin * 0.1).clamp(0.0, 0.92);
  return (
    language: confidence >= 0.6 ? ordered.first.key : null,
    confidence: confidence,
    reason: confidence >= 0.6 ? '检测到主要语言特征词' : '候选语种证据不足',
  );
}
