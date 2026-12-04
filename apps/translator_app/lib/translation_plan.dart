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
