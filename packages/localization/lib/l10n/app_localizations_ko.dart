// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Korean (`ko`).
class AppLocalizationsKo extends AppLocalizations {
  AppLocalizationsKo([String locale = 'ko']) : super(locale);

  @override
  String get automaticTranslation => '실시간 번역';

  @override
  String get automaticTranslationCloud =>
      '입력을 잠시 멈추면 설정된 클라우드 서비스로 원문을 보낼 수 있습니다.';

  @override
  String get cloudBlockedOffline => '엄격한 오프라인 모드에서는 클라우드 번역이 차단됩니다.';

  @override
  String get settings => '설정';

  @override
  String get interfaceLanguage => '앱 언어';

  @override
  String get systemLanguage => '시스템 기본값';

  @override
  String get languageSaveFailed => '앱 언어를 저장할 수 없습니다.';

  @override
  String get translationStyle => '번역 스타일';

  @override
  String get glossary => '용어집';

  @override
  String get enableIncognito => '시크릿 모드 켜기';

  @override
  String get disableIncognito => '시크릿 모드 끄기';

  @override
  String incognitoModeLabel(String mode) {
    return '$mode · 시크릿';
  }

  @override
  String get translationHistory => '번역 기록';

  @override
  String get localTranslation => '기기에서 번역';

  @override
  String get cloudTranslation => '클라우드 번역';

  @override
  String get hybridTranslation => '기기 번역 우선';

  @override
  String get loadingModelConfig => '모델 설정 불러오는 중';

  @override
  String get cloudNotConfigured => '클라우드 번역 서비스가 설정되지 않았습니다';

  @override
  String get localModel => '기기 내 모델';

  @override
  String cloudFallbackLabel(String model) {
    return '$model · 클라우드 대체';
  }

  @override
  String get cloudFallback => '기기 내 모델을 사용할 수 없으면 클라우드 사용';

  @override
  String get importModel => '모델 가져오기';

  @override
  String get reimportModel => '다시 가져오기';

  @override
  String get modelCenter => '모델 센터';

  @override
  String activeStyle(String style) {
    return '스타일 · $style';
  }

  @override
  String get sourceText => '원문';

  @override
  String get targetText => '번역문';

  @override
  String get autoDetect => '자동 감지';

  @override
  String get swapLanguages => '언어 바꾸기';

  @override
  String get chooseSourceLanguage => '원문 언어 선택';

  @override
  String get chooseTargetLanguage => '번역 대상 언어 선택';

  @override
  String get sourceInputHint => '원문 입력 또는 붙여넣기';

  @override
  String get speech => '음성';

  @override
  String get conversation => '대면 대화';

  @override
  String get photoTranslation => '사진 번역';

  @override
  String get stop => '중지';

  @override
  String get translate => '번역';

  @override
  String get removeFavorite => '즐겨찾기에서 삭제';

  @override
  String get addFavorite => '번역문을 즐겨찾기에 추가';

  @override
  String get copyTranslation => '번역문 복사';

  @override
  String get speakTranslation => '번역문 듣기';

  @override
  String get resumeSpeech => '읽기 재개';

  @override
  String get pauseSpeech => '읽기 일시정지';

  @override
  String get stopSpeech => '읽기 중지';

  @override
  String get shareTranslation => '원문과 번역문 공유';

  @override
  String get configureCloud => '설정에서 HTTPS 클라우드 번역 서비스를 구성하세요.';

  @override
  String get configureTranslation =>
      '모델 센터에서 모델을 다운로드하거나 가져오거나 설정에서 클라우드 번역을 구성하세요.';

  @override
  String get speakSource => '원문 듣기';

  @override
  String get slowTranslation => '모델을 불러오고 번역하는 중입니다. 처음에는 시간이 걸릴 수 있습니다.';

  @override
  String get translationMode => '번역 모드';

  @override
  String get privacy => '개인정보 보호';
}
