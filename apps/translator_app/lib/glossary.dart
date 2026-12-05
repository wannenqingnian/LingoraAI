import 'dart:convert';

typedef GlossaryTerm = ({
  String source,
  String target,
  String sourceLanguage,
  String targetLanguage,
  String domain,
  int priority,
});

const glossaryFileLimit = 1024 * 1024;
const glossaryEntryLimit = 1000;
final _invalid = RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029\x60]|<｜hy_');
final _word = RegExp(r'[\p{Script=Latin}\p{Nd}_]', unicode: true);

GlossaryTerm parseGlossaryTerm(Map<dynamic, dynamic> fields) {
  String field(String key, {bool optional = false}) {
    final value = fields[key];
    if (value is! String) throw const FormatException('术语字段格式不正确。');
    final trimmed = value.trim();
    if ((!optional && trimmed.isEmpty) ||
        _invalid.hasMatch(trimmed) ||
        utf8.encode(trimmed).length > 96) {
      throw const FormatException('每个术语字段须为单行，最多 96 个 UTF-8 字节。');
    }
    return trimmed;
  }

  final sourceLanguage = field('source_language');
  final targetLanguage = field('target_language');
  final priority = fields['priority'];
  if (sourceLanguage == 'auto' ||
      targetLanguage == 'auto' ||
      sourceLanguage == targetLanguage ||
      priority is! int ||
      priority < 0 ||
      priority > 9) {
    throw const FormatException('请选择不同的原文和译文语种，优先级须为 0–9。');
  }
  return (
    source: field('source'),
    target: field('target'),
    sourceLanguage: sourceLanguage,
    targetLanguage: targetLanguage,
    domain: field('domain', optional: true),
    priority: priority,
  );
}

Map<String, Object?> glossaryFields(GlossaryTerm term) => {
  'source': term.source,
  'target': term.target,
  'source_language': term.sourceLanguage,
  'target_language': term.targetLanguage,
  'domain': term.domain,
  'priority': term.priority,
};

List<GlossaryTerm> decodeGlossary(String text, Set<String> languages) {
  final document = jsonDecode(text);
  if (document is! Map ||
      document['version'] != 1 ||
      document['terms'] is! List) {
    throw const FormatException('请选择 Lingora AI 术语 JSON 文件。');
  }
  final rows = document['terms'] as List;
  if (rows.length > glossaryEntryLimit) {
    throw const FormatException('单个文件最多导入 1000 条术语。');
  }
  return rows.map((row) {
    if (row is! Map) throw const FormatException('术语条目格式不正确。');
    final term = parseGlossaryTerm(row);
    if (!languages.contains(term.sourceLanguage) ||
        !languages.contains(term.targetLanguage)) {
      throw const FormatException('文件包含当前模型清单不支持的语种。');
    }
    return term;
  }).toList();
}

List<GlossaryTerm> decodeGlossaryFile(
  String text,
  Set<String> languages, {
  required String extension,
}) => switch (extension.toLowerCase()) {
  'json' => decodeGlossary(text, languages),
  'csv' => _decodeCsvGlossary(text, languages),
  'tmx' => _decodeTmxGlossary(text, languages),
  'tbx' => _decodeTbxGlossary(text, languages),
  _ => throw const FormatException('仅支持 JSON、CSV、TMX 或 TBX 术语文件。'),
};

String encodeGlossaryFile(List<GlossaryTerm> terms, String extension) =>
    switch (extension.toLowerCase()) {
      'json' => const JsonEncoder.withIndent('  ').convert({
        'version': 1,
        'terms': [for (final term in terms) glossaryFields(term)],
      }),
      'csv' => _encodeCsvGlossary(terms),
      'tmx' => _encodeTmxGlossary(terms),
      'tbx' => _encodeTbxGlossary(terms),
      _ => throw const FormatException('仅支持 JSON、CSV、TMX 或 TBX 术语格式。'),
    };

List<GlossaryTerm> _checkedTerms(
  Iterable<Map<String, Object?>> rows,
  Set<String> languages,
) {
  final decoded = rows.toList();
  if (decoded.length > glossaryEntryLimit) {
    throw const FormatException('单个文件最多导入 1000 条术语。');
  }
  return [
    for (final row in decoded)
      () {
        final term = parseGlossaryTerm(row);
        if (!languages.contains(term.sourceLanguage) ||
            !languages.contains(term.targetLanguage)) {
          throw const FormatException('文件包含当前模型清单不支持的语种。');
        }
        return term;
      }(),
  ];
}

List<GlossaryTerm> _decodeCsvGlossary(String text, Set<String> languages) {
  final rows = _parseCsv(text);
  if (rows.isEmpty) throw const FormatException('CSV 术语文件为空。');
  final header = [for (final name in rows.first) name.trim().toLowerCase()];
  const required = {'source', 'target', 'source_language', 'target_language'};
  if (!required.every(header.contains)) {
    throw const FormatException(
      'CSV 必须包含 source,target,source_language,target_language 表头。',
    );
  }
  return _checkedTerms(
    rows
        .skip(1)
        .where((row) => row.any((value) => value.trim().isNotEmpty))
        .map(
          (row) => {
            for (var index = 0; index < header.length; index++)
              header[index]: index < row.length ? row[index] : '',
            'domain': '',
            'priority':
                int.tryParse(
                  header.contains('priority') &&
                          header.indexOf('priority') < row.length
                      ? row[header.indexOf('priority')]
                      : '',
                ) ??
                0,
          },
        ),
    languages,
  );
}

String _encodeCsvGlossary(List<GlossaryTerm> terms) {
  String escape(Object value) {
    final text = value.toString();
    return text.contains(RegExp(r'[",\r\n]'))
        ? '"${text.replaceAll('"', '""')}"'
        : text;
  }

  final output = StringBuffer(
    'source,target,source_language,target_language,domain,priority\r\n',
  );
  for (final term in terms) {
    output
      ..write(
        [
          term.source,
          term.target,
          term.sourceLanguage,
          term.targetLanguage,
          term.domain,
          term.priority,
        ].map(escape).join(','),
      )
      ..write('\r\n');
  }
  return output.toString();
}

List<List<String>> _parseCsv(String input) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  for (var index = 0; index < input.length; index++) {
    final char = input[index];
    if (quoted) {
      if (char == '"') {
        if (index + 1 < input.length && input[index + 1] == '"') {
          field.write('"');
          index++;
        } else {
          quoted = false;
        }
      } else {
        field.write(char);
      }
      continue;
    }
    if (char == '"' && field.isEmpty) {
      quoted = true;
    } else if (char == ',') {
      row.add(field.toString());
      field.clear();
    } else if (char == '\r' || char == '\n') {
      if (char == '\r' &&
          index + 1 < input.length &&
          input[index + 1] == '\n') {
        index++;
      }
      row.add(field.toString());
      field.clear();
      if (row.any((value) => value.isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      field.write(char);
    }
  }
  if (quoted) throw const FormatException('CSV 引号未闭合。');
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}

List<GlossaryTerm> _decodeTmxGlossary(String text, Set<String> languages) {
  final rows = <Map<String, Object?>>[];
  final units = RegExp(
    r'<tu\b[^>]*>([\s\S]*?)</tu>',
    caseSensitive: false,
  ).allMatches(text);
  for (final unit in units) {
    final variants = RegExp(
      r'<tuv\b[^>]*xml:lang\s*=\s*["'
      ']([^"'
      ']+)["'
      '][^>]*>'
      r'([\s\S]*?)</tuv>',
      caseSensitive: false,
    ).allMatches(unit[1]!);
    final parsed = <({String language, String text})>[];
    for (final variant in variants) {
      final segment = RegExp(
        r'<seg\b[^>]*>([\s\S]*?)</seg>',
        caseSensitive: false,
      ).firstMatch(variant[2]!);
      if (segment != null) {
        parsed.add((
          language: variant[1]!,
          text: _xmlUnescape(segment[1]!.trim()),
        ));
      }
    }
    if (parsed.length == 2 && parsed[0].language != parsed[1].language) {
      rows.add({
        'source': parsed[0].text,
        'target': parsed[1].text,
        'source_language': parsed[0].language.split(RegExp('[-_]')).first,
        'target_language': parsed[1].language.split(RegExp('[-_]')).first,
        'domain': '',
        'priority': 0,
      });
    }
  }
  if (rows.isEmpty) throw const FormatException('TMX 中没有可用的双语词条。');
  return _checkedTerms(rows, languages);
}

String _encodeTmxGlossary(List<GlossaryTerm> terms) {
  final output = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<tmx version="1.4">\n<header creationtool="Lingora AI"/>\n<body>\n',
  );
  for (final term in terms) {
    output
      ..writeln('  <tu>')
      ..writeln('    <tuv xml:lang="${_xmlEscape(term.sourceLanguage)}">')
      ..writeln('      <seg>${_xmlEscape(term.source)}</seg>')
      ..writeln('    </tuv>')
      ..writeln('    <tuv xml:lang="${_xmlEscape(term.targetLanguage)}">')
      ..writeln('      <seg>${_xmlEscape(term.target)}</seg>')
      ..writeln('    </tuv>')
      ..writeln('  </tu>');
  }
  return (output..write('</body>\n</tmx>\n')).toString();
}

List<GlossaryTerm> _decodeTbxGlossary(String text, Set<String> languages) {
  final rows = <Map<String, Object?>>[];
  final entries = RegExp(
    r'<termEntry\b[^>]*>([\s\S]*?)</termEntry>',
    caseSensitive: false,
  ).allMatches(text);
  for (final entry in entries) {
    final sets = RegExp(
      r'<langSet\b[^>]*(?:xml:lang|lang)\s*=\s*["'
      ']([^"'
      ']+)["'
      '][^>]*>'
      r'([\s\S]*?)</langSet>',
      caseSensitive: false,
    ).allMatches(entry[1]!);
    final parsed = <({String language, String text})>[];
    for (final set in sets) {
      final term = RegExp(
        r'<term\b[^>]*>([\s\S]*?)</term>',
        caseSensitive: false,
      ).firstMatch(set[2]!);
      if (term != null) {
        parsed.add((language: set[1]!, text: _xmlUnescape(term[1]!.trim())));
      }
    }
    if (parsed.length == 2 && parsed[0].language != parsed[1].language) {
      rows.add({
        'source': parsed[0].text,
        'target': parsed[1].text,
        'source_language': parsed[0].language.split(RegExp('[-_]')).first,
        'target_language': parsed[1].language.split(RegExp('[-_]')).first,
        'domain': '',
        'priority': 0,
      });
    }
  }
  if (rows.isEmpty) throw const FormatException('TBX 中没有可用的双语词条。');
  return _checkedTerms(rows, languages);
}

String _encodeTbxGlossary(List<GlossaryTerm> terms) {
  final output = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<tbx type="TBX-Basic" style="DCA" xml:lang="en">\n'
    '  <text><body>\n',
  );
  for (final term in terms) {
    output
      ..writeln('    <termEntry>')
      ..writeln('      <langSet xml:lang="${_xmlEscape(term.sourceLanguage)}">')
      ..writeln('        <tig><term>${_xmlEscape(term.source)}</term></tig>')
      ..writeln('      </langSet>')
      ..writeln('      <langSet xml:lang="${_xmlEscape(term.targetLanguage)}">')
      ..writeln('        <tig><term>${_xmlEscape(term.target)}</term></tig>')
      ..writeln('      </langSet>')
      ..writeln('    </termEntry>');
  }
  return (output..write('  </body></text>\n</tbx>\n')).toString();
}

String _xmlEscape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _xmlUnescape(String value) => value
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

List<GlossaryTerm> matchingGlossary(
  String text,
  List<GlossaryTerm> candidates,
) {
  final ordered = [...candidates]
    ..sort((a, b) {
      final priority = b.priority.compareTo(a.priority);
      if (priority != 0) return priority;
      final length = b.source.length.compareTo(a.source.length);
      if (length != 0) return length;
      final language = a.sourceLanguage.compareTo(b.sourceLanguage);
      if (language != 0) return language;
      final domain = a.domain.compareTo(b.domain);
      return domain != 0 ? domain : a.source.compareTo(b.source);
    });
  final selected = <GlossaryTerm>[];
  final occupied = <RegExpMatch>[];
  var budget = 768;
  for (final term in ordered) {
    final source = term.source;
    final cost =
        utf8.encode(source).length + utf8.encode(term.target).length + 24;
    if (cost > budget) continue;
    final left = _word.hasMatch(source[0])
        ? r'(?<![\p{Script=Latin}\p{Nd}_])'
        : '';
    final right = _word.hasMatch(source[source.length - 1])
        ? r'(?![\p{Script=Latin}\p{Nd}_])'
        : '';
    final pattern = RegExp(
      '$left${RegExp.escape(source)}$right',
      unicode: true,
      caseSensitive: false,
    );
    final matches = pattern.allMatches(text).toList();
    if (matches.isEmpty ||
        matches.any(
          (match) => occupied.any(
            (other) => match.start < other.end && other.start < match.end,
          ),
        )) {
      continue;
    }
    selected.add(term);
    occupied.addAll(matches);
    budget -= cost;
    if (selected.length == 6) break;
  }
  return selected;
}

/// Drops sentence-level translation memories that mention a matched glossary
/// source term without using that term's configured target translation.
List<({String source, String target})> filterConflictingMemories(
  List<({String source, String target})> memories,
  List<GlossaryTerm> matchedGlossary,
) {
  if (memories.isEmpty || matchedGlossary.isEmpty) return memories;
  return [
    for (final entry in memories)
      if (!matchingGlossary(entry.source, matchedGlossary).any(
        (term) => !entry.target.toLowerCase().contains(
          term.target.toLowerCase(),
        ),
      ))
        entry,
  ];
}
