// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get automaticTranslation => 'Live translation';

  @override
  String get automaticTranslationCloud =>
      'When you pause typing, your text may be sent to the configured cloud service.';

  @override
  String get cloudBlockedOffline =>
      'Strict offline mode blocks cloud translation.';

  @override
  String get settings => 'Settings';

  @override
  String get interfaceLanguage => 'App language';

  @override
  String get systemLanguage => 'System default';

  @override
  String get languageSaveFailed => 'Could not save the app language.';

  @override
  String get translationStyle => 'Translation style';

  @override
  String get glossary => 'Glossary';

  @override
  String get enableIncognito => 'Turn on incognito mode';

  @override
  String get disableIncognito => 'Turn off incognito mode';

  @override
  String incognitoModeLabel(String mode) {
    return '$mode · Incognito';
  }

  @override
  String get translationHistory => 'Translation history';

  @override
  String get localTranslation => 'On-device';

  @override
  String get cloudTranslation => 'Cloud translation';

  @override
  String get hybridTranslation => 'On-device first';

  @override
  String get loadingModelConfig => 'Loading model configuration';

  @override
  String get cloudNotConfigured =>
      'Cloud translation service is not configured';

  @override
  String get localModel => 'On-device model';

  @override
  String cloudFallbackLabel(String model) {
    return '$model · Cloud fallback';
  }

  @override
  String get cloudFallback =>
      'Use the cloud when the on-device model is unavailable';

  @override
  String get importModel => 'Import model';

  @override
  String get reimportModel => 'Import again';

  @override
  String get modelCenter => 'Model center';

  @override
  String activeStyle(String style) {
    return 'Style · $style';
  }

  @override
  String get sourceText => 'Source text';

  @override
  String get targetText => 'Translation';

  @override
  String get autoDetect => 'Detect automatically';

  @override
  String get swapLanguages => 'Swap languages';

  @override
  String get chooseSourceLanguage => 'Choose source language';

  @override
  String get chooseTargetLanguage => 'Choose target language';

  @override
  String get sourceInputHint => 'Enter or paste text';

  @override
  String get speech => 'Voice';

  @override
  String get conversation => 'Face-to-face';

  @override
  String get photoTranslation => 'Photo translation';

  @override
  String get stop => 'Stop';

  @override
  String get translate => 'Translate';

  @override
  String get removeFavorite => 'Remove from favorites';

  @override
  String get addFavorite => 'Save translation to favorites';

  @override
  String get copyTranslation => 'Copy translation';

  @override
  String get speakTranslation => 'Read translation aloud';

  @override
  String get resumeSpeech => 'Resume reading';

  @override
  String get pauseSpeech => 'Pause reading';

  @override
  String get stopSpeech => 'Stop reading';

  @override
  String get shareTranslation => 'Share source and translation';

  @override
  String get configureCloud =>
      'Set up an HTTPS cloud translation service in Settings.';

  @override
  String get configureTranslation =>
      'Download or import a model from the model center, or set up cloud translation in Settings.';

  @override
  String get speakSource => 'Read source aloud';

  @override
  String get slowTranslation =>
      'Loading the model and translating. The first run may take a while.';

  @override
  String get translationMode => 'Translation mode';

  @override
  String get privacy => 'Privacy';
}
