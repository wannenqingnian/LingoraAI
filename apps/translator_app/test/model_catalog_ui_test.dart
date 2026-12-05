import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/history_store.dart';
import 'package:lingora_ai/l10n/app_localizations.dart';
import 'package:lingora_ai/model_catalog_page.dart';
import 'package:lingora_ai/settings_page.dart';
import 'package:lingora_ai/unified_model_catalog.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('lingora-catalog-ui-');
    addTearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });
  });

  Future<void> waitFor(
    WidgetTester tester,
    bool Function() condition,
  ) async {
    for (var attempt = 0; attempt < 200 && !condition(); attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(condition(), isTrue);
  }

  testWidgets(
    'ModelCatalogPage removes noisy technical chips and supports TTS filter',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      sqfliteFfiInit();
      final messenger = tester.binding.defaultBinaryMessenger;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
      addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
      final store = (await tester.runAsync(
        () => HistoryStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: inMemoryDatabasePath,
        ),
      ))!;
      addTearDown(store.close);

      await tester.pumpWidget(
        MaterialApp(home: ModelCatalogPage(store: store)),
      );
      await waitFor(
        tester,
        () => tester.any(find.text('Hy-MT3 1.8B Q4_K_M')),
      );

      expect(find.widgetWithText(Chip, 'translation'), findsNothing);
      expect(find.widgetWithText(Chip, 'llama.cpp'), findsNothing);
      expect(find.widgetWithText(Chip, 'sherpa-onnx'), findsNothing);
      expect(find.widgetWithText(Chip, 'Apache-2.0'), findsNothing);
      expect(find.text('远程目录使用 Ed25519 签名验证'), findsNothing);
      expect(find.text('暂无可回滚目录'), findsNothing);
      expect(find.textContaining('bundled manifest'), findsNothing);
      expect(find.textContaining('文本翻译 · '), findsWidgets);

      await tester.pumpWidget(
        MaterialApp(
          home: ModelCatalogPage(
            store: store,
            initialFilter: ModelKind.tts,
          ),
        ),
      );
      await waitFor(
        tester,
        () => tester.any(find.text('AISHELL-3 中文 VITS · 男女声')),
      );

      expect(find.text('TTS 离线音色'), findsOneWidget);
      expect(find.text('Hy-MT3 1.8B Q4_K_M'), findsNothing);
      expect(find.text('Platform system TTS'), findsNothing);

      await tester.tap(find.text('全部资源'));
      await tester.pump();
      await waitFor(
        tester,
        () =>
            tester.any(find.text('AI 模型与资源')) &&
            tester.any(find.text('Hy-MT3 1.8B Q4_K_M')),
      );
      expect(find.text('AI 模型与资源'), findsOneWidget);
      expect(find.text('Hy-MT3 1.8B Q4_K_M'), findsOneWidget);
    },
  );

  testWidgets(
    'SettingsPage TTS manage button opens TTS catalog instead of LLM center',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      sqfliteFfiInit();
      final messenger = tester.binding.defaultBinaryMessenger;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      const speech = MethodChannel('app.lingora/speech');
      messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
      messenger.setMockMethodCallHandler(speech, (_) async => false);
      addTearDown(() {
        messenger.setMockMethodCallHandler(paths, null);
        messenger.setMockMethodCallHandler(speech, null);
      });
      final store = (await tester.runAsync(
        () => HistoryStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: inMemoryDatabasePath,
        ),
      ))!;
      addTearDown(store.close);

      var openedModelCenter = false;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          home: SettingsPage(
            store: store,
            modelName: 'Hy-MT3 1.8B · Q4_K_M',
            modelInstalled: false,
            initialApiKey: '',
            onSessionApiKeyChanged: (_, _) {},
            onOpenModelCenter: () => openedModelCenter = true,
            onOpenGlossary: () {},
            onOpenStyle: () {},
            onInterfaceLanguageChanged: (_) {},
            onAutomaticTranslationChanged: (_) {},
          ),
        ),
      );

      final tile = find.ancestor(
        of: find.text('本地 TTS 音色'),
        matching: find.byType(ListTile),
      );
      await tester.scrollUntilVisible(
        tile,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      final manageButton = find.descendant(
        of: tile,
        matching: find.text('管理'),
      );
      await tester.ensureVisible(manageButton);
      await tester.pump();
      await tester.tap(manageButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await waitFor(
        tester,
        () => tester.any(find.byType(ModelCatalogPage)),
      );
      expect(openedModelCenter, isFalse);
      expect(find.text('TTS 离线音色'), findsOneWidget);
      expect(find.text('Hy-MT3 1.8B Q4_K_M'), findsNothing);
    },
  );
}
