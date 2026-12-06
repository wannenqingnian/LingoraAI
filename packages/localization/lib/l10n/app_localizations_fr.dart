// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get automaticTranslation => 'Traduction en temps réel';

  @override
  String get automaticTranslationCloud =>
      'Lorsque vous faites une pause, votre texte peut être envoyé au service cloud configuré.';

  @override
  String get cloudBlockedOffline =>
      'Le mode hors ligne strict bloque la traduction dans le cloud.';

  @override
  String get settings => 'Paramètres';

  @override
  String get interfaceLanguage => 'Langue de l’application';

  @override
  String get systemLanguage => 'Par défaut du système';

  @override
  String get languageSaveFailed =>
      'Impossible d’enregistrer la langue de l’application.';

  @override
  String get translationStyle => 'Style de traduction';

  @override
  String get glossary => 'Glossaire';

  @override
  String get enableIncognito => 'Activer le mode privé';

  @override
  String get disableIncognito => 'Désactiver le mode privé';

  @override
  String incognitoModeLabel(String mode) {
    return '$mode · Mode privé';
  }

  @override
  String get translationHistory => 'Historique des traductions';

  @override
  String get localTranslation => 'Sur l’appareil';

  @override
  String get cloudTranslation => 'Traduction dans le cloud';

  @override
  String get hybridTranslation => 'Appareil en priorité';

  @override
  String get loadingModelConfig => 'Chargement de la configuration du modèle';

  @override
  String get cloudNotConfigured =>
      'Le service de traduction dans le cloud n’est pas configuré';

  @override
  String get localModel => 'Modèle sur l’appareil';

  @override
  String cloudFallbackLabel(String model) {
    return '$model · Cloud en secours';
  }

  @override
  String get cloudFallback =>
      'Utiliser le cloud si le modèle local est indisponible';

  @override
  String get importModel => 'Importer un modèle';

  @override
  String get reimportModel => 'Réimporter';

  @override
  String get modelCenter => 'Centre des modèles';

  @override
  String activeStyle(String style) {
    return 'Style · $style';
  }

  @override
  String get sourceText => 'Texte source';

  @override
  String get targetText => 'Traduction';

  @override
  String get autoDetect => 'Détection automatique';

  @override
  String get swapLanguages => 'Inverser les langues';

  @override
  String get chooseSourceLanguage => 'Choisir la langue source';

  @override
  String get chooseTargetLanguage => 'Choisir la langue cible';

  @override
  String get sourceInputHint => 'Saisir ou coller le texte source';

  @override
  String get speech => 'Voix';

  @override
  String get conversation => 'Face à face';

  @override
  String get photoTranslation => 'Traduction de photos';

  @override
  String get stop => 'Arrêter';

  @override
  String get translate => 'Traduire';

  @override
  String get removeFavorite => 'Retirer des favoris';

  @override
  String get addFavorite => 'Ajouter la traduction aux favoris';

  @override
  String get copyTranslation => 'Copier la traduction';

  @override
  String get speakTranslation => 'Lire la traduction à voix haute';

  @override
  String get resumeSpeech => 'Reprendre la lecture';

  @override
  String get pauseSpeech => 'Mettre la lecture en pause';

  @override
  String get stopSpeech => 'Arrêter la lecture';

  @override
  String get shareTranslation => 'Partager le texte source et la traduction';

  @override
  String get configureCloud =>
      'Configurez un service de traduction HTTPS dans les paramètres.';

  @override
  String get configureTranslation =>
      'Téléchargez ou importez un modèle depuis le centre des modèles, ou configurez la traduction dans le cloud dans les paramètres.';

  @override
  String get speakSource => 'Lire le texte source à voix haute';

  @override
  String get slowTranslation =>
      'Le modèle se charge et la traduction est en cours. La première exécution peut prendre du temps.';

  @override
  String get translationMode => 'Mode de traduction';

  @override
  String get privacy => 'Confidentialité';
}
