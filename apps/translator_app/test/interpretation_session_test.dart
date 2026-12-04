import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/interpretation_session.dart';

void main() {
  test('keeps temporary subtitles incremental and confirms them once', () {
    final session = InterpretationSession();
    final index = session.begin('hello');
    expect(session.hasTemporary, isTrue);

    session.updateSource(index, 'hello there');
    session.appendTranslation(index, '你好');
    session.appendTranslation(index, '，你好吗');
    expect(session.captions.single.translation, '你好，你好吗');
    expect(session.captions.single.confirmed, isFalse);

    session.confirm(index);
    expect(session.hasTemporary, isFalse);
    expect(session.captions.single.confirmed, isTrue);
    expect(() => session.appendTranslation(index, '!'), throwsStateError);
  });

  test('discards an unfinished caption without affecting later captions', () {
    final session = InterpretationSession();
    final discarded = session.begin('draft');
    session.discard(discarded);
    final confirmed = session.begin('final');
    session.confirm(confirmed);

    expect(session.captions, hasLength(1));
    expect(session.captions.single.source, 'final');
    expect(session.captions.single.confirmed, isTrue);
  });
}
