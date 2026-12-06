enum TranslationMode {
  local,
  cloud,
  hybrid;

  static TranslationMode fromName(String value) =>
      TranslationMode.values.firstWhere(
        (mode) => mode.name == value,
        orElse: () => TranslationMode.local,
      );
}

typedef TranslationModeSettings = ({
  TranslationMode mode,
  String endpoint,
  String provider,
  String model,
});

typedef TranslationSessionSettings = ({
  TranslationModeSettings settings,
  String apiKey,
});

void validateTranslationModeSettings(TranslationModeSettings settings) {
  if (settings.provider.length > 128 || settings.model.length > 128) {
    throw const FormatException('云端服务标识过长。');
  }
  if (settings.mode == TranslationMode.local) return;
  final endpoint = settings.endpoint.trim();
  final uri = Uri.tryParse(endpoint);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    throw const FormatException('云端翻译地址必须是 HTTPS 地址。');
  }
}
