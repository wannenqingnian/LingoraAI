import 'package:flutter/material.dart' hide InputDecoration, Text;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/l10n/app_localizations.dart';
import 'package:lingora_ai/l10n/ui_translations.dart';
import 'package:lingora_ai/language_names.dart';
import 'package:lingora_ai/ui_text.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const locales = [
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

  test('all supported interface languages have offline UI resources', () {
    for (final locale in locales) {
      final key = locale.scriptCode == 'Hant' ? 'zh_Hant' : locale.languageCode;
      expect(uiTranslations[key], isNotNull, reason: key);
      expect(uiTranslations[key]!.length, greaterThan(500), reason: key);
      expect(uiTranslations[key]!['设置'], isNotEmpty, reason: key);
      expect(
        UiText.translate('设置', locale),
        isNot(UiText.translate('翻译历史', locale)),
        reason: key,
      );
    }
    expect(UiText.translate('设置', const Locale('zh')), '设置');
    expect(UiText.translate('设置', const Locale('en')), 'Settings');
  });

  test('interpolated status text keeps runtime values', () {
    final translated = UiText.translate('删除 3 条翻译记录？', const Locale('en'));
    expect(translated, contains('3'));
    expect(RegExp(r'[\u3400-\u9fff]').hasMatch(translated), isFalse);
    expect(
      UiText.translate('Useful user text', const Locale('ar')),
      'Useful user text',
    );
  });

  test('reviewed OCR labels avoid English fallbacks and keep placeholders', () {
    const arabic = Locale('ar');
    expect(UiText.translate('快速 · PP-OCR', arabic), 'سريع · PP-OCR');
    expect(UiText.translate('相册选区翻译', arabic), 'ترجمة منطقة مختارة من الألبوم');
    expect(
      UiText.translate('译文：你好世界。查看原文和完整译文', arabic),
      'الترجمة: 你好世界. عرض النص الأصلي والترجمة الكاملة',
    );
    expect(
      UiText.translate('原图显示比例 50%', arabic),
      'نسبة عرض الصورة الأصلية 50%',
    );
  });

  test('hardware summaries use reviewed labels in every interface locale', () {
    const labels = ['核心', '内存', '剩余存储', '电量', '温度', '线程', '上下文', '帧每秒'];
    const reviewedSentences = [
      '本地离线优先',
      '文本翻译使用设备上的 Hy-MT3 权重。',
      '硬件与资源调度',
      '已根据 CPU 与内存能力选择推理参数。',
    ];
    for (final locale in locales) {
      final key = locale.scriptCode == 'Hant' ? 'zh_Hant' : locale.languageCode;
      for (final label in labels) {
        expect(uiTranslations[key]?[label], isNotEmpty, reason: '$key: $label');
      }
      for (final sentence in reviewedSentences) {
        expect(
          uiTranslations[key]?[sentence],
          allOf(isNotEmpty, isNot(sentence)),
          reason: '$key: $sentence',
        );
      }
    }
  });

  test('theme controls use reviewed labels in every interface locale', () {
    const labels = [
      '外观与主题',
      '可用',
      '未就绪',
      '液态玻璃',
      '冷矿灰分层、柔和圆角与高可读性',
      '深青绿',
      '深海蓝',
      '矿石靛',
      '琥珀金',
      '绯樱红',
      '浅色',
      '深色',
      '主题色',
      '明暗模式',
      '跟随系统外观',
      '实时模糊',
      '为玻璃卡片启用背景模糊；关闭可提高滚动流畅度',
    ];
    for (final locale in locales) {
      final key = locale.scriptCode == 'Hant' ? 'zh_Hant' : locale.languageCode;
      for (final label in labels) {
        final translated = uiTranslations[key]?[label];
        expect(translated, isNotEmpty, reason: '$key: $label');
        if (key != 'zh_Hant') {
          expect(translated, isNot(label), reason: '$key: $label');
        }
      }
    }
  });

  test('language names use the active interface locale', () {
    UiText.activateLocale(const Locale('ar'));
    expect(languageName('zh', 'Chinese'), 'الصينية المبسطة');
    expect(languageName('ko', 'Korean'), 'الكورية');
    UiText.activateLocale(const Locale('zh'));
  });

  test('input decoration labels use the active offline locale', () {
    UiText.activateLocale(const Locale('de'));
    final decoration = InputDecoration(labelText: '设置', hintText: '拍照翻译');
    expect(decoration.labelText, 'Einstellungen');
    expect(decoration.hintText, isNot('拍照翻译'));
    UiText.activateLocale(const Locale('zh'));
  });

  testWidgets('shared text widget localizes labels and handles RTL', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: UiText.enableLocalization(const Scaffold(body: Text('拍照翻译'))),
      ),
    );
    expect(find.text('ترجمة الصور'), findsOneWidget);
    final text = tester.renderObject<RenderParagraph>(
      find.byType(RichText).last,
    );
    expect(text.textDirection, TextDirection.rtl);
  });
}
