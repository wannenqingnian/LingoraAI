import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/local_engine.dart';
import 'package:lingora_ai/model_registry.dart';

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
}
