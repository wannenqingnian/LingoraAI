import 'dart:convert';

import 'package:characters/characters.dart';

typedef TextSegment = ({String before, String text});
typedef TranslationPlan = ({List<TextSegment> segments, String after});

final _lines = RegExp(r'[^\r\n\u0085\u2028\u2029]+');
final _sentenceEnd = RegExp(r'[。！？｡]$');
final _sentenceEndBeforeSpace = RegExp(r'[.!?…]$');

// Leave ample room for model template tokens and expansion in the target language.
TranslationPlan splitTranslation(String input, {int byteLimit = 768}) {
  if (byteLimit < 1) throw ArgumentError.value(byteLimit, 'byteLimit');
  final segments = <TextSegment>[];
  final pending = StringBuffer();
  var offset = 0;
  for (final line in _lines.allMatches(input)) {
    pending.write(input.substring(offset, line.start));
    offset = line.end;
    final units = line.group(0)!.characters.toList();
    for (var start = 0; start < units.length;) {
      var end = start;
      var bytes = 0;
      var sentence = start;
      var word = start;
      while (end < units.length) {
        final unit = units[end];
        final length = utf8.encode(unit).length;
        if (bytes + length > byteLimit) break;
        bytes += length;
        end++;
        if (bytes * 2 < byteLimit) continue;
        if (unit.trim().isEmpty) word = end;
        if (_sentenceEnd.hasMatch(unit) ||
            (_sentenceEndBeforeSpace.hasMatch(unit) &&
                end < units.length &&
                units[end].trim().isEmpty)) {
          sentence = end;
        }
      }
      if (end == start) {
        throw const FormatException('单个字符组合超出了分段长度限制。');
      }
      if (end < units.length) {
        if (sentence > start) {
          end = sentence;
        } else if (word > start) {
          end = word;
        }
      }
      final piece = units.getRange(start, end).join();
      start = end;
      final left = piece.trimLeft();
      final body = left.trimRight();
      pending.write(piece.substring(0, piece.length - left.length));
      if (body.isEmpty) continue;
      segments.add((before: pending.toString(), text: body));
      pending
        ..clear()
        ..write(left.substring(body.length));
    }
  }
  pending.write(input.substring(offset));
  return (segments: segments, after: pending.toString());
}

typedef CrossSegmentContextEntry = ({String source, String target});

/// Maintains a bounded sliding window of recently translated segments so later
/// segments in a long document preserve cross-segment continuity within `n_ctx`.
final class CrossSegmentContextWindow {
  CrossSegmentContextWindow({
    this.maxSegments = 2,
    this.maxContextBytes = 512,
  }) {
    if (maxSegments < 1) throw ArgumentError.value(maxSegments, 'maxSegments');
    if (maxContextBytes < 64) {
      throw ArgumentError.value(maxContextBytes, 'maxContextBytes');
    }
  }

  final int maxSegments;
  final int maxContextBytes;
  final List<CrossSegmentContextEntry> _entries = [];

  List<CrossSegmentContextEntry> get entries => List.unmodifiable(_entries);

  void record(String source, String target) {
    final cleanSource = _normalize(source);
    final cleanTarget = _normalize(target);
    if (cleanSource.isEmpty || cleanTarget.isEmpty) return;
    final perSideBudget = (maxContextBytes ~/ (maxSegments * 2)).clamp(32, 256);
    _entries.add((
      source: _truncateUtf8(cleanSource, perSideBudget),
      target: _truncateUtf8(cleanTarget, perSideBudget),
    ));
    while (_entries.length > maxSegments || _totalBytes() > maxContextBytes) {
      if (_entries.length == 1) break;
      _entries.removeAt(0);
    }
  }

  List<String> formatPromptLines() => [
    for (final entry in _entries)
      '`${entry.source}` translates to `${entry.target}`',
  ];

  int _totalBytes() {
    var total = 0;
    for (final entry in _entries) {
      total +=
          utf8.encode(entry.source).length + utf8.encode(entry.target).length;
    }
    return total;
  }

  static String _normalize(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _truncateUtf8(String text, int maxBytes) {
    if (utf8.encode(text).length <= maxBytes) return text;
    final buffer = StringBuffer();
    var bytes = 0;
    for (final grapheme in text.characters) {
      final length = utf8.encode(grapheme).length;
      if (bytes + length > maxBytes) break;
      buffer.write(grapheme);
      bytes += length;
    }
    return buffer.toString().trimRight();
  }
}
