// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppLocalizationsPt extends AppLocalizations {
  AppLocalizationsPt([String locale = 'pt']) : super(locale);

  @override
  String get automaticTranslation => 'Tradução em tempo real';

  @override
  String get automaticTranslationCloud =>
      'Ao fazer uma pausa na digitação, o texto pode ser enviado ao serviço de nuvem configurado.';

  @override
  String get cloudBlockedOffline =>
      'O modo offline estrito bloqueia a tradução na nuvem.';

  @override
  String get settings => 'Configurações';

  @override
  String get interfaceLanguage => 'Idioma do aplicativo';

  @override
  String get systemLanguage => 'Padrão do sistema';

  @override
  String get languageSaveFailed =>
      'Não foi possível salvar o idioma do aplicativo.';

  @override
  String get translationStyle => 'Estilo de tradução';

  @override
  String get glossary => 'Glossário';

  @override
  String get enableIncognito => 'Ativar modo anônimo';

  @override
  String get disableIncognito => 'Desativar modo anônimo';

  @override
  String incognitoModeLabel(String mode) {
    return '$mode · Anônimo';
  }

  @override
  String get translationHistory => 'Histórico de traduções';

  @override
  String get localTranslation => 'No dispositivo';

  @override
  String get cloudTranslation => 'Tradução na nuvem';

  @override
  String get hybridTranslation => 'Priorizar o dispositivo';

  @override
  String get loadingModelConfig => 'Carregando a configuração do modelo';

  @override
  String get cloudNotConfigured =>
      'O serviço de tradução na nuvem não está configurado';

  @override
  String get localModel => 'Modelo no dispositivo';

  @override
  String cloudFallbackLabel(String model) {
    return '$model · Nuvem como alternativa';
  }

  @override
  String get cloudFallback =>
      'Usar a nuvem quando o modelo local estiver indisponível';

  @override
  String get importModel => 'Importar modelo';

  @override
  String get reimportModel => 'Importar novamente';

  @override
  String get modelCenter => 'Central de modelos';

  @override
  String activeStyle(String style) {
    return 'Estilo · $style';
  }

  @override
  String get sourceText => 'Texto original';

  @override
  String get targetText => 'Tradução';

  @override
  String get autoDetect => 'Detectar automaticamente';

  @override
  String get swapLanguages => 'Inverter idiomas';

  @override
  String get chooseSourceLanguage => 'Escolher idioma de origem';

  @override
  String get chooseTargetLanguage => 'Escolher idioma de destino';

  @override
  String get sourceInputHint => 'Digite ou cole o texto original';

  @override
  String get speech => 'Voz';

  @override
  String get conversation => 'Cara a cara';

  @override
  String get photoTranslation => 'Tradução de fotos';

  @override
  String get stop => 'Parar';

  @override
  String get translate => 'Traduzir';

  @override
  String get removeFavorite => 'Remover dos favoritos';

  @override
  String get addFavorite => 'Salvar tradução nos favoritos';

  @override
  String get copyTranslation => 'Copiar tradução';

  @override
  String get speakTranslation => 'Ler tradução em voz alta';

  @override
  String get resumeSpeech => 'Retomar leitura';

  @override
  String get pauseSpeech => 'Pausar leitura';

  @override
  String get stopSpeech => 'Parar leitura';

  @override
  String get shareTranslation => 'Compartilhar o original e a tradução';

  @override
  String get configureCloud =>
      'Configure um serviço de tradução HTTPS em Configurações.';

  @override
  String get configureTranslation =>
      'Baixe ou importe um modelo pela Central de modelos ou configure a tradução na nuvem em Configurações.';

  @override
  String get speakSource => 'Ler o original em voz alta';

  @override
  String get slowTranslation =>
      'Carregando o modelo e traduzindo. A primeira execução pode demorar.';

  @override
  String get translationMode => 'Modo de tradução';

  @override
  String get privacy => 'Privacidade';
}
