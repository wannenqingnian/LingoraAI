import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/translation_style.dart';
import 'package:lingora_ai/translation_style_page.dart';

void main() {
  testWidgets('saves the selected style and all entered preferences', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    TranslationPreferences? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: TranslationStylePage(
          initial: const TranslationPreferences(),
          onSave: (preferences) async => saved = preferences,
        ),
      ),
    );

    await tester.tap(find.text('商务正式'));
    await tester.enterText(find.widgetWithText(TextField, '表达语气'), '温和');
    await tester.enterText(
      find.widgetWithText(TextField, '固定译法'),
      'Orbit → 轨道',
    );
    await tester.tap(find.text('保存偏好'));
    await tester.pumpAndSettle();

    expect(saved?.style, TranslationStyle.business);
    expect(saved?.tone, '温和');
    expect(saved?.fixedTranslations, 'Orbit → 轨道');
  });

  testWidgets('does not save a custom style without instructions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var saves = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: TranslationStylePage(
          initial: const TranslationPreferences(),
          onSave: (_) async => saves++,
        ),
      ),
    );

    await tester.tap(find.text('自定义风格'));
    await tester.pump();
    await tester.tap(find.text('保存偏好'));
    await tester.pump();

    expect(saves, 0);
    expect(find.text('请填写自定义风格说明。'), findsOneWidget);
  });
}
