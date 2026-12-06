// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get automaticTranslation => 'Live-Übersetzung';

  @override
  String get automaticTranslationCloud =>
      'Bei einer Eingabepause kann dein Text an den eingerichteten Cloud-Dienst gesendet werden.';

  @override
  String get cloudBlockedOffline =>
      'Der strikte Offline-Modus blockiert die Cloud-Übersetzung.';

  @override
  String get settings => 'Einstellungen';

  @override
  String get interfaceLanguage => 'App-Sprache';

  @override
  String get systemLanguage => 'Systemstandard';

  @override
  String get languageSaveFailed =>
      'App-Sprache konnte nicht gespeichert werden.';

  @override
  String get translationStyle => 'Übersetzungsstil';

  @override
  String get glossary => 'Glossar';

  @override
  String get enableIncognito => 'Inkognitomodus aktivieren';

  @override
  String get disableIncognito => 'Inkognitomodus deaktivieren';

  @override
  String incognitoModeLabel(String mode) {
    return '$mode · Inkognito';
  }

  @override
  String get translationHistory => 'Übersetzungsverlauf';

  @override
  String get localTranslation => 'Auf dem Gerät';

  @override
  String get cloudTranslation => 'Cloud-Übersetzung';

  @override
  String get hybridTranslation => 'Gerät bevorzugen';

  @override
  String get loadingModelConfig => 'Modellkonfiguration wird geladen';

  @override
  String get cloudNotConfigured =>
      'Cloud-Übersetzungsdienst ist nicht eingerichtet';

  @override
  String get localModel => 'Lokales Modell';

  @override
  String cloudFallbackLabel(String model) {
    return '$model · Cloud als Ausweichlösung';
  }

  @override
  String get cloudFallback =>
      'Cloud verwenden, wenn das lokale Modell nicht verfügbar ist';

  @override
  String get importModel => 'Modell importieren';

  @override
  String get reimportModel => 'Erneut importieren';

  @override
  String get modelCenter => 'Modellcenter';

  @override
  String activeStyle(String style) {
    return 'Stil · $style';
  }

  @override
  String get sourceText => 'Ausgangstext';

  @override
  String get targetText => 'Übersetzung';

  @override
  String get autoDetect => 'Automatisch erkennen';

  @override
  String get swapLanguages => 'Sprachen tauschen';

  @override
  String get chooseSourceLanguage => 'Ausgangssprache auswählen';

  @override
  String get chooseTargetLanguage => 'Zielsprache auswählen';

  @override
  String get sourceInputHint => 'Text eingeben oder einfügen';

  @override
  String get speech => 'Spracheingabe';

  @override
  String get conversation => 'Gespräch';

  @override
  String get photoTranslation => 'Fotoübersetzung';

  @override
  String get stop => 'Stoppen';

  @override
  String get translate => 'Übersetzen';

  @override
  String get removeFavorite => 'Aus Favoriten entfernen';

  @override
  String get addFavorite => 'Übersetzung zu Favoriten hinzufügen';

  @override
  String get copyTranslation => 'Übersetzung kopieren';

  @override
  String get speakTranslation => 'Übersetzung vorlesen';

  @override
  String get resumeSpeech => 'Vorlesen fortsetzen';

  @override
  String get pauseSpeech => 'Vorlesen pausieren';

  @override
  String get stopSpeech => 'Vorlesen stoppen';

  @override
  String get shareTranslation => 'Ausgangstext und Übersetzung teilen';

  @override
  String get configureCloud =>
      'Richte in den Einstellungen einen HTTPS-Cloud-Übersetzungsdienst ein.';

  @override
  String get configureTranslation =>
      'Lade ein Modell aus dem Modellcenter herunter, importiere eines oder richte die Cloud-Übersetzung in den Einstellungen ein.';

  @override
  String get speakSource => 'Ausgangstext vorlesen';

  @override
  String get slowTranslation =>
      'Modell wird geladen und Text übersetzt. Der erste Durchlauf kann länger dauern.';

  @override
  String get translationMode => 'Übersetzungsmodus';

  @override
  String get privacy => 'Datenschutz';
}
