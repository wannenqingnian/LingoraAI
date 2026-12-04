import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/interface_language.dart';
import 'package:lingora_ai/main.dart';

void main() {
  setUp(() {
    final dispatcher =
        TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher;
    dispatcher.localesTestValue = const [Locale('zh')];
    addTearDown(dispatcher.clearLocalesTestValue);
  });

  testWidgets('the translator shows when incognito is active', (tester) async {
    await tester.pumpWidget(const LingoraApp());
    await tester.tap(find.byTooltip('开启无痕模式'));
    await tester.pump();
    expect(find.byIcon(Icons.privacy_tip_outlined), findsOneWidget);
    await tester.tap(find.byTooltip('关闭无痕模式'));
    await tester.pump();
    expect(find.byIcon(Icons.privacy_tip_outlined), findsNothing);
  });

  testWidgets('translation requires an installed local model', (tester) async {
    await tester.pumpWidget(const LingoraApp());
    expect(find.text('Lingora AI'), findsOneWidget);
    expect(find.text('未就绪'), findsOneWidget);
    expect(find.text('本地离线'), findsNothing);
    expect(find.text('导入模型'), findsNothing);
    final glossary = find.descendant(
      of: find.byType(AppBar),
      matching: find.byTooltip('术语库'),
    );
    expect(glossary, findsOneWidget);
    final translate = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '翻译'),
    );
    expect(translate.onPressed, isNull);
  });

  testWidgets('input keeps paste beside a one-tap clear button', (
    tester,
  ) async {
    await tester.pumpWidget(const LingoraApp());
    final input = find.byType(TextField);
    await tester.enterText(input, '需要清除的文本');
    await tester.pump();

    expect(find.byTooltip('翻译风格'), findsOneWidget);
    expect(find.byTooltip('粘贴'), findsOneWidget);
    expect(find.byTooltip('清空'), findsOneWidget);

    await tester.tap(find.byTooltip('清空'));
    await tester.pump();

    expect(tester.widget<TextField>(input).controller?.text, isEmpty);
    expect(find.byTooltip('粘贴'), findsOneWidget);
    expect(find.byTooltip('清空'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.close_rounded),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('system Arabic localizes the home and uses RTL', (tester) async {
    tester.binding.platformDispatcher.localesTestValue = const [Locale('ar')];
    await tester.pumpWidget(const LingoraApp());
    final settings = find.byTooltip('الإعدادات');
    expect(settings, findsOneWidget);
    expect(Directionality.of(tester.element(settings)), TextDirection.rtl);
    expect(find.widgetWithText(FilledButton, 'ترجم'), findsOneWidget);
  });

  testWidgets('system English localizes button tooltips', (tester) async {
    tester.binding.platformDispatcher.localesTestValue = const [
      Locale('en', 'US'),
    ];
    await tester.pumpWidget(const LingoraApp());
    expect(find.byTooltip('Appearance & theme'), findsOneWidget);
    expect(find.byTooltip('Paste'), findsOneWidget);
    expect(find.byTooltip('外观与主题'), findsNothing);
    expect(find.byTooltip('粘贴'), findsNothing);
  });

  testWidgets(
    'a regional Chinese locale without script uses Traditional Chinese',
    (tester) async {
      tester.binding.platformDispatcher.localesTestValue = const [
        Locale('zh', 'TW'),
      ];
      await tester.pumpWidget(const LingoraApp());
      expect(find.text('未就緒'), findsOneWidget);
      expect(find.byTooltip('翻譯記錄'), findsOneWidget);
    },
  );

  test('system Chinese locales resolve to the matching script', () {
    expect(
      resolveSystemInterfaceLocale(const [Locale('zh', 'CN')]),
      const Locale('zh'),
    );
    expect(
      resolveSystemInterfaceLocale(const [
        Locale.fromSubtags(
          languageCode: 'zh',
          scriptCode: 'Hans',
          countryCode: 'SG',
        ),
      ]),
      const Locale('zh'),
    );
    expect(
      resolveSystemInterfaceLocale(const [Locale('zh', 'TW')]),
      const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    );
    expect(
      resolveSystemInterfaceLocale(const [Locale('zh', 'HK')]),
      const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    );
  });

  test(
    'unsupported leading locales fall through to the first supported one',
    () {
      expect(
        resolveSystemInterfaceLocale(const [Locale('it'), Locale('zh', 'CN')]),
        const Locale('zh'),
      );
      expect(
        resolveSystemInterfaceLocale(const [Locale('it'), Locale('en', 'US')]),
        const Locale('en'),
      );
    },
  );
}
