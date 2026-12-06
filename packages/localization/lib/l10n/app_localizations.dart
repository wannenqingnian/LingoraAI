import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_de.dart';
import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_fr.dart';
import 'app_localizations_ja.dart';
import 'app_localizations_ko.dart';
import 'app_localizations_pt.dart';
import 'app_localizations_ru.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('zh'),
    Locale('ar'),
    Locale('de'),
    Locale('en'),
    Locale('es'),
    Locale('fr'),
    Locale('ja'),
    Locale('ko'),
    Locale('pt'),
    Locale('ru'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  ];

  /// No description provided for @automaticTranslation.
  ///
  /// In zh, this message translates to:
  /// **'实时翻译'**
  String get automaticTranslation;

  /// No description provided for @automaticTranslationCloud.
  ///
  /// In zh, this message translates to:
  /// **'开启后，暂停输入时可能将原文发送到已配置的云端服务。'**
  String get automaticTranslationCloud;

  /// No description provided for @cloudBlockedOffline.
  ///
  /// In zh, this message translates to:
  /// **'严格离线模式已阻止云端翻译。'**
  String get cloudBlockedOffline;

  /// No description provided for @settings.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get settings;

  /// No description provided for @interfaceLanguage.
  ///
  /// In zh, this message translates to:
  /// **'界面语言'**
  String get interfaceLanguage;

  /// No description provided for @systemLanguage.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get systemLanguage;

  /// No description provided for @languageSaveFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法保存界面语言。'**
  String get languageSaveFailed;

  /// No description provided for @translationStyle.
  ///
  /// In zh, this message translates to:
  /// **'翻译风格'**
  String get translationStyle;

  /// No description provided for @glossary.
  ///
  /// In zh, this message translates to:
  /// **'术语库'**
  String get glossary;

  /// No description provided for @enableIncognito.
  ///
  /// In zh, this message translates to:
  /// **'开启无痕模式'**
  String get enableIncognito;

  /// No description provided for @disableIncognito.
  ///
  /// In zh, this message translates to:
  /// **'关闭无痕模式'**
  String get disableIncognito;

  /// No description provided for @incognitoModeLabel.
  ///
  /// In zh, this message translates to:
  /// **'{mode} · 无痕'**
  String incognitoModeLabel(String mode);

  /// No description provided for @translationHistory.
  ///
  /// In zh, this message translates to:
  /// **'翻译历史'**
  String get translationHistory;

  /// No description provided for @localTranslation.
  ///
  /// In zh, this message translates to:
  /// **'本地离线'**
  String get localTranslation;

  /// No description provided for @cloudTranslation.
  ///
  /// In zh, this message translates to:
  /// **'云端翻译'**
  String get cloudTranslation;

  /// No description provided for @hybridTranslation.
  ///
  /// In zh, this message translates to:
  /// **'本地优先 · 智能切换'**
  String get hybridTranslation;

  /// No description provided for @loadingModelConfig.
  ///
  /// In zh, this message translates to:
  /// **'正在读取模型配置'**
  String get loadingModelConfig;

  /// No description provided for @cloudNotConfigured.
  ///
  /// In zh, this message translates to:
  /// **'未配置云端翻译服务'**
  String get cloudNotConfigured;

  /// No description provided for @localModel.
  ///
  /// In zh, this message translates to:
  /// **'本地模型'**
  String get localModel;

  /// No description provided for @cloudFallbackLabel.
  ///
  /// In zh, this message translates to:
  /// **'{model} · 云端备用'**
  String cloudFallbackLabel(String model);

  /// No description provided for @cloudFallback.
  ///
  /// In zh, this message translates to:
  /// **'本地模型不可用时使用云端'**
  String get cloudFallback;

  /// No description provided for @importModel.
  ///
  /// In zh, this message translates to:
  /// **'导入模型'**
  String get importModel;

  /// No description provided for @reimportModel.
  ///
  /// In zh, this message translates to:
  /// **'重新导入'**
  String get reimportModel;

  /// No description provided for @modelCenter.
  ///
  /// In zh, this message translates to:
  /// **'模型中心'**
  String get modelCenter;

  /// No description provided for @activeStyle.
  ///
  /// In zh, this message translates to:
  /// **'风格 · {style}'**
  String activeStyle(String style);

  /// No description provided for @sourceText.
  ///
  /// In zh, this message translates to:
  /// **'原文'**
  String get sourceText;

  /// No description provided for @targetText.
  ///
  /// In zh, this message translates to:
  /// **'译文'**
  String get targetText;

  /// No description provided for @autoDetect.
  ///
  /// In zh, this message translates to:
  /// **'自动识别'**
  String get autoDetect;

  /// No description provided for @swapLanguages.
  ///
  /// In zh, this message translates to:
  /// **'交换语言'**
  String get swapLanguages;

  /// No description provided for @chooseSourceLanguage.
  ///
  /// In zh, this message translates to:
  /// **'选择原文语言'**
  String get chooseSourceLanguage;

  /// No description provided for @chooseTargetLanguage.
  ///
  /// In zh, this message translates to:
  /// **'选择译文语言'**
  String get chooseTargetLanguage;

  /// No description provided for @sourceInputHint.
  ///
  /// In zh, this message translates to:
  /// **'输入或粘贴原文'**
  String get sourceInputHint;

  /// No description provided for @speech.
  ///
  /// In zh, this message translates to:
  /// **'语音'**
  String get speech;

  /// No description provided for @conversation.
  ///
  /// In zh, this message translates to:
  /// **'面对面对话'**
  String get conversation;

  /// No description provided for @photoTranslation.
  ///
  /// In zh, this message translates to:
  /// **'拍照翻译'**
  String get photoTranslation;

  /// No description provided for @stop.
  ///
  /// In zh, this message translates to:
  /// **'停止'**
  String get stop;

  /// No description provided for @translate.
  ///
  /// In zh, this message translates to:
  /// **'翻译'**
  String get translate;

  /// No description provided for @removeFavorite.
  ///
  /// In zh, this message translates to:
  /// **'取消收藏'**
  String get removeFavorite;

  /// No description provided for @addFavorite.
  ///
  /// In zh, this message translates to:
  /// **'收藏译文'**
  String get addFavorite;

  /// No description provided for @copyTranslation.
  ///
  /// In zh, this message translates to:
  /// **'复制译文'**
  String get copyTranslation;

  /// No description provided for @speakTranslation.
  ///
  /// In zh, this message translates to:
  /// **'朗读译文'**
  String get speakTranslation;

  /// No description provided for @resumeSpeech.
  ///
  /// In zh, this message translates to:
  /// **'继续朗读'**
  String get resumeSpeech;

  /// No description provided for @pauseSpeech.
  ///
  /// In zh, this message translates to:
  /// **'暂停朗读'**
  String get pauseSpeech;

  /// No description provided for @stopSpeech.
  ///
  /// In zh, this message translates to:
  /// **'停止朗读'**
  String get stopSpeech;

  /// No description provided for @shareTranslation.
  ///
  /// In zh, this message translates to:
  /// **'分享原文和译文'**
  String get shareTranslation;

  /// No description provided for @configureCloud.
  ///
  /// In zh, this message translates to:
  /// **'请在设置中配置 HTTPS 云端翻译服务。'**
  String get configureCloud;

  /// No description provided for @configureTranslation.
  ///
  /// In zh, this message translates to:
  /// **'请从模型中心下载或导入模型，或在设置中配置云端翻译。'**
  String get configureTranslation;

  /// No description provided for @speakSource.
  ///
  /// In zh, this message translates to:
  /// **'朗读原文'**
  String get speakSource;

  /// No description provided for @slowTranslation.
  ///
  /// In zh, this message translates to:
  /// **'正在加载模型并生成译文。首次推理可能需要较长时间。'**
  String get slowTranslation;

  /// No description provided for @translationMode.
  ///
  /// In zh, this message translates to:
  /// **'翻译模式'**
  String get translationMode;

  /// No description provided for @privacy.
  ///
  /// In zh, this message translates to:
  /// **'隐私'**
  String get privacy;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
    'ar',
    'de',
    'en',
    'es',
    'fr',
    'ja',
    'ko',
    'pt',
    'ru',
    'zh',
  ].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+script codes are specified.
  switch (locale.languageCode) {
    case 'zh':
      {
        switch (locale.scriptCode) {
          case 'Hant':
            return AppLocalizationsZhHant();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'fr':
      return AppLocalizationsFr();
    case 'ja':
      return AppLocalizationsJa();
    case 'ko':
      return AppLocalizationsKo();
    case 'pt':
      return AppLocalizationsPt();
    case 'ru':
      return AppLocalizationsRu();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
