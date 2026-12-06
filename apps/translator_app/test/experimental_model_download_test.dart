import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_database/local_database.dart';
import 'package:lingora_ai/model_catalog_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('lingora-exp-catalog-');
    addTearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });
  });

  testWidgets(
    'Experimental candidate models can be enabled and queued for download',
    (tester) async {

      Future<void> waitFor(bool Function() condition) async {
        for (var attempt = 0; attempt < 200 && !condition(); attempt++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(condition(), isTrue);
      }

      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      sqfliteFfiInit();
      final messenger = tester.binding.defaultBinaryMessenger;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
      addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
      final store = (await tester.runAsync(
        () => HistoryStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: '${directory.path}/experimental_catalog.db',
        ),
      ))!;
      addTearDown(store.close);
      await tester.runAsync(
        () => store.setModelUpdateSettings((
          automaticChecks: false,
          includeExperimental: true,
          catalogUrl: '',
          channel: 'experimental',
        )),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ModelCatalogPage(
            store: store,
            platformOverride: 'android',
          ),
        ),
      );
      await waitFor(() => tester.any(find.text('Hy-MT3 1.8B Q4_K_M')));
      final targetTitle = find.text('Qwen3-ASR 0.6B INT8');
      await tester.scrollUntilVisible(
        targetTitle,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      final targetCard = find.ancestor(
        of: targetTitle,
        matching: find.byType(Card),
      );
      final downloadButton = find.descendant(
        of: targetCard,
        matching: find.text('下载实验模型'),
      );
      await tester.ensureVisible(downloadButton);
      await tester.pump();
      await tester.tap(downloadButton);
      await waitFor(() => tester.any(find.text('下载实验离线 AI 资源？')));
      expect(find.text('下载实验离线 AI 资源？'), findsOneWidget);
      await tester.tap(find.text('添加到队列'));
      await waitFor(() => !tester.any(find.byType(AlertDialog)));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );

      final queued = await tester.runAsync(() => store.modelDownloadQueue());
      expect(queued, isNotEmpty);
      expect(queued!.any((entry) => entry.id == 'qwen3-asr-0.6b-int8'), isTrue);
    },
  );
}
