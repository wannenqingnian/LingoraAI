// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get automaticTranslation => 'Traducción en tiempo real';

  @override
  String get automaticTranslationCloud =>
      'Al hacer una pausa al escribir, el texto podría enviarse al servicio en la nube configurado.';

  @override
  String get cloudBlockedOffline =>
      'El modo sin conexión estricto bloquea la traducción en la nube.';

  @override
  String get settings => 'Ajustes';

  @override
  String get interfaceLanguage => 'Idioma de la aplicación';

  @override
  String get systemLanguage => 'Predeterminado del sistema';

  @override
  String get languageSaveFailed =>
      'No se pudo guardar el idioma de la aplicación.';

  @override
  String get translationStyle => 'Estilo de traducción';

  @override
  String get glossary => 'Glosario';

  @override
  String get enableIncognito => 'Activar el modo incógnito';

  @override
  String get disableIncognito => 'Desactivar el modo incógnito';

  @override
  String incognitoModeLabel(String mode) {
    return '$mode · Incógnito';
  }

  @override
  String get translationHistory => 'Historial de traducciones';

  @override
  String get localTranslation => 'En el dispositivo';

  @override
  String get cloudTranslation => 'Traducción en la nube';

  @override
  String get hybridTranslation => 'Priorizar el dispositivo';

  @override
  String get loadingModelConfig => 'Cargando la configuración del modelo';

  @override
  String get cloudNotConfigured =>
      'El servicio de traducción en la nube no está configurado';

  @override
  String get localModel => 'Modelo en el dispositivo';

  @override
  String cloudFallbackLabel(String model) {
    return '$model · Nube como alternativa';
  }

  @override
  String get cloudFallback =>
      'Usar la nube si el modelo local no está disponible';

  @override
  String get importModel => 'Importar modelo';

  @override
  String get reimportModel => 'Volver a importar';

  @override
  String get modelCenter => 'Centro de modelos';

  @override
  String activeStyle(String style) {
    return 'Estilo · $style';
  }

  @override
  String get sourceText => 'Texto original';

  @override
  String get targetText => 'Traducción';

  @override
  String get autoDetect => 'Detectar automáticamente';

  @override
  String get swapLanguages => 'Intercambiar idiomas';

  @override
  String get chooseSourceLanguage => 'Elegir idioma de origen';

  @override
  String get chooseTargetLanguage => 'Elegir idioma de destino';

  @override
  String get sourceInputHint => 'Escribe o pega el texto original';

  @override
  String get speech => 'Voz';

  @override
  String get conversation => 'Cara a cara';

  @override
  String get photoTranslation => 'Traducción de fotos';

  @override
  String get stop => 'Detener';

  @override
  String get translate => 'Traducir';

  @override
  String get removeFavorite => 'Quitar de favoritos';

  @override
  String get addFavorite => 'Guardar traducción en favoritos';

  @override
  String get copyTranslation => 'Copiar traducción';

  @override
  String get speakTranslation => 'Leer traducción en voz alta';

  @override
  String get resumeSpeech => 'Reanudar lectura';

  @override
  String get pauseSpeech => 'Pausar lectura';

  @override
  String get stopSpeech => 'Detener lectura';

  @override
  String get shareTranslation => 'Compartir el original y la traducción';

  @override
  String get configureCloud =>
      'Configura un servicio de traducción HTTPS en Ajustes.';

  @override
  String get configureTranslation =>
      'Descarga o importa un modelo desde el centro de modelos, o configura la traducción en la nube en Ajustes.';

  @override
  String get speakSource => 'Leer el original en voz alta';

  @override
  String get slowTranslation =>
      'Cargando el modelo y traduciendo. La primera ejecución puede tardar un poco.';

  @override
  String get translationMode => 'Modo de traducción';

  @override
  String get privacy => 'Privacidad';
}
