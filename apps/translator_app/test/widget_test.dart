import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_database/local_database.dart';
import 'package:localization/localization.dart';
import 'package:lingora_ai/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUp(() {
    final dispatcher =
        TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher;
    dispatcher.localesTestValue = const [Locale('zh')];
    addTearDown(dispatcher.clearLocalesTestValue);
  });

  testWidgets(
    'reopening the translator remembers selected and swapped languages',
    (tester) async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfiNoIsolate;
      final directory = Directory.systemTemp.createTempSync('lingora-pair-ui-');
      final messenger = tester.binding.defaultBinaryMessenger;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
      final store = (await tester.runAsync(() async {
        await databaseFactory.setDatabasesPath(directory.path);
        return HistoryStore.open();
      }))!;
      addTearDown(() async {
        messenger.setMockMethodCallHandler(paths, null);
        await store.close();
        databaseFactory = null;
        directory.deleteSync(recursive: true);
      });

      Future<void> openTranslator() async {
        await tester.pumpWidget(const LingoraApp());
        final source = find.byTooltip('选择原文语言');
        for (var attempt = 0; attempt < 40 && !tester.any(source); attempt++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(source, findsOneWidget);
      }

      Future<void> choose(String tooltip, String language) async {
        await tester.tap(find.byTooltip(tooltip));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), language);
        await tester.pump();
        await tester.tap(find.widgetWithText(ListTile, language));
        await tester.pumpAndSettle();
      }

      await openTranslator();
      await choose('选择原文语言', '英语');
      await choose('选择译文语言', '日语');
      await tester.tap(find.byTooltip('交换语言'));
      await tester.pumpAndSettle();
      expect(await store.translationLanguages(), (source: 'ja', target: 'en'));

      await tester.pumpWidget(const SizedBox());
      await openTranslator();
      expect(
        find.descendant(
          of: find.byTooltip('选择原文语言'),
          matching: find.text('日语'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byTooltip('选择译文语言'),
          matching: find.text('英语'),
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('the translator shows when incognito is active', (tester) async {
    await tester.pumpWidget(const LingoraApp());
    await tester.tap(find.byTooltip('开启无痕模式'));
    await tester.pump();
    expect(find.byTooltip('关闭无痕模式'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭无痕模式'));
    await tester.pump();
    expect(find.byTooltip('开启无痕模式'), findsOneWidget);
  });

  testWidgets('translation requires an installed local model', (tester) async {
    await tester.pumpWidget(const LingoraApp());
    expect(find.text('Lingora AI'), findsNothing);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('未就绪')),
      findsOneWidget,
    );
    expect(find.text('本地离线'), findsNothing);
    expect(find.text('导入模型'), findsNothing);
    final glossary = find.descendant(
      of: find.byType(AppBar),
      matching: find.byTooltip('术语库'),
    );
    expect(glossary, findsOneWidget);
    expect(find.widgetWithText(FilledButton, '翻译'), findsNothing);
    expect(find.widgetWithText(SwitchListTile, '实时翻译'), findsNothing);
  });

  testWidgets('keyboard leaves both text panels visible and hides the dock', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(const LingoraApp());
    final dock = find.byIcon(Icons.document_scanner_outlined);
    expect(dock, findsOneWidget);
    final editor = find.byType(TextField);
    await tester.enterText(editor, '正在输入');
    tester.view.viewInsets = const FakeViewPadding(bottom: 365);
    await tester.pumpAndSettle();

    expect(dock, findsNothing);
    final result = find.byTooltip('复制译文');
    expect(tester.getBottomLeft(result).dy, lessThan(355));
    expect(
      tester.getBottomLeft(editor).dy,
      lessThan(tester.getTopLeft(result).dy),
    );
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(dock, findsOneWidget);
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
    expect(find.byTooltip('نسخ الترجمة'), findsOneWidget);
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
