import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app_core/app_core.dart';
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
    await tester.tap(find.text('工业自动化'));
    await tester.scrollUntilVisible(
      find.text('更多个性化偏好（可选）'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('更多个性化偏好（可选）'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.widgetWithText(TextField, '例如：Orbit → 轨道'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      find.widgetWithText(TextField, '例如：温和、直接、幽默'),
      '温和',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '例如：Orbit → 轨道'),
      'Orbit → 轨道',
    );
    await tester.scrollUntilVisible(
      find.text('保存偏好'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('保存偏好'));
    await tester.pumpAndSettle();

    expect(saved?.style, TranslationStyle.business);
    expect(saved?.domain, contains('工业自动化'));
    expect(saved?.tone, '温和');
    expect(saved?.fixedTranslations, 'Orbit → 轨道');
  });

  testWidgets('restores default preferences when tapping reset', (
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
          initial: const TranslationPreferences(
            style: TranslationStyle.academic,
            domain: '医学与生命科学 (Medicine & Life Sciences)',
            tone: '严谨',
          ),
          onSave: (preferences) async => saved = preferences,
        ),
      ),
    );

    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存偏好'));
    await tester.pumpAndSettle();

    expect(saved?.isDefault, isTrue);
  });

  testWidgets('searches domain presets by keyword and supports custom domain', (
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

    await tester.enterText(
      find.widgetWithText(
        TextField,
        '搜索专业领域或关键词（如：自动化、PLC、医学、专利、芯片）',
      ),
      'PLC',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('工业自动化'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('保存偏好'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('保存偏好'));
    await tester.pumpAndSettle();

    expect(saved?.style, TranslationStyle.natural);
    expect(saved?.domain, contains('PLC'));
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
