import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'package:app_core/app_core.dart';

const interfaceLanguages = {
  'zh': '简体中文',
  'zh-Hant': '繁體中文',
  'en': 'English',
  'ja': '日本語',
  'ko': '한국어',
  'fr': 'Français',
  'de': 'Deutsch',
  'es': 'Español',
  'ru': 'Русский',
  'ar': 'العربية',
  'pt': 'Português',
};

Locale? interfaceLocale(String tag) {
  for (final locale in AppLocalizations.supportedLocales) {
    if (locale.toLanguageTag() == tag) return locale;
  }
  return null;
}

Locale resolveSystemInterfaceLocale(List<Locale>? preferredLocales) {
  for (final locale in preferredLocales ?? const <Locale>[]) {
    final normalized = _normalizeInterfaceLocale(locale);
    if (interfaceLanguages.containsKey(normalized.toLanguageTag())) {
      return normalized;
    }
  }
  return const Locale('zh');
}

Locale _normalizeInterfaceLocale(Locale locale) {
  if (locale.languageCode != 'zh') {
    return Locale(locale.languageCode);
  }
  final traditional =
      locale.scriptCode == 'Hant' ||
      (locale.scriptCode == null &&
          const {'TW', 'HK', 'MO'}.contains(locale.countryCode));
  return traditional
      ? const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')
      : const Locale('zh');
}

extension TranslationModeLabel on TranslationMode {
  String localizedLabel(AppLocalizations strings) => switch (this) {
    TranslationMode.local => strings.localTranslation,
    TranslationMode.cloud => strings.cloudTranslation,
    TranslationMode.hybrid => strings.hybridTranslation,
  };
}
