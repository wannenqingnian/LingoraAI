// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get automaticTranslation => 'الترجمة الفورية';

  @override
  String get automaticTranslationCloud =>
      'عند التوقف عن الكتابة، قد يُرسَل النص إلى الخدمة السحابية المُعدّة.';

  @override
  String get cloudBlockedOffline =>
      'يحظر وضع عدم الاتصال الصارم الترجمة السحابية.';

  @override
  String get settings => 'الإعدادات';

  @override
  String get interfaceLanguage => 'لغة التطبيق';

  @override
  String get systemLanguage => 'لغة النظام';

  @override
  String get languageSaveFailed => 'تعذّر حفظ لغة التطبيق.';

  @override
  String get translationStyle => 'أسلوب الترجمة';

  @override
  String get glossary => 'المسرد';

  @override
  String get enableIncognito => 'تشغيل وضع التصفح الخفي';

  @override
  String get disableIncognito => 'إيقاف وضع التصفح الخفي';

  @override
  String incognitoModeLabel(String mode) {
    return '$mode · التصفح الخفي';
  }

  @override
  String get translationHistory => 'سجل الترجمة';

  @override
  String get localTranslation => 'على الجهاز';

  @override
  String get cloudTranslation => 'الترجمة السحابية';

  @override
  String get hybridTranslation => 'الأولوية للجهاز';

  @override
  String get loadingModelConfig => 'جارٍ تحميل إعدادات النموذج';

  @override
  String get cloudNotConfigured => 'خدمة الترجمة السحابية غير مُعدّة';

  @override
  String get localModel => 'نموذج على الجهاز';

  @override
  String cloudFallbackLabel(String model) {
    return '$model · السحابة بديلًا';
  }

  @override
  String get cloudFallback =>
      'استخدام السحابة عند تعذّر استخدام النموذج على الجهاز';

  @override
  String get importModel => 'استيراد نموذج';

  @override
  String get reimportModel => 'إعادة الاستيراد';

  @override
  String get modelCenter => 'مركز النماذج';

  @override
  String activeStyle(String style) {
    return 'الأسلوب · $style';
  }

  @override
  String get sourceText => 'النص الأصلي';

  @override
  String get targetText => 'الترجمة';

  @override
  String get autoDetect => 'الكشف تلقائيًا';

  @override
  String get swapLanguages => 'تبديل اللغتين';

  @override
  String get chooseSourceLanguage => 'اختيار لغة النص الأصلي';

  @override
  String get chooseTargetLanguage => 'اختيار لغة الترجمة';

  @override
  String get sourceInputHint => 'أدخل النص أو الصقه';

  @override
  String get speech => 'الصوت';

  @override
  String get conversation => 'محادثة وجهًا لوجه';

  @override
  String get photoTranslation => 'ترجمة الصور';

  @override
  String get stop => 'إيقاف';

  @override
  String get translate => 'ترجم';

  @override
  String get removeFavorite => 'إزالة من المفضّلة';

  @override
  String get addFavorite => 'حفظ الترجمة في المفضّلة';

  @override
  String get copyTranslation => 'نسخ الترجمة';

  @override
  String get speakTranslation => 'قراءة الترجمة بصوت عالٍ';

  @override
  String get resumeSpeech => 'متابعة القراءة';

  @override
  String get pauseSpeech => 'إيقاف القراءة مؤقتًا';

  @override
  String get stopSpeech => 'إيقاف القراءة';

  @override
  String get shareTranslation => 'مشاركة النص الأصلي والترجمة';

  @override
  String get configureCloud =>
      'أعِدّ خدمة ترجمة سحابية عبر HTTPS في الإعدادات.';

  @override
  String get configureTranslation =>
      'نزّل نموذجًا أو استورده من مركز النماذج، أو أعِدّ الترجمة السحابية في الإعدادات.';

  @override
  String get speakSource => 'قراءة النص الأصلي بصوت عالٍ';

  @override
  String get slowTranslation =>
      'جارٍ تحميل النموذج وإعداد الترجمة. قد يستغرق التشغيل الأول بعض الوقت.';

  @override
  String get translationMode => 'وضع الترجمة';

  @override
  String get privacy => 'الخصوصية';
}
