enum CloudTranslationProvider {
  custom('自定义 HTTPS 服务'),
  google(
    'Google Cloud Translation',
    'https://translation.googleapis.com/language/translate/v2',
  ),
  microsoft(
    '微软翻译（Bing / Azure）',
    'https://api.cognitive.microsofttranslator.com/translate',
  ),
  baidu('百度翻译', 'https://fanyi-api.baidu.com/api/trans/vip/translate'),
  deepLFree('DeepL API Free', 'https://api-free.deepl.com/v2/translate'),
  deepLPro('DeepL API Pro', 'https://api.deepl.com/v2/translate');

  const CloudTranslationProvider(this.label, [this.endpoint = '']);

  final String label;
  final String endpoint;

  static CloudTranslationProvider forEndpoint(String endpoint) {
    final uri = Uri.tryParse(endpoint.trim());
    return values.firstWhere(
      (provider) =>
          provider.endpoint.isNotEmpty && Uri.parse(provider.endpoint) == uri,
      orElse: () => custom,
    );
  }
}
