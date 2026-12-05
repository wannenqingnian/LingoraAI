import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/app_theme.dart';
import 'package:lingora_ai/history_store.dart';
import 'package:lingora_ai/main.dart';
import 'package:lingora_ai/ui_components.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  testWidgets('custom accent previews and rejects invalid HEX colors', (
    tester,
  ) async {
    await tester.pumpWidget(const LingoraApp());
    await tester.tap(find.byTooltip('外观与主题'));
    await tester.pumpAndSettle();
    final custom = find.widgetWithText(ActionChip, '自定义颜色');
    await tester.ensureVisible(custom);
    await tester.tap(custom);
    await tester.pumpAndSettle();

    final dialog = find.byType(AlertDialog);
    final field = find.descendant(of: dialog, matching: find.byType(TextField));
    final apply = find.descendant(
      of: dialog,
      matching: find.byType(FilledButton),
    );
    await tester.enterText(field, '#123');
    await tester.pump();
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    await tester.enterText(field, '8b3fe0');
    await tester.pump();
    final preview = find.descendant(
      of: dialog,
      matching: find.byIcon(Icons.circle),
    );
    expect(tester.widget<Icon>(preview).color, const Color(0xff8b3fe0));

    await tester.tap(apply);
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(LingoraThemePicker));
    expect(LingoraThemeTokens.of(context).accent.storageValue, '#8B3FE0');
  });

  setUp(() {
    final dispatcher =
        TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher;
    dispatcher.localesTestValue = const [Locale('zh')];
    addTearDown(dispatcher.clearLocalesTestValue);
  });

  testWidgets('quick theme sheet switches between Liquid Glass and MD3', (
    tester,
  ) async {
    await tester.pumpWidget(const LingoraApp());
    expect(find.text('液态玻璃'), findsNothing);
    expect(find.byIcon(Icons.auto_awesome_outlined), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);

    await tester.tap(find.byTooltip('外观与主题'));
    await tester.pumpAndSettle();

    expect(find.text('Material Design 3'), findsOneWidget);
    expect(find.text('液态玻璃'), findsAtLeastNWidgets(1));
    expect(find.text('实时模糊'), findsOneWidget);

    await tester.tap(find.byType(SwitchListTile).last);
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsWidgets);

    await tester.tap(find.text('Material Design 3'));
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);

    // Dismiss sheet and confirm the top-bar theme icon reflects MD3.
    Navigator.of(tester.element(find.byType(LingoraThemePicker))).pop();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.palette_outlined), findsOneWidget);
    expect(find.byIcon(Icons.auto_awesome_outlined), findsNothing);
  });

  test(
    'HistoryStore persists, backs up, restores, and resets theme settings',
    () async {
      final store = await HistoryStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(store.close);

      expect(await store.themeSettings(), defaultAppThemeSettings);

      final custom = (
        style: AppThemeStyle.material3,
        mode: ThemeMode.dark,
        accent: AppAccentPalette.tryCustom('#8b3fe0')!,
        glassBlurEnabled: true,
      );
      await store.setThemeSettings(custom);
      expect(await store.themeSettings(), custom);

      final backup = await store.exportBackup();
      await store.deleteAllUserData();
      expect(await store.themeSettings(), defaultAppThemeSettings);

      await store.restoreBackup(backup);
      expect(await store.themeSettings(), custom);
    },
  );

  test('upgrades version 14 databases with live blur disabled', () async {
    final directory = await Directory.systemTemp.createTemp(
      'lingora-theme-migration-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/history.db';

    final created = await HistoryStore.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    await created.close();

    final previous = await databaseFactoryFfi.openDatabase(path);
    await previous.execute(
      'ALTER TABLE app_settings DROP COLUMN glass_blur_enabled',
    );
    await previous.setVersion(14);
    await previous.close();

    final migrated = await HistoryStore.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(migrated.close);
    expect((await migrated.themeSettings()).glassBlurEnabled, isFalse);

    await migrated.setThemeSettings((
      style: AppThemeStyle.liquidGlass,
      mode: ThemeMode.system,
      accent: AppAccentPalette.jade,
      glassBlurEnabled: true,
    ));
    expect((await migrated.themeSettings()).glassBlurEnabled, isTrue);
  });
}
