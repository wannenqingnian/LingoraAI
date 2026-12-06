// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get automaticTranslation => 'Перевод в реальном времени';

  @override
  String get automaticTranslationCloud =>
      'Если вы приостановите ввод, текст может быть отправлен в настроенный облачный сервис.';

  @override
  String get cloudBlockedOffline =>
      'Строгий офлайн-режим блокирует облачный перевод.';

  @override
  String get settings => 'Настройки';

  @override
  String get interfaceLanguage => 'Язык приложения';

  @override
  String get systemLanguage => 'Язык системы';

  @override
  String get languageSaveFailed => 'Не удалось сохранить язык приложения.';

  @override
  String get translationStyle => 'Стиль перевода';

  @override
  String get glossary => 'Глоссарий';

  @override
  String get enableIncognito => 'Включить режим инкогнито';

  @override
  String get disableIncognito => 'Выключить режим инкогнито';

  @override
  String incognitoModeLabel(String mode) {
    return '$mode · Инкогнито';
  }

  @override
  String get translationHistory => 'История переводов';

  @override
  String get localTranslation => 'На устройстве';

  @override
  String get cloudTranslation => 'Облачный перевод';

  @override
  String get hybridTranslation => 'Приоритет устройства';

  @override
  String get loadingModelConfig => 'Загрузка настроек модели';

  @override
  String get cloudNotConfigured => 'Сервис облачного перевода не настроен';

  @override
  String get localModel => 'Локальная модель';

  @override
  String cloudFallbackLabel(String model) {
    return '$model · Облако в резерве';
  }

  @override
  String get cloudFallback =>
      'Использовать облако, если локальная модель недоступна';

  @override
  String get importModel => 'Импортировать модель';

  @override
  String get reimportModel => 'Импортировать заново';

  @override
  String get modelCenter => 'Центр моделей';

  @override
  String activeStyle(String style) {
    return 'Стиль · $style';
  }

  @override
  String get sourceText => 'Исходный текст';

  @override
  String get targetText => 'Перевод';

  @override
  String get autoDetect => 'Определять автоматически';

  @override
  String get swapLanguages => 'Поменять языки местами';

  @override
  String get chooseSourceLanguage => 'Выбрать исходный язык';

  @override
  String get chooseTargetLanguage => 'Выбрать язык перевода';

  @override
  String get sourceInputHint => 'Введите или вставьте текст';

  @override
  String get speech => 'Голос';

  @override
  String get conversation => 'Разговор';

  @override
  String get photoTranslation => 'Перевод фото';

  @override
  String get stop => 'Остановить';

  @override
  String get translate => 'Перевести';

  @override
  String get removeFavorite => 'Удалить из избранного';

  @override
  String get addFavorite => 'Добавить перевод в избранное';

  @override
  String get copyTranslation => 'Скопировать перевод';

  @override
  String get speakTranslation => 'Озвучить перевод';

  @override
  String get resumeSpeech => 'Продолжить озвучивание';

  @override
  String get pauseSpeech => 'Приостановить озвучивание';

  @override
  String get stopSpeech => 'Остановить озвучивание';

  @override
  String get shareTranslation => 'Поделиться текстом и переводом';

  @override
  String get configureCloud =>
      'Настройте облачный сервис перевода HTTPS в настройках.';

  @override
  String get configureTranslation =>
      'Скачайте или импортируйте модель из центра моделей либо настройте облачный перевод.';

  @override
  String get speakSource => 'Озвучить исходный текст';

  @override
  String get slowTranslation =>
      'Загружается модель и выполняется перевод. Первый запуск может занять время.';

  @override
  String get translationMode => 'Режим перевода';

  @override
  String get privacy => 'Конфиденциальность';
}
