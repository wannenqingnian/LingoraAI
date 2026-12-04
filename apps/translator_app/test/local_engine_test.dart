import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/local_engine.dart';

void main() {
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
}
