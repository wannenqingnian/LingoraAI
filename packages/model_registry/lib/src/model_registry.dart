import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'package:translation_memory/translation_memory.dart';
import 'package:app_core/app_core.dart';

final class TranslationModel {
  TranslationModel._(this._data);

  final Map<String, dynamic> _data;
  String get name => _data['name'] as String;
  String get id => _data['id'] as String;
  Uri get source => Uri.parse(_data['url'] as String);
  int get sizeBytes => _data['sizeBytes'] as int;
  String get sha256Hex => _data['sha256'] as String;
  Map<String, String> get languages =>
      Map<String, String>.unmodifiable((_data['languages'] as Map).cast());
  void validateInput(String text) {
    if (text.contains('\u0000') || text.contains('<｜hy_')) {
      throw const FormatException('Input contains a reserved model marker.');
    }
  }

  String promptPrefix(
    String target, {
    String source = 'auto',
    List<GlossaryTerm> glossary = const [],
    List<String> memories = const [],
    TranslationPreferences preferences = const TranslationPreferences(),
  }) => _buildPrompt(
    target,
    '',
    source: source,
    glossary: glossary,
    memories: memories,
    preferences: preferences,
    prefixOnly: true,
  );

  String prompt(
    String target,
    String text, {
    String source = 'auto',
    List<GlossaryTerm> glossary = const [],
    List<String> memories = const [],
    TranslationPreferences preferences = const TranslationPreferences(),
  }) => _buildPrompt(
    target,
    text,
    source: source,
    glossary: glossary,
    memories: memories,
    preferences: preferences,
    prefixOnly: false,
  );

  String _buildPrompt(
    String target,
    String text, {
    required String source,
    required List<GlossaryTerm> glossary,
    required List<String> memories,
    required TranslationPreferences preferences,
    required bool prefixOnly,
  }) {
    validateInput(text);
    final chat = _data['chat'] as Map<String, dynamic>;
    final terminology = _data['terminologyTemplate'] as String?;
    final memoryTemplate = _data['memoryTemplate'] as String?;
    final styleTemplate = _data['styleTemplate'] as String?;
    final rawTemplate = memories.isNotEmpty && memoryTemplate != null
        ? memoryTemplate
        : preferences.isDefault
        ? glossary.isEmpty || terminology == null
              ? _data['template'] as String
              : terminology
        : styleTemplate ?? terminology ?? _data['template'] as String;
    final template = prefixOnly
        ? rawTemplate.split('{text}').first
        : rawTemplate;
    final rawTerms = glossary
        .map((term) {
          final valid = parseGlossaryTerm(glossaryFields(term));
          return '`${valid.source}` translates to `${valid.target}`';
        })
        .join('\n');
    final useTerminologyHeader =
        rawTerms.isNotEmpty &&
        rawTemplate != terminology &&
        rawTemplate.contains('{terms}');
    final glossaryText = useTerminologyHeader
        ? 'Reference the following translations:\n$rawTerms\n\n'
        : rawTerms;
    final styleText = preferences.isDefault ? '' : preferences.instruction();
    final memoryText = memories.join('\n');
    // Replace placeholders in one pass so braces inside user text remain literal.
    final instruction = template.replaceAllMapped(
      RegExp(r'\{(?:target|text|terms|style|memory)\}'),
      (match) => switch (match[0]) {
        '{target}' => languages[target]!,
        '{text}' => text,
        '{style}' => styleText,
        '{memory}' => memoryText,
        _ => glossaryText,
      },
    );
    final sourceHint = source == 'auto' || _data['sourceHint'] == null
        ? ''
        : (_data['sourceHint'] as String).replaceFirst(
            '{source}',
            languages[source]!,
          );
    if (prefixOnly) return '${chat['prefix']}$sourceHint$instruction';
    return '${chat['prefix']}$sourceHint$instruction${chat['suffix']}';
  }

  static Future<TranslationModel> load() async => TranslationModel._(
    jsonDecode(await rootBundle.loadString('assets/hy_mt3.json'))
        as Map<String, dynamic>,
  );

  Future<File> get file async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}/$id.gguf');
  }

  /// Checks and moves an app-owned staging file into the installed location.
  Future<void> installStagedModel(File staged) async {
    if (await staged.length() != sizeBytes) {
      throw const FormatException('The selected file size is incorrect.');
    }
    final digest = await sha256.bind(staged.openRead()).first;
    if (digest.toString() != sha256Hex) {
      throw const FormatException('SHA-256 does not match the official model.');
    }
    final destination = await file;
    await destination.parent.create(recursive: true);
    final backup = File('${destination.path}.backup');
    if (await backup.exists()) await backup.delete();
    if (await destination.exists()) await destination.rename(backup.path);
    try {
      await staged.rename(destination.path);
    } catch (_) {
      if (await destination.exists()) await destination.delete();
      if (await backup.exists()) await backup.rename(destination.path);
      rethrow;
    }
  }

  Future<bool> get hasBackup async {
    final destination = await file;
    return File('${destination.path}.backup').exists();
  }

  Future<void> rollbackStagedModel() async {
    final destination = await file;
    final backup = File('${destination.path}.backup');
    if (!await backup.exists()) {
      throw const FileSystemException('没有可回滚的旧版翻译模型。');
    }
    if (await destination.exists()) await destination.delete();
    await backup.rename(destination.path);
  }

  Future<void> importModel(
    Stream<List<int>> bytes, {
    required void Function(int) progress,
  }) async {
    final destination = await file;
    await destination.parent.create(recursive: true);
    final temporary = await destination.parent.createTemp('model-import-');
    final incoming = File('${temporary.path}/model.gguf');
    final writer = incoming.openWrite();
    try {
      var received = 0;
      await writer.addStream(
        bytes.map((chunk) {
          received += chunk.length;
          if (received > sizeBytes) {
            throw const FormatException(
              'The selected file exceeds the model size limit.',
            );
          }
          progress(received);
          return chunk;
        }),
      );
      await writer.close();
      await installStagedModel(incoming);
    } finally {
      try {
        await writer.close();
      } finally {
        await temporary.delete(recursive: true);
      }
    }
  }
}
