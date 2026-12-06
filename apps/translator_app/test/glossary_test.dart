import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:translation_memory/translation_memory.dart';
import 'package:local_database/local_database.dart';
import 'package:model_registry/model_registry.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

GlossaryTerm term(
  String source,
  String target, {
  String from = 'en',
  int priority = 0,
  String domain = '',
}) => (
  source: source,
  target: target,
  sourceLanguage: from,
  targetLanguage: 'zh',
  domain: domain,
  priority: priority,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('uses priority and specificity and avoids partial Latin words', () {
    final short = term('Gate', '门');
    final long = term('Moon Gate', '月之门');
    final higher = term('Gate', '传送门', priority: 8, domain: '游戏');
    expect(matchingGlossary('the moon gate', [short, long]), [long]);
    expect(matchingGlossary('the Moon Gate', [short, long, higher]), [higher]);
    expect(matchingGlossary('Gates and gatekeeper', [short]), isEmpty);
    expect(matchingGlossary('state-of-the-art Gate', [short]), [short]);
  });

  test(
    'uses the model glossary format and preserves literal placeholders',
    () async {
      final model = await TranslationModel.load();
      final rule = term('Moon Gate', '月之门 {text}');
      final prompt = model.prompt(
        'zh',
        'Moon Gate has {terms}.',
        glossary: [rule],
      );
      expect(prompt, contains('`Moon Gate` translates to `月之门 {text}`'));
      expect(prompt, contains('Moon Gate has {terms}.'));
      expect(model.prompt('zh', 'hello'), isNot(contains('Reference')));
      expect(
        () => parseGlossaryTerm(glossaryFields(term('Gate', '<｜hy_'))),
        throwsFormatException,
      );
      final memoryPrompt = model.prompt(
        'zh',
        'Moon Gate is open.',
        memories: const ['`Moon Gate` translates to `月之门`'],
      );
      expect(memoryPrompt, contains('translation memory'));
      expect(memoryPrompt, contains('`Moon Gate` translates to `月之门`'));
    },
  );

  test(
    'JSON round trips and SQLite import preserves existing terms by direction',
    () async {
      final store = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(store.close);
      final existing = term('Moon Gate', '月门', domain: '游戏');
      await store.saveGlossaryTerm(existing);
      final exported = jsonEncode({
        'version': 1,
        'terms': [
          glossaryFields(term('moon gate', 'SAME', domain: '游戏')),
          glossaryFields(term('Porte', '入境站', from: 'fr')),
        ],
      });
      await store.importGlossary(decodeGlossary(exported, {'en', 'fr', 'zh'}));
      expect(
        (await store.glossaryEntries(source: 'en', target: 'zh')).single.term,
        existing,
      );
      var rows = await store.glossaryEntries(target: 'zh');
      expect(rows.length, 2);
      await store.deleteGlossaryTerm(rows.first.id);
      rows = await store.glossaryEntries(target: 'zh');
      expect(rows.single.term.sourceLanguage, 'fr');
      expect(() => decodeGlossary(exported, {'zh'}), throwsFormatException);
    },
  );

  test('CSV, TMX and TBX glossary files round trip safely', () {
    final terms = [
      term('Gate, "North"', '北门 & <入口>', domain: '景点'),
      term('Hello', '你好', priority: 7),
    ];
    for (final extension in ['csv', 'tmx', 'tbx']) {
      final encoded = encodeGlossaryFile(terms, extension);
      final decoded = decodeGlossaryFile(encoded, {
        'en',
        'zh',
      }, extension: extension);
      expect(decoded, hasLength(2), reason: extension);
      expect(decoded.first.source, terms.first.source, reason: extension);
      expect(decoded.first.target, terms.first.target, reason: extension);
    }
  });

  test(
    'auto source glossary filters conflicting memories and keeps term heading',
    () async {
      final store = await HistoryStore.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(store.close);
      final enRule = term('Moon Gate', '月门定制');
      final jaRule = term('さくら', '樱花定制', from: 'ja');
      await store.saveGlossaryTerm(enRule);
      await store.saveGlossaryTerm(jaRule);

      final autoTerms = await store.safeGlossaryTerms(
        source: 'auto',
        target: 'zh',
      );
      expect(autoTerms, [enRule, jaRule]);

      final matched = matchingGlossary('Open the Moon Gate', autoTerms);
      expect(matched, [enRule]);

      final memories = [
        (source: 'Open the Moon Gate', target: '打开月亮门'),
        (source: 'Goodbye friend', target: '再见朋友'),
      ];
      final kept = filterConflictingMemories(memories, matched);
      expect(kept, [(source: 'Goodbye friend', target: '再见朋友')]);

      final model = await TranslationModel.load();
      final combinedPrompt = model.prompt(
        'zh',
        'Open the Moon Gate',
        source: 'auto',
        glossary: matched,
        memories: [
          for (final entry in kept) '`${entry.source}` translates to `${entry.target}`',
        ],
      );
      expect(combinedPrompt, contains('Reference the following translations:\n`Moon Gate` translates to `月门定制`'));
      expect(combinedPrompt, isNot(contains('打开月亮门')));
    },
  );
}
