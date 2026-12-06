// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get automaticTranslation => '实时翻译';

  @override
  String get automaticTranslationCloud => '开启后，暂停输入时可能将原文发送到已配置的云端服务。';

  @override
  String get cloudBlockedOffline => '严格离线模式已阻止云端翻译。';

  @override
  String get settings => '设置';

  @override
  String get interfaceLanguage => '界面语言';

  @override
  String get systemLanguage => '跟随系统';

  @override
  String get languageSaveFailed => '无法保存界面语言。';

  @override
  String get translationStyle => '翻译风格';

  @override
  String get glossary => '术语库';

  @override
  String get enableIncognito => '开启无痕模式';

  @override
  String get disableIncognito => '关闭无痕模式';

  @override
  String incognitoModeLabel(String mode) {
    return '$mode · 无痕';
  }

  @override
  String get translationHistory => '翻译历史';

  @override
  String get localTranslation => '本地离线';

  @override
  String get cloudTranslation => '云端翻译';

  @override
  String get hybridTranslation => '本地优先 · 智能切换';

  @override
  String get loadingModelConfig => '正在读取模型配置';

  @override
  String get cloudNotConfigured => '未配置云端翻译服务';

  @override
  String get localModel => '本地模型';

  @override
  String cloudFallbackLabel(String model) {
    return '$model · 云端备用';
  }

  @override
  String get cloudFallback => '本地模型不可用时使用云端';

  @override
  String get importModel => '导入模型';

  @override
  String get reimportModel => '重新导入';

  @override
  String get modelCenter => '模型中心';

  @override
  String activeStyle(String style) {
    return '风格 · $style';
  }

  @override
  String get sourceText => '原文';

  @override
  String get targetText => '译文';

  @override
  String get autoDetect => '自动识别';

  @override
  String get swapLanguages => '交换语言';

  @override
  String get chooseSourceLanguage => '选择原文语言';

  @override
  String get chooseTargetLanguage => '选择译文语言';

  @override
  String get sourceInputHint => '输入或粘贴原文';

  @override
  String get speech => '语音';

  @override
  String get conversation => '面对面对话';

  @override
  String get photoTranslation => '拍照翻译';

  @override
  String get stop => '停止';

  @override
  String get translate => '翻译';

  @override
  String get removeFavorite => '取消收藏';

  @override
  String get addFavorite => '收藏译文';

  @override
  String get copyTranslation => '复制译文';

  @override
  String get speakTranslation => '朗读译文';

  @override
  String get resumeSpeech => '继续朗读';

  @override
  String get pauseSpeech => '暂停朗读';

  @override
  String get stopSpeech => '停止朗读';

  @override
  String get shareTranslation => '分享原文和译文';

  @override
  String get configureCloud => '请在设置中配置 HTTPS 云端翻译服务。';

  @override
  String get configureTranslation => '请从模型中心下载或导入模型，或在设置中配置云端翻译。';

  @override
  String get speakSource => '朗读原文';

  @override
  String get slowTranslation => '正在加载模型并生成译文。首次推理可能需要较长时间。';

  @override
  String get translationMode => '翻译模式';

  @override
  String get privacy => '隐私';
}

/// The translations for Chinese, using the Han script (`zh_Hant`).
class AppLocalizationsZhHant extends AppLocalizationsZh {
  AppLocalizationsZhHant() : super('zh_Hant');

  @override
  String get automaticTranslation => '即時翻譯';

  @override
  String get automaticTranslationCloud => '開啟後，暫停輸入時可能會將原文傳送到已設定的雲端服務。';

  @override
  String get cloudBlockedOffline => '嚴格離線模式已阻擋雲端翻譯。';

  @override
  String get settings => '設定';

  @override
  String get interfaceLanguage => '介面語言';

  @override
  String get systemLanguage => '跟隨系統';

  @override
  String get languageSaveFailed => '無法儲存介面語言。';

  @override
  String get translationStyle => '翻譯風格';

  @override
  String get glossary => '術語庫';

  @override
  String get enableIncognito => '開啟無痕模式';

  @override
  String get disableIncognito => '關閉無痕模式';

  @override
  String incognitoModeLabel(String mode) {
    return '$mode · 無痕';
  }

  @override
  String get translationHistory => '翻譯記錄';

  @override
  String get localTranslation => '本機離線';

  @override
  String get cloudTranslation => '雲端翻譯';

  @override
  String get hybridTranslation => '本機優先 · 智慧切換';

  @override
  String get loadingModelConfig => '正在讀取模型設定';

  @override
  String get cloudNotConfigured => '尚未設定雲端翻譯服務';

  @override
  String get localModel => '本機模型';

  @override
  String cloudFallbackLabel(String model) {
    return '$model · 雲端備援';
  }

  @override
  String get cloudFallback => '本機模型無法使用時改用雲端';

  @override
  String get importModel => '匯入模型';

  @override
  String get reimportModel => '重新匯入';

  @override
  String get modelCenter => '模型中心';

  @override
  String activeStyle(String style) {
    return '風格 · $style';
  }

  @override
  String get sourceText => '原文';

  @override
  String get targetText => '譯文';

  @override
  String get autoDetect => '自動偵測';

  @override
  String get swapLanguages => '交換語言';

  @override
  String get chooseSourceLanguage => '選擇原文語言';

  @override
  String get chooseTargetLanguage => '選擇譯文語言';

  @override
  String get sourceInputHint => '輸入或貼上原文';

  @override
  String get speech => '語音';

  @override
  String get conversation => '面對面對話';

  @override
  String get photoTranslation => '拍照翻譯';

  @override
  String get stop => '停止';

  @override
  String get translate => '翻譯';

  @override
  String get removeFavorite => '取消收藏';

  @override
  String get addFavorite => '收藏譯文';

  @override
  String get copyTranslation => '複製譯文';

  @override
  String get speakTranslation => '朗讀譯文';

  @override
  String get resumeSpeech => '繼續朗讀';

  @override
  String get pauseSpeech => '暫停朗讀';

  @override
  String get stopSpeech => '停止朗讀';

  @override
  String get shareTranslation => '分享原文及譯文';

  @override
  String get configureCloud => '請在設定中設定 HTTPS 雲端翻譯服務。';

  @override
  String get configureTranslation => '請從模型中心下載或匯入模型，或在設定中設定雲端翻譯。';

  @override
  String get speakSource => '朗讀原文';

  @override
  String get slowTranslation => '正在載入模型並產生譯文。首次推論可能需要較長時間。';

  @override
  String get translationMode => '翻譯模式';

  @override
  String get privacy => '隱私';
}
