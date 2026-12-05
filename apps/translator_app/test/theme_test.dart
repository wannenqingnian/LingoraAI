import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/app_theme.dart';
import 'package:lingora_ai/history_page.dart';
import 'package:lingora_ai/history_store.dart';
import 'package:lingora_ai/main.dart';
import 'package:lingora_ai/ui_components.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  testWidgets('custom accent previews a picked color and applies it', (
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
    expect(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      findsNothing,
    );
    final apply = find.descendant(
      of: dialog,
      matching: find.byType(FilledButton),
    );
    final plane = find.byKey(const ValueKey('accent-color-plane'));
    final preview = find.descendant(
      of: dialog,
      matching: find.byIcon(Icons.circle),
    );
    final initial = tester.widget<Icon>(preview).color;
    await tester.tapAt(tester.getTopRight(plane) + const Offset(-20, 25));
    await tester.pump();
    expect(tester.widget<Icon>(preview).color, isNot(initial));
    await tester.tapAt(tester.getCenter(find.byType(Slider)));
    await tester.pump();
    final picked = tester.widget<Icon>(preview).color!;

    await tester.tap(
      find.descendant(of: dialog, matching: find.byType(TextButton)),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(LingoraThemePicker));
    expect(LingoraThemeTokens.of(context).accent.seed, initial);

    await tester.tap(custom);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getTopRight(plane) + const Offset(-20, 25));
    await tester.tapAt(tester.getCenter(find.byType(Slider)));
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(
      LingoraThemeTokens.of(context).accent.storageValue,
      AppAccentPalette.custom(picked).storageValue,
    );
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

  testWidgets('clearing history from its menu preserves personal settings', (
    tester,
  ) async {
    final store = (await tester.runAsync(() async {
      final store = await HistoryStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      await store.setThemeSettings((
        style: AppThemeStyle.material3,
        mode: ThemeMode.dark,
        accent: AppAccentPalette.ocean,
        glassBlurEnabled: true,
      ));
      await store.setInterfaceLanguage('ko');
      await store.setTranslationLanguages('zh', 'ko');
      await store.setRecordingEnabled(true);
      final entry = await store.record(
        source: '你好',
        target: '안녕하세요',
        sourceLanguage: 'zh',
        targetLanguage: 'ko',
        incognito: false,
      );
      await store.setFavorite(entry!, true);
      return store;
    }))!;
    addTearDown(store.close);
    await tester.pumpWidget(
      MaterialApp(
        home: HistoryPage(
          store: store,
          languages: const {'zh': '简体中文', 'ko': '韩语'},
        ),
      ),
    );
    await tester.tap(find.byTooltip('备份与数据管理'));
    await tester.pumpAndSettle();
    expect(find.text('删除全部个人数据'), findsNothing);
    await tester.tap(find.text('清空翻译历史'));
    await tester.pumpAndSettle();
    expect(find.text('这会删除全部翻译记录，包括收藏。'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await store.find();
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      expect(await store.find(), isEmpty);
      expect((await store.themeSettings()).accent, AppAccentPalette.ocean);
      expect((await store.themeSettings()).glassBlurEnabled, isTrue);
      expect(await store.interfaceLanguage(), 'ko');
      expect(await store.translationLanguages(), (source: 'zh', target: 'ko'));
      expect(await store.recordingEnabled(), isTrue);
    });
  });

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
