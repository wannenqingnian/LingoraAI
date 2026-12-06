import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inference_scheduler/inference_scheduler.dart';
import 'package:model_registry/model_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a native load error ends the inference stream', () async {
    await expectLater(
      const LocalEngine().translate('missing.gguf', 'test'),
      emitsInOrder([emitsError(isA<StateError>()), emitsDone]),
    );
  });

  test('cancelling during worker startup waits for its exit', () async {
    final subscription = const LocalEngine()
        .translate('missing.gguf', 'test')
        .listen((_) => fail('No translation should be produced.'));
    await subscription.cancel();
  });

  test('promptPrefix matches the exact prefix before user text', () async {
    final model = await TranslationModel.load();
    final prefix = model.promptPrefix('ko');
    final full = model.prompt('ko', '你好世界');
    expect(prefix, isNotEmpty);
    expect(full, startsWith(prefix));
    expect(full, endsWith('你好世界<｜hy_Assistant｜>'));
  });

  test('decodeText tolerates split and malformed UTF-8 sequences', () async {
    final decoded = await Stream<List<int>>.fromIterable([
      [0xE4, 0xB8],
      [0xAD, 0x80],
      utf8.encode('译文'),
    ]).decodeText().join();
    expect(decoded, '中\uFFFD译文');
  });
}
