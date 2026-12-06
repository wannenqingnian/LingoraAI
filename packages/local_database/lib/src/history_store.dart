import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

import 'package:design_system/design_system.dart';
import 'package:translation_memory/translation_memory.dart';
import 'package:app_core/app_core.dart';

typedef HistoryEntry = ({
  int id,
  String source,
  String target,
  String sourceLanguage,
  String targetLanguage,
  DateTime created,
  bool favorite,
  String type,
});

typedef MaintenanceSettings = ({int retentionDays, bool strictOffline});
typedef ModelDownloadEntry = ({String id, String sha256, bool reinstall});
const defaultTranslationLanguages = (source: 'auto', target: 'zh');

typedef ModelUpdateSettings = ({
  bool automaticChecks,
  bool includeExperimental,
  String catalogUrl,
  String channel,
});

typedef TtsPreferences = ({
  double rate,
  double volume,
  bool autoSpeak,
  String voice,
});

class HistoryStore {
  HistoryStore._(this._db);

  final Database _db;
  static const _table = 'translations';

  static Future<HistoryStore> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final backend = factory ?? databaseFactory;
    final db = await backend.openDatabase(
      path ?? await _databasePath(backend),
      options: OpenDatabaseOptions(
        version: 19,
        onConfigure: (db) async {
          await db.rawQuery('PRAGMA secure_delete = ON');
        },
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE $_table (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              source TEXT NOT NULL,
              target TEXT NOT NULL,
              source_folded TEXT NOT NULL,
              target_folded TEXT NOT NULL,
              source_language TEXT NOT NULL,
              target_language TEXT NOT NULL,
              created INTEGER NOT NULL,
              favorite INTEGER NOT NULL DEFAULT 0,
              translation_type TEXT NOT NULL DEFAULT 'text'
            )
          ''');
          await _createHistoryPreferences(db);
          await _createLanguagePreferences(db);
          await _createGlossary(db);
          await _createTranslationPreferences(db);
          await _createAppSettings(db);
          await _createModelDownloadQueue(db);
        },
        onUpgrade: (db, old, _) async {
          if (old < 2) {
            final columns = await db.rawQuery('PRAGMA table_info($_table)');
            final names = {for (final row in columns) row['name'] as String};
            if (!names.contains('source_folded')) {
              await db.execute(
                "ALTER TABLE $_table ADD COLUMN "
                "source_folded TEXT NOT NULL DEFAULT ''",
              );
            }
            if (!names.contains('target_folded')) {
              await db.execute(
                "ALTER TABLE $_table ADD COLUMN "
                "target_folded TEXT NOT NULL DEFAULT ''",
              );
            }
            await db.execute(
              "UPDATE $_table SET source_folded = lower(source), "
              "target_folded = lower(target)",
            );
            await _createHistoryPreferences(db);
            await _createLanguagePreferences(db);
          }
          if (old < 3) await _createGlossary(db);
          if (old < 4) await _createTranslationPreferences(db);
          if (old < 5) {
            await db.execute(
              "ALTER TABLE $_table ADD COLUMN "
              "translation_type TEXT NOT NULL DEFAULT 'text'",
            );
          }
          if (old < 6) await _createAppSettings(db, includeTts: false);
          if (old < 7) {
            await db.execute(
              'ALTER TABLE app_settings ADD COLUMN '
              'tts_rate REAL NOT NULL DEFAULT 1.0',
            );
            await db.execute(
              'ALTER TABLE app_settings ADD COLUMN '
              'tts_volume REAL NOT NULL DEFAULT 1.0',
            );
            await db.execute(
              'ALTER TABLE app_settings ADD COLUMN '
              'tts_auto_speak INTEGER NOT NULL DEFAULT 1',
            );
            await db.execute(
              'ALTER TABLE app_settings ADD COLUMN '
              "tts_voice TEXT NOT NULL DEFAULT 'default'",
            );
          }
          if (old < 8) {
            final columns = await db.rawQuery(
              'PRAGMA table_info(app_settings)',
            );
            final names = {for (final row in columns) row['name'] as String};
            if (!names.contains('performance_mode')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                "performance_mode TEXT NOT NULL DEFAULT 'automatic'",
              );
            }
          }
          if (old < 9) {
            final columns = await db.rawQuery(
              'PRAGMA table_info(app_settings)',
            );
            final names = {for (final row in columns) row['name'] as String};
            if (!names.contains('model_auto_checks')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                'model_auto_checks INTEGER NOT NULL DEFAULT 0',
              );
            }
            if (!names.contains('model_include_experimental')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                'model_include_experimental INTEGER NOT NULL DEFAULT 0',
              );
            }
            if (!names.contains('model_catalog_url')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                "model_catalog_url TEXT NOT NULL DEFAULT ''",
              );
            }
            if (!names.contains('model_channel')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                "model_channel TEXT NOT NULL DEFAULT 'stable'",
              );
            }
          }
          if (old >= 6 && old < 10) {
            await db.execute(
              'ALTER TABLE app_settings ADD COLUMN '
              'model_wifi_only INTEGER NOT NULL DEFAULT 0',
            );
          }
          if (old < 11) await _createModelDownloadQueue(db);
          if (old >= 6 && old < 12) {
            await db.execute(
              'ALTER TABLE app_settings ADD COLUMN '
              "translation_mode TEXT NOT NULL DEFAULT 'local'",
            );
            await db.execute(
              'ALTER TABLE app_settings ADD COLUMN '
              "cloud_endpoint TEXT NOT NULL DEFAULT ''",
            );
            await db.execute(
              'ALTER TABLE app_settings ADD COLUMN '
              "cloud_provider TEXT NOT NULL DEFAULT ''",
            );
            await db.execute(
              'ALTER TABLE app_settings ADD COLUMN '
              "cloud_model TEXT NOT NULL DEFAULT ''",
            );
          }
          if (old >= 6 && old < 13) {
            await db.execute(
              'ALTER TABLE app_settings ADD COLUMN '
              "interface_language TEXT NOT NULL DEFAULT ''",
            );
          }
          if (old >= 6 && old < 14) {
            final columns = await db.rawQuery(
              'PRAGMA table_info(app_settings)',
            );
            final names = {for (final row in columns) row['name'] as String};
            if (!names.contains('theme_style')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                "theme_style TEXT NOT NULL DEFAULT 'liquidGlass'",
              );
            }
            if (!names.contains('theme_mode')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                "theme_mode TEXT NOT NULL DEFAULT 'system'",
              );
            }
            if (!names.contains('theme_accent')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                "theme_accent TEXT NOT NULL DEFAULT 'jade'",
              );
            }
          }
          if (old >= 6 && old < 15) {
            final columns = await db.rawQuery(
              'PRAGMA table_info(app_settings)',
            );
            final names = {for (final row in columns) row['name'] as String};
            if (!names.contains('glass_blur_enabled')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                'glass_blur_enabled INTEGER NOT NULL DEFAULT 0',
              );
            }
          }
          if (old >= 6 && old < 16) {
            final columns = await db.rawQuery(
              'PRAGMA table_info(app_settings)',
            );
            final names = {for (final row in columns) row['name'] as String};
            if (!names.contains('translation_source')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                "translation_source TEXT NOT NULL DEFAULT 'auto'",
              );
            }
            if (!names.contains('translation_target')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                "translation_target TEXT NOT NULL DEFAULT 'zh'",
              );
            }
          }
          if (old >= 6 && old < 17) {
            final columns = await db.rawQuery(
              'PRAGMA table_info(app_settings)',
            );
            if (!columns.any((row) => row['name'] == 'automatic_translation')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                'automatic_translation INTEGER NOT NULL DEFAULT 1',
              );
            }
          }
          if (old >= 6 && old < 18) {
            final columns = await db.rawQuery(
              'PRAGMA table_info(app_settings)',
            );
            if (!columns.any((row) => row['name'] == 'gpu_offload_enabled')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                'gpu_offload_enabled INTEGER NOT NULL DEFAULT 0',
              );
            }
          }
          if (old >= 6 && old < 19) {
            final columns = await db.rawQuery(
              'PRAGMA table_info(app_settings)',
            );
            final names = {for (final row in columns) row['name'] as String};
            if (!names.contains('cross_segment_context')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                'cross_segment_context INTEGER NOT NULL DEFAULT 1',
              );
            }
            if (!names.contains('mirror_preference')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                "mirror_preference TEXT NOT NULL DEFAULT 'auto'",
              );
            }
            if (!names.contains('custom_catalog_public_key')) {
              await db.execute(
                'ALTER TABLE app_settings ADD COLUMN '
                "custom_catalog_public_key TEXT NOT NULL DEFAULT ''",
              );
            }
          }
        },
      ),
    );
    final store = HistoryStore._(db);
    await store.cleanupExpired();
    return store;
  }

  static Future<void> _createGlossary(Database db) => db.execute('''
    CREATE TABLE glossary (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      source TEXT NOT NULL,
      target TEXT NOT NULL,
      source_folded TEXT NOT NULL,
      source_language TEXT NOT NULL,
      target_language TEXT NOT NULL,
      domain TEXT NOT NULL,
      priority INTEGER NOT NULL CHECK (priority BETWEEN 0 AND 9),
      UNIQUE (source_language, target_language, source_folded, domain)
    )
  ''');

  static Future<void> _createModelDownloadQueue(Database db) => db.execute('''
    CREATE TABLE model_download_queue (
      position INTEGER PRIMARY KEY AUTOINCREMENT,
      model_id TEXT NOT NULL UNIQUE,
      sha256 TEXT NOT NULL,
      reinstall INTEGER NOT NULL CHECK (reinstall IN (0, 1))
    )
  ''');

  Future<List<ModelDownloadEntry>> modelDownloadQueue() async => [
    for (final row in await _db.query(
      'model_download_queue',
      orderBy: 'position',
    ))
      (
        id: row['model_id'] as String,
        sha256: row['sha256'] as String,
        reinstall: row['reinstall'] == 1,
      ),
  ];

  Future<void> enqueueModelDownloads(List<ModelDownloadEntry> entries) =>
      _db.transaction((txn) async {
        for (final entry in entries) {
          final values = {
            'model_id': entry.id,
            'sha256': entry.sha256,
            'reinstall': entry.reinstall ? 1 : 0,
          };
          // Reconfirmed hashes update the existing slot without moving it.
          await txn.insert(
            'model_download_queue',
            values,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          await txn.update(
            'model_download_queue',
            values,
            where: 'model_id = ? AND (sha256 != ? OR ? = 1)',
            whereArgs: [entry.id, entry.sha256, entry.reinstall ? 1 : 0],
          );
        }
      });

  Future<void> removeModelDownload(ModelDownloadEntry entry) async {
    await _db.delete(
      'model_download_queue',
      where: 'model_id = ? AND sha256 = ?',
      whereArgs: [entry.id, entry.sha256],
    );
  }

  static Future<void> _createHistoryPreferences(Database db) async {
    await db.execute('''
      CREATE TABLE history_preferences (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        enabled INTEGER NOT NULL CHECK (enabled IN (0, 1))
      )
    ''');
    await db.insert('history_preferences', {'id': 1, 'enabled': 1});
  }

  static Future<void> _createTranslationPreferences(Database db) =>
      db.execute('''
        CREATE TABLE translation_preferences (
          id INTEGER PRIMARY KEY CHECK (id = 1),
          settings TEXT NOT NULL
        )
      ''');

  static Future<void> _createAppSettings(
    Database db, {
    bool includeTts = true,
  }) async {
    final ttsColumns = includeTts
        ? ''',
        tts_rate REAL NOT NULL DEFAULT 1.0,
        tts_volume REAL NOT NULL DEFAULT 1.0,
        tts_auto_speak INTEGER NOT NULL DEFAULT 1,
        tts_voice TEXT NOT NULL DEFAULT 'default'
        '''
        : '';
    await db.execute('''
      CREATE TABLE app_settings (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        retention_days INTEGER NOT NULL CHECK (retention_days IN (0, 7, 30, 90, 365)),
        strict_offline INTEGER NOT NULL CHECK (strict_offline IN (0, 1))
        $ttsColumns,
        performance_mode TEXT NOT NULL DEFAULT 'automatic',
        model_auto_checks INTEGER NOT NULL DEFAULT 0,
        model_include_experimental INTEGER NOT NULL DEFAULT 0,
        model_wifi_only INTEGER NOT NULL DEFAULT 0,
        model_catalog_url TEXT NOT NULL DEFAULT '',
        model_channel TEXT NOT NULL DEFAULT 'stable',
        translation_mode TEXT NOT NULL DEFAULT 'local',
        cloud_endpoint TEXT NOT NULL DEFAULT '',
        cloud_provider TEXT NOT NULL DEFAULT '',
        cloud_model TEXT NOT NULL DEFAULT '',
        interface_language TEXT NOT NULL DEFAULT '',
        theme_style TEXT NOT NULL DEFAULT 'liquidGlass',
        theme_mode TEXT NOT NULL DEFAULT 'system',
        theme_accent TEXT NOT NULL DEFAULT 'jade',
        glass_blur_enabled INTEGER NOT NULL DEFAULT 0,
        translation_source TEXT NOT NULL DEFAULT 'auto',
        translation_target TEXT NOT NULL DEFAULT 'zh',
        automatic_translation INTEGER NOT NULL DEFAULT 1,
        gpu_offload_enabled INTEGER NOT NULL DEFAULT 0,
        cross_segment_context INTEGER NOT NULL DEFAULT 1,
        mirror_preference TEXT NOT NULL DEFAULT 'auto',
        custom_catalog_public_key TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.insert('app_settings', {
      'id': 1,
      'retention_days': 30,
      'strict_offline': 0,
      if (includeTts) 'tts_rate': 1.0,
      if (includeTts) 'tts_volume': 1.0,
      if (includeTts) 'tts_auto_speak': 1,
      if (includeTts) 'tts_voice': 'default',
      'performance_mode': 'automatic',
      'model_auto_checks': 0,
      'model_include_experimental': 0,
      'model_catalog_url': '',
      'model_channel': 'stable',
      'translation_mode': 'local',
      'cloud_endpoint': '',
      'cloud_provider': '',
      'cloud_model': '',
    });
  }

  Future<TranslationPreferences> translationPreferences() async {
    final rows = await _db.query(
      'translation_preferences',
      columns: ['settings'],
      where: 'id = 1',
    );
    return rows.isEmpty
        ? const TranslationPreferences()
        : TranslationPreferences.decode(rows.single['settings'] as String);
  }

  Future<void> setTranslationPreferences(
    TranslationPreferences preferences,
  ) async {
    await _db.insert('translation_preferences', {
      'id': 1,
      'settings': preferences.encode(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<GlossaryTerm>> safeGlossaryTerms({
    String source = 'auto',
    String? target,
  }) async {
    try {
      final entries = await glossaryEntries(source: source, target: target);
      return [for (final entry in entries) entry.term];
    } catch (_) {
      return const [];
    }
  }

  Future<List<({int id, GlossaryTerm term})>> glossaryEntries({
    String source = 'auto',
    String? target,
  }) async {
    final filters = <String>[
      if (source != 'auto') 'source_language = ?',
      if (target != null) 'target_language = ?',
    ];
    final rows = await _db.query(
      'glossary',
      where: filters.isEmpty ? null : filters.join(' AND '),
      whereArgs: [if (source != 'auto') source, ?target],
      orderBy: 'priority DESC, id ASC',
    );
    return [
      for (final row in rows)
        (id: row['id'] as int, term: parseGlossaryTerm(row)),
    ];
  }

  Map<String, Object?> _glossaryRow(GlossaryTerm term) {
    final normal = parseGlossaryTerm(glossaryFields(term));
    return {
      ...glossaryFields(normal),
      'source_folded': normal.source.toLowerCase(),
    };
  }

  Future<void> saveGlossaryTerm(GlossaryTerm term, {int? id}) async {
    final row = _glossaryRow(term);
    if (id == null) {
      await _db.insert('glossary', row);
    } else {
      await _db.update('glossary', row, where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<void> deleteGlossaryTerm(int id) async {
    await _db.delete('glossary', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> importGlossary(List<GlossaryTerm> terms) async {
    final batch = _db.batch();
    for (final term in terms) {
      batch.insert(
        'glossary',
        _glossaryRow(term),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
  }

  static Future<void> _createLanguagePreferences(Database db) => db.execute('''
    CREATE TABLE language_preferences (
      code TEXT PRIMARY KEY NOT NULL,
      pinned INTEGER NOT NULL DEFAULT 0,
      last_used INTEGER
    )
  ''');

  Future<({Set<String> pinned, List<String> recent})>
  languagePreferences() async {
    final pinned = await _db.query(
      'language_preferences',
      columns: ['code'],
      where: 'pinned = 1',
    );
    final recent = await _db.query(
      'language_preferences',
      columns: ['code'],
      where: 'last_used IS NOT NULL',
      orderBy: 'last_used DESC, rowid DESC',
      limit: 6,
    );
    return (
      pinned: {for (final row in pinned) row['code'] as String},
      recent: [for (final row in recent) row['code'] as String],
    );
  }

  Future<void> pinLanguage(String code, bool pinned) =>
      _updateLanguage(code, {'pinned': pinned ? 1 : 0});

  Future<void> useLanguage(String code) => _updateLanguage(code, {
    'last_used': DateTime.now().microsecondsSinceEpoch,
  });

  Future<({String source, String target})> translationLanguages() async {
    final row = (await _db.query(
      'app_settings',
      columns: ['translation_source', 'translation_target'],
      where: 'id = 1',
    )).single;
    return (
      source: row['translation_source'] as String,
      target: row['translation_target'] as String,
    );
  }

  Future<void> setTranslationLanguages(String source, String target) async {
    await _db.update('app_settings', {
      'translation_source': source,
      'translation_target': target,
    }, where: 'id = 1');
  }

  Future<void> _updateLanguage(String code, Map<String, Object?> fields) =>
      _db.transaction((txn) async {
        await txn.insert('language_preferences', {
          'code': code,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        await txn.update(
          'language_preferences',
          fields,
          where: 'code = ?',
          whereArgs: [code],
        );
      });

  static Future<String> _databasePath(DatabaseFactory backend) async {
    if (Platform.isIOS) {
      final directory = await const MethodChannel(
        'app.lingora/history',
      ).invokeMethod<String>('localHistoryDirectory');
      if (directory == null) {
        throw StateError('Local history path unavailable.');
      }
      return '$directory/lingora_history.db';
    }
    return '${await backend.getDatabasesPath()}/history/lingora_history.db';
  }

  Future<bool> recordingEnabled() => _recordingEnabled(_db);

  Future<bool> _recordingEnabled(DatabaseExecutor db) async =>
      (await db.query(
        'history_preferences',
        columns: ['enabled'],
      )).single['enabled'] ==
      1;

  Future<void> setRecordingEnabled(bool enabled) async {
    await _db.update('history_preferences', {'enabled': enabled ? 1 : 0});
  }

  Future<int?> record({
    required String source,
    required String target,
    required String sourceLanguage,
    required String targetLanguage,
    required bool incognito,
    String type = 'text',
  }) async {
    if (incognito || source.trim().isEmpty || target.trim().isEmpty) {
      return null;
    }
    return _db.transaction((txn) async {
      if (!await _recordingEnabled(txn)) return null;
      return txn.insert(_table, {
        'source': source,
        'target': target,
        'source_folded': source.toLowerCase(),
        'target_folded': target.toLowerCase(),
        'source_language': sourceLanguage,
        'target_language': targetLanguage,
        'created': DateTime.now().millisecondsSinceEpoch,
        'translation_type': type,
      });
    });
  }

  Future<List<HistoryEntry>> find({
    String query = '',
    String? language,
    DateTime? date,
    bool favoritesOnly = false,
    String? type,
  }) async {
    final filters = <String>[];
    final args = <Object>[];
    final search = query.trim().toLowerCase();
    if (search.isNotEmpty) {
      filters.add(
        '(instr(source_folded, ?) > 0 OR instr(target_folded, ?) > 0)',
      );
      args.addAll([search, search]);
    }
    if (language != null) {
      filters.add('(source_language = ? OR target_language = ?)');
      args.addAll([language, language]);
    }
    if (date != null) {
      filters.add('created >= ? AND created < ?');
      args.addAll([
        DateTime(date.year, date.month, date.day).millisecondsSinceEpoch,
        DateTime(date.year, date.month, date.day + 1).millisecondsSinceEpoch,
      ]);
    }
    if (favoritesOnly) filters.add('favorite = 1');
    if (type != null) {
      filters.add('translation_type = ?');
      args.add(type);
    }
    final rows = await _db.query(
      _table,
      where: filters.isEmpty ? null : filters.join(' AND '),
      whereArgs: args,
      orderBy: 'created DESC, id DESC',
    );
    return [
      for (final row in rows)
        (
          id: row['id'] as int,
          source: row['source'] as String,
          target: row['target'] as String,
          sourceLanguage: row['source_language'] as String,
          targetLanguage: row['target_language'] as String,
          created: DateTime.fromMillisecondsSinceEpoch(row['created'] as int),
          favorite: row['favorite'] == 1,
          type: row['translation_type'] as String,
        ),
    ];
  }

  Future<List<({String source, String target, double score})>>
  similarTranslations(
    String text, {
    required String sourceLanguage,
    required String targetLanguage,
    int limit = 3,
  }) async {
    final rows = await _db.query(
      _table,
      columns: ['source', 'target'],
      where: 'source_language = ? AND target_language = ?',
      whereArgs: [sourceLanguage, targetLanguage],
      orderBy: 'created DESC, id DESC',
      limit: 250,
    );
    final matches = <({String source, String target, double score})>[];
    for (final row in rows) {
      final source = row['source'] as String;
      final score = translationSimilarity(text, source);
      if (score >= 0.35) {
        matches.add((
          source: source,
          target: row['target'] as String,
          score: score,
        ));
      }
    }
    matches.sort((left, right) => right.score.compareTo(left.score));
    return matches.take(limit).toList();
  }

  Future<void> setFavorite(int id, bool favorite) async {
    await _db.update(
      _table,
      {'favorite': favorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<bool?> isFavorite(int id) async {
    final rows = await _db.query(
      _table,
      columns: ['favorite'],
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : rows.single['favorite'] == 1;
  }

  Future<void> delete(Set<int> ids) async {
    final batch = _db.batch();
    for (final id in ids) {
      batch.delete(_table, where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
  }

  Future<void> clearHistory() async {
    await _db.delete(_table);
  }

  Future<MaintenanceSettings> maintenanceSettings() async {
    final rows = await _db.query(
      'app_settings',
      columns: ['retention_days', 'strict_offline'],
      where: 'id = 1',
    );
    final row = rows.single;
    return (
      retentionDays: row['retention_days'] as int,
      strictOffline: row['strict_offline'] == 1,
    );
  }

  Future<bool> wifiOnlyDownloads() async {
    final rows = await _db.query(
      'app_settings',
      columns: ['model_wifi_only'],
      where: 'id = 1',
    );
    return rows.single['model_wifi_only'] == 1;
  }

  Future<void> setWifiOnlyDownloads(bool enabled) => _db.update(
    'app_settings',
    {'model_wifi_only': enabled ? 1 : 0},
    where: 'id = 1',
  );

  Future<void> setMaintenanceSettings(MaintenanceSettings settings) async {
    if (!const {0, 7, 30, 90, 365}.contains(settings.retentionDays)) {
      throw ArgumentError.value(
        settings.retentionDays,
        'retentionDays',
        'Unsupported retention period.',
      );
    }
    await _db.update('app_settings', {
      'retention_days': settings.retentionDays,
      'strict_offline': settings.strictOffline ? 1 : 0,
    }, where: 'id = 1');
  }

  Future<TtsPreferences> ttsPreferences() async {
    final row = (await _db.query(
      'app_settings',
      columns: ['tts_rate', 'tts_volume', 'tts_auto_speak', 'tts_voice'],
      where: 'id = 1',
    )).single;
    return (
      rate: (row['tts_rate'] as num).toDouble(),
      volume: (row['tts_volume'] as num).toDouble(),
      autoSpeak: row['tts_auto_speak'] == 1,
      voice: row['tts_voice'] as String,
    );
  }

  Future<void> setTtsPreferences(TtsPreferences preferences) async {
    if (preferences.rate < 0.5 ||
        preferences.rate > 2 ||
        preferences.volume < 0 ||
        preferences.volume > 1 ||
        preferences.voice.length > 64) {
      throw ArgumentError('TTS preferences are outside the supported range.');
    }
    await _db.update('app_settings', {
      'tts_rate': preferences.rate,
      'tts_volume': preferences.volume,
      'tts_auto_speak': preferences.autoSpeak ? 1 : 0,
      'tts_voice': preferences.voice,
    }, where: 'id = 1');
  }

  Future<String> performanceMode() async {
    final row = (await _db.query(
      'app_settings',
      columns: ['performance_mode'],
      where: 'id = 1',
    )).single;
    return row['performance_mode'] as String;
  }

  Future<void> setPerformanceMode(String mode) async {
    if (!const {
      'automatic',
      'batterySaver',
      'fast',
      'balanced',
      'highAccuracy',
    }.contains(mode)) {
      throw ArgumentError.value(mode, 'mode', 'Unsupported performance mode.');
    }
    await _db.update('app_settings', {
      'performance_mode': mode,
    }, where: 'id = 1');
  }

  Future<bool> experimentalGpuEnabled() async {
    final row = (await _db.query(
      'app_settings',
      columns: ['gpu_offload_enabled'],
      where: 'id = 1',
    )).single;
    return row['gpu_offload_enabled'] == 1;
  }

  Future<void> setExperimentalGpuEnabled(bool enabled) async {
    await _db.update('app_settings', {
      'gpu_offload_enabled': enabled ? 1 : 0,
    }, where: 'id = 1');
  }

  Future<TranslationModeSettings> translationModeSettings() async {
    final row = (await _db.query(
      'app_settings',
      columns: [
        'translation_mode',
        'cloud_endpoint',
        'cloud_provider',
        'cloud_model',
      ],
      where: 'id = 1',
    )).single;
    return (
      mode: TranslationMode.fromName(row['translation_mode'] as String),
      endpoint: row['cloud_endpoint'] as String? ?? '',
      provider: row['cloud_provider'] as String? ?? '',
      model: row['cloud_model'] as String? ?? '',
    );
  }

  Future<bool> automaticTranslationEnabled() async {
    final row = (await _db.query(
      'app_settings',
      columns: ['automatic_translation'],
      where: 'id = 1',
    )).single;
    return row['automatic_translation'] == 1;
  }

  Future<void> setAutomaticTranslationEnabled(bool enabled) async {
    await _db.update('app_settings', {
      'automatic_translation': enabled ? 1 : 0,
    }, where: 'id = 1');
  }

  Future<void> setTranslationModeSettings(
    TranslationModeSettings settings,
  ) async {
    final normalized = (
      mode: settings.mode,
      endpoint: settings.endpoint.trim(),
      provider: settings.provider.trim(),
      model: settings.model.trim(),
    );
    validateTranslationModeSettings(normalized);
    await _db.update('app_settings', {
      'translation_mode': normalized.mode.name,
      'cloud_endpoint': normalized.endpoint,
      'cloud_provider': normalized.provider,
      'cloud_model': normalized.model,
    }, where: 'id = 1');
  }

  Future<String> interfaceLanguage() async {
    final row = (await _db.query(
      'app_settings',
      columns: ['interface_language'],
      where: 'id = 1',
    )).single;
    return row['interface_language'] as String;
  }

  Future<void> setInterfaceLanguage(String language) async {
    await _db.update('app_settings', {
      'interface_language': language,
    }, where: 'id = 1');
  }

  Future<AppThemeSettings> themeSettings() async {
    final rows = await _db.query(
      'app_settings',
      columns: [
        'theme_style',
        'theme_mode',
        'theme_accent',
        'glass_blur_enabled',
      ],
      where: 'id = 1',
    );
    if (rows.isEmpty) return defaultAppThemeSettings;
    final row = rows.single;
    return (
      style: AppThemeStyle.fromStorage(row['theme_style'] as String?),
      mode: themeModeFromStorage(row['theme_mode'] as String?),
      accent: AppAccentPalette.fromStorage(row['theme_accent'] as String?),
      glassBlurEnabled: row['glass_blur_enabled'] == 1,
    );
  }

  Future<void> setThemeSettings(AppThemeSettings settings) async {
    await _db.update('app_settings', {
      'theme_style': settings.style.storageValue,
      'theme_mode': themeModeToStorage(settings.mode),
      'theme_accent': settings.accent.storageValue,
      'glass_blur_enabled': settings.glassBlurEnabled ? 1 : 0,
    }, where: 'id = 1');
  }

  Future<ModelUpdateSettings> modelUpdateSettings() async {
    final rows = await _db.query(
      'app_settings',
      columns: [
        'model_auto_checks',
        'model_include_experimental',
        'model_catalog_url',
        'model_channel',
      ],
      where: 'id = 1',
    );
    if (rows.isEmpty) {
      return (
        automaticChecks: false,
        includeExperimental: false,
        catalogUrl: '',
        channel: 'stable',
      );
    }
    final row = rows.single;
    return (
      automaticChecks: row['model_auto_checks'] == 1,
      includeExperimental: row['model_include_experimental'] == 1,
      catalogUrl: row['model_catalog_url'] as String? ?? '',
      channel: row['model_channel'] as String? ?? 'stable',
    );
  }

  Future<void> setModelUpdateSettings(ModelUpdateSettings settings) async {
    if (settings.channel != 'stable' && settings.channel != 'experimental') {
      throw ArgumentError.value(
        settings.channel,
        'channel',
        'Unsupported model channel.',
      );
    }
    final catalogUrl = settings.catalogUrl.trim();
    if (catalogUrl.isNotEmpty) {
      final uri = Uri.tryParse(catalogUrl);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw const FormatException('模型目录地址必须是 HTTPS 地址。');
      }
    }
    await _db.update('app_settings', {
      'model_auto_checks': settings.automaticChecks ? 1 : 0,
      'model_include_experimental': settings.includeExperimental ? 1 : 0,
      'model_catalog_url': catalogUrl,
      'model_channel': settings.channel,
    }, where: 'id = 1');
  }

  Future<bool> crossSegmentContextEnabled() async {
    final rows = await _db.query(
      'app_settings',
      columns: ['cross_segment_context'],
      where: 'id = 1',
    );
    return rows.isEmpty ? true : rows.single['cross_segment_context'] != 0;
  }

  Future<void> setCrossSegmentContextEnabled(bool enabled) async {
    await _db.update('app_settings', {
      'cross_segment_context': enabled ? 1 : 0,
    }, where: 'id = 1');
  }

  Future<String> mirrorPreference() async {
    final rows = await _db.query(
      'app_settings',
      columns: ['mirror_preference'],
      where: 'id = 1',
    );
    return rows.isEmpty
        ? 'auto'
        : (rows.single['mirror_preference'] as String? ?? 'auto');
  }

  Future<void> setMirrorPreference(String preference) async {
    const allowed = {'auto', 'huggingface', 'modelscope', 'hfMirror', 'custom'};
    if (!allowed.contains(preference)) {
      throw ArgumentError.value(
        preference,
        'preference',
        'Unsupported mirror preference.',
      );
    }
    await _db.update('app_settings', {
      'mirror_preference': preference,
    }, where: 'id = 1');
  }

  Future<String> customCatalogPublicKey() async {
    final rows = await _db.query(
      'app_settings',
      columns: ['custom_catalog_public_key'],
      where: 'id = 1',
    );
    return rows.isEmpty
        ? ''
        : (rows.single['custom_catalog_public_key'] as String? ?? '');
  }

  Future<void> setCustomCatalogPublicKey(String publicKey) async {
    final normalized = publicKey.trim();
    if (normalized.isNotEmpty) {
      final decoded = base64Decode(normalized);
      if (decoded.length != 32) {
        throw const FormatException('Ed25519 公钥必须是 32 字节的 Base64 编码。');
      }
    }
    await _db.update('app_settings', {
      'custom_catalog_public_key': normalized,
    }, where: 'id = 1');
  }

  Future<int> cleanupExpired({DateTime? now}) async {
    final settings = await maintenanceSettings();
    if (settings.retentionDays == 0) return 0;
    final cutoff = (now ?? DateTime.now()).subtract(
      Duration(days: settings.retentionDays),
    );
    return _db.delete(
      _table,
      where: 'favorite = 0 AND created < ?',
      whereArgs: [cutoff.millisecondsSinceEpoch],
    );
  }

  Future<String> exportBackup() async {
    final entries = await _db.query(_table, orderBy: 'created ASC, id ASC');
    final glossary = await _db.query('glossary', orderBy: 'id ASC');
    final languages = await _db.query(
      'language_preferences',
      orderBy: 'code ASC',
    );
    final preferences = await translationPreferences();
    final enabled = await recordingEnabled();
    final settings = await maintenanceSettings();
    final tts = await ttsPreferences();
    final performanceMode = await this.performanceMode();
    final modelUpdates = await modelUpdateSettings();
    final translationMode = await translationModeSettings();
    final theme = await themeSettings();
    return const JsonEncoder.withIndent('  ').convert({
      'schemaVersion': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'historyEnabled': enabled,
      'retentionDays': settings.retentionDays,
      'strictOffline': settings.strictOffline,
      'wifiOnlyDownloads': await wifiOnlyDownloads(),
      'interfaceLanguage': await interfaceLanguage(),
      'automaticTranslation': await automaticTranslationEnabled(),
      'crossSegmentContext': await crossSegmentContextEnabled(),
      'mirrorPreference': await mirrorPreference(),
      'customCatalogPublicKey': await customCatalogPublicKey(),
      'theme': {
        'style': theme.style.storageValue,
        'mode': themeModeToStorage(theme.mode),
        'accent': theme.accent.storageValue,
        'glassBlurEnabled': theme.glassBlurEnabled,
      },
      'tts': {
        'rate': tts.rate,
        'volume': tts.volume,
        'autoSpeak': tts.autoSpeak,
        'voice': tts.voice,
      },
      'performanceMode': performanceMode,
      'experimentalGpu': await experimentalGpuEnabled(),
      'modelUpdates': {
        'automaticChecks': modelUpdates.automaticChecks,
        'includeExperimental': modelUpdates.includeExperimental,
        'catalogUrl': modelUpdates.catalogUrl,
        'channel': modelUpdates.channel,
      },
      'translationMode': {
        'mode': translationMode.mode.name,
        'endpoint': translationMode.endpoint,
        'provider': translationMode.provider,
        'model': translationMode.model,
      },
      'translationPreferences': preferences.encode(),
      'history': [
        for (final row in entries)
          {
            'source': row['source'],
            'target': row['target'],
            'sourceLanguage': row['source_language'],
            'targetLanguage': row['target_language'],
            'created': row['created'],
            'favorite': row['favorite'] == 1,
            'type': row['translation_type'],
          },
      ],
      'glossary': [
        for (final row in glossary)
          {
            'source': row['source'],
            'target': row['target'],
            'sourceLanguage': row['source_language'],
            'targetLanguage': row['target_language'],
            'domain': row['domain'],
            'priority': row['priority'],
          },
      ],
      'languages': [
        for (final row in languages)
          {
            'code': row['code'],
            'pinned': row['pinned'] == 1,
            'lastUsed': row['last_used'],
          },
      ],
    });
  }

  /// Replaces user data only after the complete backup has been validated.
  Future<void> restoreBackup(String source) async {
    if (utf8.encode(source).length > 64 * 1024 * 1024) {
      throw const FormatException('备份文件超过 64 MiB 限制。');
    }
    final document = jsonDecode(source);
    if (document is! Map || document['schemaVersion'] != 1) {
      throw const FormatException('不是受支持的 Lingora AI 备份。');
    }
    final history = document['history'];
    final glossary = document['glossary'];
    final languages = document['languages'];
    if (history is! List ||
        glossary is! List ||
        languages is! List ||
        history.length > 100000 ||
        glossary.length > glossaryEntryLimit ||
        languages.length > 2000) {
      throw const FormatException('备份内容格式或数量不正确。');
    }
    final enabled = document['historyEnabled'];
    final retention = document['retentionDays'];
    final offline = document['strictOffline'];
    final wifiOnly = document['wifiOnlyDownloads'] ?? false;
    final automaticTranslation = document['automaticTranslation'] ?? true;
    final crossSegmentContext = document['crossSegmentContext'] ?? true;
    final mirrorPref = document['mirrorPreference'] as String? ?? 'auto';
    final customCatalogKey =
        document['customCatalogPublicKey'] as String? ?? '';
    final interfaceLanguage = document['interfaceLanguage'] ?? '';
    if (interfaceLanguage is! String || interfaceLanguage.length > 35) {
      throw const FormatException('备份界面语言设置格式不正确。');
    }
    final themeDocument = document['theme'];
    final theme = themeDocument is Map
        ? (
            style: AppThemeStyle.fromStorage(themeDocument['style'] as String?),
            mode: themeModeFromStorage(themeDocument['mode'] as String?),
            accent: AppAccentPalette.fromStorage(
              themeDocument['accent'] as String?,
            ),
            glassBlurEnabled:
                themeDocument['glassBlurEnabled'] as bool? ?? false,
          )
        : defaultAppThemeSettings;
    final performanceMode = document['performanceMode'] ?? 'automatic';
    final experimentalGpu = document['experimentalGpu'] ?? false;
    final modelUpdatesDocument = document['modelUpdates'];
    final modelUpdates = modelUpdatesDocument is Map
        ? (
            automaticChecks:
                modelUpdatesDocument['automaticChecks'] as bool? ?? false,
            includeExperimental:
                modelUpdatesDocument['includeExperimental'] as bool? ?? false,
            catalogUrl: modelUpdatesDocument['catalogUrl'] as String? ?? '',
            channel: modelUpdatesDocument['channel'] as String? ?? 'stable',
          )
        : (
            automaticChecks: false,
            includeExperimental: false,
            catalogUrl: '',
            channel: 'stable',
          );
    final catalogUri = modelUpdates.catalogUrl.isEmpty
        ? null
        : Uri.tryParse(modelUpdates.catalogUrl);
    if ((catalogUri != null &&
            (catalogUri.scheme != 'https' || catalogUri.host.isEmpty)) ||
        (modelUpdates.channel != 'stable' &&
            modelUpdates.channel != 'experimental')) {
      throw const FormatException('备份模型更新设置格式不正确。');
    }
    final translationModeDocument = document['translationMode'];
    final translationModeMap = translationModeDocument is Map
        ? translationModeDocument
        : null;
    String translationModeString(String key) {
      if (translationModeMap == null) return '';
      final value = translationModeMap[key];
      if (value is! String) {
        throw const FormatException('备份翻译模式设置格式不正确。');
      }
      return value;
    }

    final translationModeName = translationModeMap == null
        ? 'local'
        : translationModeString('mode');
    final translationModeValue = TranslationMode.values
        .asNameMap()[translationModeName];
    final translationMode = (
      mode: translationModeValue ?? TranslationMode.local,
      endpoint: translationModeString('endpoint'),
      provider: translationModeString('provider'),
      model: translationModeString('model'),
    );
    if ((translationModeDocument != null && translationModeMap == null) ||
        (translationModeMap != null && translationModeValue == null)) {
      throw const FormatException('备份翻译模式设置格式不正确。');
    }
    validateTranslationModeSettings(translationMode);
    final preferences = document['translationPreferences'];
    if (enabled is! bool ||
        retention is! int ||
        !const {0, 7, 30, 90, 365}.contains(retention) ||
        offline is! bool ||
        wifiOnly is! bool ||
        automaticTranslation is! bool ||
        experimentalGpu is! bool ||
        performanceMode is! String ||
        !const {
          'automatic',
          'batterySaver',
          'fast',
          'balanced',
          'highAccuracy',
        }.contains(performanceMode) ||
        preferences is! String) {
      throw const FormatException('备份设置格式不正确。');
    }
    TranslationPreferences.decode(preferences);

    final ttsDocument = document['tts'];
    final tts = ttsDocument is Map
        ? (
            rate: (ttsDocument['rate'] as num?)?.toDouble() ?? 1,
            volume: (ttsDocument['volume'] as num?)?.toDouble() ?? 1,
            autoSpeak: ttsDocument['autoSpeak'] as bool? ?? true,
            voice: ttsDocument['voice'] as String? ?? 'default',
          )
        : (rate: 1.0, volume: 1.0, autoSpeak: true, voice: 'default');
    if (tts.rate < 0.5 ||
        tts.rate > 2 ||
        tts.volume < 0 ||
        tts.volume > 1 ||
        tts.voice.length > 64) {
      throw const FormatException('备份语音设置格式不正确。');
    }

    final historyRows = <Map<String, Object?>>[];
    for (final item in history) {
      if (item is! Map) throw const FormatException('备份历史格式不正确。');
      String text(String key) {
        final value = item[key];
        if (value is! String ||
            value.trim().isEmpty ||
            utf8.encode(value).length > 8 * 1024 * 1024) {
          throw const FormatException('备份历史文本无效。');
        }
        return value;
      }

      final createdAt = item['created'];
      final favorite = item['favorite'];
      final type = item['type'];
      if (createdAt is! int ||
          favorite is! bool ||
          type is! String ||
          !const {'text', 'speech', 'conversation', 'ocr'}.contains(type)) {
        throw const FormatException('备份历史字段无效。');
      }
      final original = text('source');
      final translated = text('target');
      historyRows.add({
        'source': original,
        'target': translated,
        'source_folded': original.toLowerCase(),
        'target_folded': translated.toLowerCase(),
        'source_language': text('sourceLanguage'),
        'target_language': text('targetLanguage'),
        'created': createdAt,
        'favorite': favorite ? 1 : 0,
        'translation_type': type,
      });
    }

    final glossaryRows = <Map<String, Object?>>[];
    for (final item in glossary) {
      if (item is! Map) throw const FormatException('备份术语格式不正确。');
      final term = parseGlossaryTerm({
        'source': item['source'],
        'target': item['target'],
        'source_language': item['sourceLanguage'],
        'target_language': item['targetLanguage'],
        'domain': item['domain'],
        'priority': item['priority'],
      });
      glossaryRows.add(_glossaryRow(term));
    }

    final languageRows = <Map<String, Object?>>[];
    final codes = <String>{};
    for (final item in languages) {
      if (item is! Map) throw const FormatException('备份语种偏好格式不正确。');
      final code = item['code'];
      final pinned = item['pinned'];
      final lastUsed = item['lastUsed'];
      if (code is! String ||
          code.trim().isEmpty ||
          code.length > 64 ||
          pinned is! bool ||
          (lastUsed != null && lastUsed is! int) ||
          !codes.add(code)) {
        throw const FormatException('备份语种偏好字段无效。');
      }
      languageRows.add({
        'code': code,
        'pinned': pinned ? 1 : 0,
        'last_used': lastUsed,
      });
    }

    await _db.transaction((txn) async {
      await txn.delete(_table);
      await txn.delete('glossary');
      await txn.delete('language_preferences');
      await txn.update('history_preferences', {'enabled': enabled ? 1 : 0});
      await txn.insert('translation_preferences', {
        'id': 1,
        'settings': preferences,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.update('app_settings', {
        'retention_days': retention,
        'strict_offline': offline ? 1 : 0,
        'model_wifi_only': wifiOnly ? 1 : 0,
        'tts_rate': tts.rate,
        'tts_volume': tts.volume,
        'tts_auto_speak': tts.autoSpeak ? 1 : 0,
        'tts_voice': tts.voice,
        'performance_mode': performanceMode,
        'gpu_offload_enabled': experimentalGpu ? 1 : 0,
        'model_auto_checks': modelUpdates.automaticChecks ? 1 : 0,
        'model_include_experimental': modelUpdates.includeExperimental ? 1 : 0,
        'model_catalog_url': modelUpdates.catalogUrl,
        'model_channel': modelUpdates.channel,
        'translation_mode': translationMode.mode.name,
        'automatic_translation': automaticTranslation ? 1 : 0,
        'cross_segment_context': crossSegmentContext == true ? 1 : 0,
        'mirror_preference': mirrorPref,
        'custom_catalog_public_key': customCatalogKey,
        'cloud_endpoint': translationMode.endpoint,
        'cloud_provider': translationMode.provider,
        'cloud_model': translationMode.model,
        'interface_language': interfaceLanguage,
        'theme_style': theme.style.storageValue,
        'theme_mode': themeModeToStorage(theme.mode),
        'theme_accent': theme.accent.storageValue,
        'glass_blur_enabled': theme.glassBlurEnabled ? 1 : 0,
      }, where: 'id = 1');
      for (final row in historyRows) {
        await txn.insert(_table, row);
      }
      for (final row in glossaryRows) {
        await txn.insert(
          'glossary',
          row,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      for (final row in languageRows) {
        await txn.insert('language_preferences', row);
      }
    });
  }

  Future<void> deleteAllUserData() async {
    await _db.transaction((txn) async {
      await txn.delete('model_download_queue');
      await txn.delete(_table);
      await txn.delete('glossary');
      await txn.delete('language_preferences');
      await txn.update('history_preferences', {'enabled': 1});
      await txn.insert('translation_preferences', {
        'id': 1,
        'settings': const TranslationPreferences().encode(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.update('app_settings', {
        'retention_days': 30,
        'strict_offline': 0,
        'model_wifi_only': 0,
        'tts_rate': 1.0,
        'tts_volume': 1.0,
        'tts_auto_speak': 1,
        'tts_voice': 'default',
        'performance_mode': 'automatic',
        'gpu_offload_enabled': 0,
        'model_auto_checks': 0,
        'model_include_experimental': 0,
        'model_catalog_url': '',
        'model_channel': 'stable',
        'translation_mode': 'local',
        'automatic_translation': 1,
        'cross_segment_context': 1,
        'mirror_preference': 'auto',
        'custom_catalog_public_key': '',
        'cloud_endpoint': '',
        'cloud_provider': '',
        'cloud_model': '',
        'interface_language': '',
        'translation_source': defaultTranslationLanguages.source,
        'translation_target': defaultTranslationLanguages.target,
        'theme_style': defaultAppThemeSettings.style.storageValue,
        'theme_mode': themeModeToStorage(defaultAppThemeSettings.mode),
        'theme_accent': defaultAppThemeSettings.accent.storageValue,
        'glass_blur_enabled': defaultAppThemeSettings.glassBlurEnabled ? 1 : 0,
      }, where: 'id = 1');
    });
    await _db.execute('VACUUM');
  }

  Future<void> close() => _db.close();
}

double translationSimilarity(String left, String right) {
  String normalize(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  final a = normalize(left);
  final b = normalize(right);
  if (a.isEmpty || b.isEmpty) return 0;
  if (a == b) return 1;
  Set<String> grams(String text, int size) => {
    for (var index = 0; index <= text.length - size; index++)
      text.substring(index, index + size),
  };
  double jaccard(Set<String> left, Set<String> right) {
    if (left.isEmpty || right.isEmpty) return 0;
    final overlap = left.intersection(right).length;
    return overlap / left.union(right).length;
  }

  final leftWords = a.split(RegExp(r'\s+')).toSet();
  final rightWords = b.split(RegExp(r'\s+')).toSet();
  final trigrams = jaccard(grams(a, 3), grams(b, 3));
  final bigrams = jaccard(grams(a, 2), grams(b, 2));
  final words = jaccard(leftWords, rightWords);
  return trigrams * 0.55 + bigrams * 0.25 + words * 0.2;
}
