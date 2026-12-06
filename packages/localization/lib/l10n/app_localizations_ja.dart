// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get automaticTranslation => 'リアルタイム翻訳';

  @override
  String get automaticTranslationCloud =>
      '入力を一時停止すると、設定済みのクラウドサービスに原文が送信されることがあります。';

  @override
  String get cloudBlockedOffline => '厳格なオフラインモードでクラウド翻訳がブロックされています。';

  @override
  String get settings => '設定';

  @override
  String get interfaceLanguage => '表示言語';

  @override
  String get systemLanguage => 'システムの既定';

  @override
  String get languageSaveFailed => '表示言語を保存できませんでした。';

  @override
  String get translationStyle => '翻訳スタイル';

  @override
  String get glossary => '用語集';

  @override
  String get enableIncognito => 'シークレットモードをオンにする';

  @override
  String get disableIncognito => 'シークレットモードをオフにする';

  @override
  String incognitoModeLabel(String mode) {
    return '$mode · シークレット';
  }

  @override
  String get translationHistory => '翻訳履歴';

  @override
  String get localTranslation => '端末で翻訳';

  @override
  String get cloudTranslation => 'クラウド翻訳';

  @override
  String get hybridTranslation => '端末での翻訳を優先';

  @override
  String get loadingModelConfig => 'モデル設定を読み込み中';

  @override
  String get cloudNotConfigured => 'クラウド翻訳サービスが未設定です';

  @override
  String get localModel => '端末のモデル';

  @override
  String cloudFallbackLabel(String model) {
    return '$model · クラウドで補完';
  }

  @override
  String get cloudFallback => '端末のモデルが使えない場合はクラウドを使用';

  @override
  String get importModel => 'モデルを読み込む';

  @override
  String get reimportModel => '再読み込み';

  @override
  String get modelCenter => 'モデルセンター';

  @override
  String activeStyle(String style) {
    return 'スタイル · $style';
  }

  @override
  String get sourceText => '原文';

  @override
  String get targetText => '訳文';

  @override
  String get autoDetect => '自動検出';

  @override
  String get swapLanguages => '言語を入れ替える';

  @override
  String get chooseSourceLanguage => '原文の言語を選択';

  @override
  String get chooseTargetLanguage => '訳文の言語を選択';

  @override
  String get sourceInputHint => '原文を入力または貼り付け';

  @override
  String get speech => '音声';

  @override
  String get conversation => '対面会話';

  @override
  String get photoTranslation => '写真翻訳';

  @override
  String get stop => '停止';

  @override
  String get translate => '翻訳';

  @override
  String get removeFavorite => 'お気に入りから削除';

  @override
  String get addFavorite => '訳文をお気に入りに追加';

  @override
  String get copyTranslation => '訳文をコピー';

  @override
  String get speakTranslation => '訳文を読み上げる';

  @override
  String get resumeSpeech => '読み上げを再開';

  @override
  String get pauseSpeech => '読み上げを一時停止';

  @override
  String get stopSpeech => '読み上げを停止';

  @override
  String get shareTranslation => '原文と訳文を共有';

  @override
  String get configureCloud => '設定から HTTPS クラウド翻訳サービスを設定してください。';

  @override
  String get configureTranslation =>
      'モデルセンターからモデルをダウンロードまたは読み込むか、設定でクラウド翻訳を設定してください。';

  @override
  String get speakSource => '原文を読み上げる';

  @override
  String get slowTranslation => 'モデルを読み込んで翻訳しています。初回は時間がかかることがあります。';

  @override
  String get translationMode => '翻訳モード';

  @override
  String get privacy => 'プライバシー';
}
