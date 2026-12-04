import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/translation_plan.dart';

String reconstruct(TranslationPlan plan) =>
    plan.segments.map((segment) => segment.before + segment.text).join() +
    plan.after;

void main() {
  test('preserves line endings, blank lines, indentation and margins', () {
    const input = '  First.\r\n\r\n\t第二行   \u2028 ثالثاً.\n  ';
    final plan = splitTranslation(input);
    expect(plan.segments.map((segment) => segment.text), [
      'First.',
      '第二行',
      'ثالثاً.',
    ]);
    expect(plan.segments[1].before, '\r\n\r\n\t');
    expect(plan.segments[2].before, '   \u2028 ');
    expect(plan.after, '\n  ');
    expect(reconstruct(plan), input);
  });

  test('favors sentence breaks, then splits unspaced text safely', () {
    const input = 'First sentence. And then a second sentence.';
    final plan = splitTranslation(input, byteLimit: 23);
    expect(plan.segments.first.text, 'First sentence.');
    expect(reconstruct(plan), input);

    const grapheme = '👩🏽‍💻';
    final long = List.filled(300, '汉$grapheme').join();
    final unicode = splitTranslation(long);
    expect(unicode.segments.length, greaterThan(1));
    expect(
      unicode.segments.every((part) => utf8.encode(part.text).length <= 768),
      isTrue,
    );
    expect(
      unicode.segments.every(
        (part) =>
            part.text.replaceAll('汉', '').replaceAll(grapheme, '').isEmpty,
      ),
      isTrue,
    );
    expect(reconstruct(unicode), long);
  });
}
