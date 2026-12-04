import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
    expect(find.text('本地离线 · 无痕'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭无痕模式'));
    await tester.pump();
    expect(find.text('本地离线'), findsOneWidget);
  });

  testWidgets('translation requires an installed local model', (tester) async {
    await tester.pumpWidget(const LingoraApp());
    expect(find.text('Lingora AI'), findsOneWidget);
    expect(find.text('本地离线'), findsOneWidget);
    final translate = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '翻译'),
    );
    expect(translate.onPressed, isNull);
  });

  testWidgets('system Arabic localizes the home and uses RTL', (tester) async {
    tester.binding.platformDispatcher.localesTestValue = const [Locale('ar')];
    await tester.pumpWidget(const LingoraApp());
    final settings = find.byTooltip('الإعدادات');
    expect(settings, findsOneWidget);
    expect(Directionality.of(tester.element(settings)), TextDirection.rtl);
    expect(find.widgetWithText(FilledButton, 'ترجم'), findsOneWidget);
  });

  testWidgets(
    'a regional Chinese locale without script uses Traditional Chinese',
    (tester) async {
      tester.binding.platformDispatcher.localesTestValue = const [
        Locale('zh', 'TW'),
      ];
      await tester.pumpWidget(const LingoraApp());
      expect(find.text('本機離線'), findsOneWidget);
      expect(find.byTooltip('翻譯記錄'), findsOneWidget);
    },
  );
}
