import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/history_store.dart';
import 'package:lingora_ai/translation_mode.dart';
import 'package:lingora_ai/translation_style.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test(
    'upgrades version 15 and remembers both translation languages',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'lingora-language-pair-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/history.db';
      final factory = databaseFactoryFfiNoIsolate;
      final created = await HistoryStore.open(factory: factory, path: path);
      await created.close();

      final previous = await factory.openDatabase(path);
      await previous.execute(
        'ALTER TABLE app_settings DROP COLUMN translation_source',
      );
      await previous.execute(
        'ALTER TABLE app_settings DROP COLUMN translation_target',
      );
      await previous.execute(
        'ALTER TABLE app_settings DROP COLUMN automatic_translation',
      );
      await previous.setVersion(15);
      await previous.close();

      final migrated = await HistoryStore.open(factory: factory, path: path);
      expect(
        await migrated.translationLanguages(),
        defaultTranslationLanguages,
      );
      await migrated.setTranslationLanguages('en', 'ja');
      expect(await migrated.automaticTranslationEnabled(), isTrue);
      await migrated.setAutomaticTranslationEnabled(false);
      await migrated.close();

      final reopened = await HistoryStore.open(factory: factory, path: path);
      addTearDown(reopened.close);
      expect(await reopened.translationLanguages(), (
        source: 'en',
        target: 'ja',
      ));
      expect(await reopened.automaticTranslationEnabled(), isFalse);
      final backup = await reopened.exportBackup();
      await reopened.deleteAllUserData();
      expect(await reopened.automaticTranslationEnabled(), isTrue);
      expect(
        await reopened.translationLanguages(),
        defaultTranslationLanguages,
      );
      await reopened.restoreBackup(backup);
      expect(await reopened.automaticTranslationEnabled(), isFalse);
    },
  );

  test(
    'upgrades a version 12 database and retains the chosen interface language',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'lingora-language-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/history.db';
      final created = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      await created.setRecordingEnabled(false);
      await created.close();

      final previous = await databaseFactoryFfi.openDatabase(path);
      await previous.execute(
        'ALTER TABLE app_settings DROP COLUMN interface_language',
      );
      await previous.setVersion(12);
      await previous.close();

      final migrated = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      expect(await migrated.recordingEnabled(), isFalse);
      expect(await migrated.interfaceLanguage(), isEmpty);
      await migrated.setInterfaceLanguage('zh-Hant');
      await migrated.close();

      final reopened = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      addTearDown(reopened.close);
      expect(await reopened.interfaceLanguage(), 'zh-Hant');
      await reopened.deleteAllUserData();
      expect(await reopened.interfaceLanguage(), isEmpty);
    },
  );

  test(
    'model download queue persists order and deduplicates approvals',
    () async {
      final directory = await Directory.systemTemp.createTemp('lingora-queue-');
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/history.db';
      final first = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      const dependency = (id: 'vad', sha256: 'hash-a', reinstall: false);
      const recognizer = (id: 'asr', sha256: 'hash-b', reinstall: false);
      const updated = (id: 'vad', sha256: 'hash-c', reinstall: true);
      await first.enqueueModelDownloads([dependency, recognizer, dependency]);
      expect(await first.modelDownloadQueue(), [dependency, recognizer]);
      await first.enqueueModelDownloads([updated]);
      await first.enqueueModelDownloads([
        (id: 'vad', sha256: 'hash-c', reinstall: false),
      ]);
      await first.close();

      final reopened = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      addTearDown(reopened.close);
      expect(await reopened.modelDownloadQueue(), [updated, recognizer]);
      await reopened.removeModelDownload(dependency);
      expect(await reopened.modelDownloadQueue(), [updated, recognizer]);
      await reopened.removeModelDownload(updated);
      expect(await reopened.modelDownloadQueue(), [recognizer]);
    },
  );

  test(
    'retains v1 data while introducing persistent language preferences',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'lingora-upgrade-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/history.db';
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE translations (id INTEGER PRIMARY KEY, '
              'source TEXT, target TEXT, source_language TEXT, target_language TEXT, '
              'created INTEGER, favorite INTEGER)',
            );
            await db.insert('translations', {
              'source': 'Hi',
              'target': '嗨',
              'source_language': 'en',
              'target_language': 'zh',
              'created': 0,
              'favorite': 1,
            });
          },
        ),
      );
      await old.close();

      var store = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      addTearDown(() => store.close());
      final migrated = (await store.find(favoritesOnly: true)).single;
      expect(migrated.target, '嗨');
      expect(migrated.type, 'text');
      await store.pinLanguage('zh-TR', true);
      await store.useLanguage('ja');
      await store.useLanguage('zh-TR');
      await store.close();

      store = await HistoryStore.open(factory: databaseFactoryFfi, path: path);
      expect((await store.languagePreferences()).pinned, {'zh-TR'});
      expect((await store.languagePreferences()).recent, ['zh-TR', 'ja']);
      await store.pinLanguage('zh-TR', false);
      expect((await store.languagePreferences()).pinned, isEmpty);
      expect((await store.languagePreferences()).recent.first, 'zh-TR');
    },
  );

  test('filters translation types and retrieves similar memory', () async {
    final store = await HistoryStore.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    addTearDown(store.close);
    await store.record(
      source: 'Good morning, table for two',
      target: '早上好，两位',
      sourceLanguage: 'en',
      targetLanguage: 'zh',
      incognito: false,
    );
    await store.record(
      source: 'Good morning, table for four',
      target: '早上好，四位',
      sourceLanguage: 'en',
      targetLanguage: 'zh',
      incognito: false,
      type: 'speech',
    );
    await store.record(
      source: 'The next train leaves soon',
      target: '下一班火车很快发车',
      sourceLanguage: 'en',
      targetLanguage: 'zh',
      incognito: false,
      type: 'interpretation',
    );
    expect(await store.find(type: 'text'), hasLength(1));
    expect((await store.find(type: 'speech')).single.type, 'speech');
    expect(
      (await store.find(type: 'interpretation')).single.type,
      'interpretation',
    );
    final similar = await store.similarTranslations(
      'Good morning, table for three',
      sourceLanguage: 'en',
      targetLanguage: 'zh',
    );
    expect(similar, isNotEmpty);
    expect(similar.first.score, greaterThan(0.35));
    expect(
      translationSimilarity('Good morning, table for two', 'Good evening'),
      lessThan(0.35),
    );
  });

  test(
    'saved translations can be searched, filtered, starred and deleted',
    () async {
      final store = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(store.close);
      final first = await store.record(
        source: 'ÉCOLE 100%',
        target: '学校',
        sourceLanguage: 'fr',
        targetLanguage: 'zh',
        incognito: false,
      );
      final second = await store.record(
        source: 'Hello',
        target: '你好',
        sourceLanguage: 'en',
        targetLanguage: 'zh',
        incognito: false,
      );
      await store.setFavorite(first!, true);
      expect(await store.isFavorite(first), isTrue);
      expect(
        await store.find(query: 'école', language: 'zh', favoritesOnly: true),
        hasLength(1),
      );
      expect(await store.find(query: '%'), hasLength(1));
      expect(await store.find(query: '你好'), hasLength(1));
      expect(await store.find(language: 'ja'), isEmpty);
      expect(await store.find(date: DateTime.now()), hasLength(2));
      expect(await store.find(date: DateTime(2000)), isEmpty);
      expect((await store.find()).first.id, second);
      await store.delete({first, second!});
      expect(await store.find(), isEmpty);
      expect(await store.isFavorite(first), isNull);
    },
  );

  test(
    'incognito skips writes and disabling history survives reopening',
    () async {
      final dir = await Directory.systemTemp.createTemp('lingora-history-');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/history.db';
      var store = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      addTearDown(() => store.close());
      Future<int?> record({bool incognito = false}) => store.record(
        source: 'private original',
        target: '本地译文',
        sourceLanguage: 'en',
        targetLanguage: 'zh',
        incognito: incognito,
      );

      expect(await store.recordingEnabled(), isTrue);
      expect(await record(incognito: true), isNull);
      expect(await store.find(), isEmpty);
      expect(await record(), isNotNull);
      await store.setRecordingEnabled(false);
      await store.close();
      store = await HistoryStore.open(factory: databaseFactoryFfi, path: path);
      expect(await store.recordingEnabled(), isFalse);
      expect(await record(), isNull);
      expect(await store.find(), hasLength(1));
    },
  );

  test('v3 upgrade preserves data and persists translation preferences', () async {
    final directory = await Directory.systemTemp.createTemp(
      'lingora-style-upgrade-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/history.db';
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE translations (id INTEGER PRIMARY KEY, '
            'source TEXT NOT NULL, target TEXT NOT NULL, '
            'source_folded TEXT NOT NULL, target_folded TEXT NOT NULL, '
            'source_language TEXT NOT NULL, target_language TEXT NOT NULL, '
            'created INTEGER NOT NULL, favorite INTEGER NOT NULL DEFAULT 0)',
          );
          await db.execute(
            'CREATE TABLE history_preferences (id INTEGER PRIMARY KEY, '
            'enabled INTEGER NOT NULL)',
          );
          await db.insert('history_preferences', {'id': 1, 'enabled': 1});
          await db.execute(
            'CREATE TABLE language_preferences (code TEXT PRIMARY KEY NOT NULL, '
            'pinned INTEGER NOT NULL DEFAULT 0, last_used INTEGER)',
          );
          await db.execute(
            'CREATE TABLE glossary (id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'source TEXT NOT NULL, target TEXT NOT NULL, '
            'source_folded TEXT NOT NULL, source_language TEXT NOT NULL, '
            'target_language TEXT NOT NULL, domain TEXT NOT NULL, '
            'priority INTEGER NOT NULL, '
            'UNIQUE (source_language, target_language, source_folded, domain))',
          );
          await db.insert('translations', {
            'source': 'Hello',
            'target': '你好',
            'source_folded': 'hello',
            'target_folded': '你好',
            'source_language': 'en',
            'target_language': 'zh',
            'created': 1,
            'favorite': 1,
          });
          await db.insert('glossary', {
            'source': 'Orbit',
            'target': '轨道',
            'source_folded': 'orbit',
            'source_language': 'en',
            'target_language': 'zh',
            'domain': 'space',
            'priority': 5,
          });
        },
      ),
    );
    await old.close();

    final preferences = const TranslationPreferences(
      style: TranslationStyle.academic,
      tone: 'precise',
      domain: 'space',
    );
    var store = await HistoryStore.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    expect((await store.find()).single.favorite, isTrue);
    expect((await store.glossaryEntries()).single.term.source, 'Orbit');
    expect((await store.translationPreferences()).isDefault, isTrue);
    expect((await store.ttsPreferences()).autoSpeak, isTrue);
    await store.setTranslationPreferences(preferences);
    await store.close();

    store = await HistoryStore.open(factory: databaseFactoryFfi, path: path);
    addTearDown(store.close);
    expect(
      (await store.translationPreferences()).toJson(),
      preferences.toJson(),
    );
    expect((await store.find()).single.target, '你好');
    expect((await store.glossaryEntries()).single.term.target, '轨道');
  });

  test(
    'backup round trips history, favorites, glossary and preferences',
    () async {
      final source = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(source.close);
      final id = await source.record(
        source: 'Orbit is stable',
        target: '轨道稳定',
        sourceLanguage: 'en',
        targetLanguage: 'zh',
        incognito: false,
        type: 'conversation',
      );
      await source.setFavorite(id!, true);
      await source.saveGlossaryTerm((
        source: 'Orbit',
        target: 'QA7788',
        sourceLanguage: 'en',
        targetLanguage: 'zh',
        domain: 'space',
        priority: 8,
      ));
      await source.pinLanguage('ja', true);
      await source.useLanguage('ja');
      await source.setTranslationPreferences(
        const TranslationPreferences(style: TranslationStyle.business),
      );
      await source.setMaintenanceSettings((
        retentionDays: 90,
        strictOffline: true,
      ));
      await source.setTtsPreferences((
        rate: 1.4,
        volume: 0.65,
        autoSpeak: false,
        voice: 'default',
      ));
      await source.setPerformanceMode('balanced');
      await source.setWifiOnlyDownloads(true);
      await source.setModelUpdateSettings((
        automaticChecks: true,
        includeExperimental: true,
        catalogUrl: 'https://example.com/catalog.json',
        channel: 'experimental',
      ));
      await source.setTranslationModeSettings((
        mode: TranslationMode.hybrid,
        endpoint: 'https://translate.example.com/v1/translate',
        provider: 'demo',
        model: 'mt-large',
      ));
      await source.setInterfaceLanguage('ar');
      final backup = await source.exportBackup();
      await source.close();

      final destination = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(destination.close);
      await destination.restoreBackup(backup);
      expect(await destination.interfaceLanguage(), 'ar');
      final history = (await destination.find()).single;
      expect(history.type, 'conversation');
      expect(history.favorite, isTrue);
      expect(history.target, '轨道稳定');
      expect(
        (await destination.glossaryEntries()).single.term.target,
        'QA7788',
      );
      expect((await destination.languagePreferences()).pinned, {'ja'});
      expect(
        (await destination.translationPreferences()).style,
        TranslationStyle.business,
      );
      expect(await destination.maintenanceSettings(), (
        retentionDays: 90,
        strictOffline: true,
      ));
      expect(await destination.ttsPreferences(), (
        rate: 1.4,
        volume: 0.65,
        autoSpeak: false,
        voice: 'default',
      ));
      expect(await destination.performanceMode(), 'balanced');
      expect(await destination.wifiOnlyDownloads(), isTrue);
      expect(await destination.modelUpdateSettings(), (
        automaticChecks: true,
        includeExperimental: true,
        catalogUrl: 'https://example.com/catalog.json',
        channel: 'experimental',
      ));
      expect(await destination.translationModeSettings(), (
        mode: TranslationMode.hybrid,
        endpoint: 'https://translate.example.com/v1/translate',
        provider: 'demo',
        model: 'mt-large',
      ));
    },
  );

  test('model update settings reject insecure catalogs', () async {
    final store = await HistoryStore.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    addTearDown(store.close);
    expect(await store.modelUpdateSettings(), (
      automaticChecks: false,
      includeExperimental: false,
      catalogUrl: '',
      channel: 'stable',
    ));
    expect(
      () => store.setModelUpdateSettings((
        automaticChecks: true,
        includeExperimental: false,
        catalogUrl: 'http://example.com/catalog.json',
        channel: 'stable',
      )),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'translation mode settings validate HTTPS and reset personal data',
    () async {
      final store = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(store.close);
      expect(await store.translationModeSettings(), (
        mode: TranslationMode.local,
        endpoint: '',
        provider: '',
        model: '',
      ));
      expect(
        () => store.setTranslationModeSettings((
          mode: TranslationMode.cloud,
          endpoint: 'http://translate.example.com/v1/translate',
          provider: '',
          model: '',
        )),
        throwsA(isA<FormatException>()),
      );
      await store.setTranslationModeSettings((
        mode: TranslationMode.cloud,
        endpoint: 'https://translate.example.com/v1/translate',
        provider: 'demo',
        model: 'mt-large',
      ));
      await store.deleteAllUserData();
      expect(await store.translationModeSettings(), (
        mode: TranslationMode.local,
        endpoint: '',
        provider: '',
        model: '',
      ));
    },
  );

  test(
    'automatic cleanup preserves favorites and delete all clears user data',
    () async {
      final store = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(store.close);
      final oldFavorite = await store.record(
        source: 'Favorite',
        target: '收藏',
        sourceLanguage: 'en',
        targetLanguage: 'zh',
        incognito: false,
      );
      await store.setFavorite(oldFavorite!, true);
      await store.saveGlossaryTerm((
        source: 'Local',
        target: '本地',
        sourceLanguage: 'en',
        targetLanguage: 'zh',
        domain: '',
        priority: 1,
      ));
      await store.close();

      final directory = await Directory.systemTemp.createTemp(
        'lingora-retention-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/history.db';
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE translations (id INTEGER PRIMARY KEY, '
              'source TEXT, target TEXT, source_language TEXT, target_language TEXT, '
              'created INTEGER, favorite INTEGER)',
            );
            await db.insert('translations', {
              'source': 'Old',
              'target': '旧',
              'source_language': 'en',
              'target_language': 'zh',
              'created': 1,
              'favorite': 0,
            });
            await db.insert('translations', {
              'source': 'Old favorite',
              'target': '旧收藏',
              'source_language': 'en',
              'target_language': 'zh',
              'created': 1,
              'favorite': 1,
            });
          },
        ),
      );
      await legacy.close();

      final upgraded = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      addTearDown(upgraded.close);
      expect(await upgraded.find(), hasLength(1));
      expect((await upgraded.find()).single.favorite, isTrue);
      await upgraded.deleteAllUserData();
      expect(await upgraded.find(), isEmpty);
      expect(await upgraded.glossaryEntries(), isEmpty);
    },
  );

  test(
    'experimental GPU offload defaults to false and survives upgrade and backup',
    () async {
      final directory = await Directory.systemTemp.createTemp('lingora-gpu-');
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/gpu.db';
      final factory = databaseFactoryFfiNoIsolate;
      final created = await HistoryStore.open(factory: factory, path: path);
      expect(await created.experimentalGpuEnabled(), isFalse);
      await created.close();

      final previous = await factory.openDatabase(path);
      await previous.execute(
        'ALTER TABLE app_settings DROP COLUMN gpu_offload_enabled',
      );
      await previous.setVersion(17);
      await previous.close();

      final upgraded = await HistoryStore.open(factory: factory, path: path);
      expect(await upgraded.experimentalGpuEnabled(), isFalse);
      await upgraded.setExperimentalGpuEnabled(true);
      expect(await upgraded.experimentalGpuEnabled(), isTrue);
      final backup = await upgraded.exportBackup();
      await upgraded.deleteAllUserData();
      expect(await upgraded.experimentalGpuEnabled(), isFalse);
      await upgraded.restoreBackup(backup);
      expect(await upgraded.experimentalGpuEnabled(), isTrue);
      await upgraded.close();
    },
  );
}
