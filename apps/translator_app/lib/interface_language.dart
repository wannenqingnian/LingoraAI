import 'package:flutter/material.dart';

import 'l10n/app_localizations.dart';
import 'translation_mode.dart';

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

extension TranslationModeLabel on TranslationMode {
  String localizedLabel(AppLocalizations strings) => switch (this) {
    TranslationMode.local => strings.localTranslation,
    TranslationMode.cloud => strings.cloudTranslation,
    TranslationMode.hybrid => strings.hybridTranslation,
  };
}
