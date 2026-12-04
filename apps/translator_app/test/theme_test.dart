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
    expect(find.text('液态玻璃'), findsOneWidget);

    await tester.tap(find.byTooltip('外观与主题'));
    await tester.pumpAndSettle();

    expect(find.text('Material Design 3'), findsOneWidget);
    expect(find.text('液态玻璃'), findsAtLeastNWidgets(1));

    await tester.tap(find.text('Material Design 3'));
    await tester.pumpAndSettle();

    // Dismiss sheet and confirm the active style chip updated to MD3.
    Navigator.of(tester.element(find.byType(LingoraThemePicker))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Material Design 3'), findsOneWidget);
  });

  test('HistoryStore persists, backs up, restores, and resets theme settings', () async {
    final store = await HistoryStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(store.close);

    expect(await store.themeSettings(), defaultAppThemeSettings);

    const custom = (
      style: AppThemeStyle.material3,
      mode: ThemeMode.dark,
      accent: AppAccentPalette.ocean,
    );
    await store.setThemeSettings(custom);
    expect(await store.themeSettings(), custom);

    final backup = await store.exportBackup();
    await store.deleteAllUserData();
    expect(await store.themeSettings(), defaultAppThemeSettings);

    await store.restoreBackup(backup);
    expect(await store.themeSettings(), custom);
  });
}
