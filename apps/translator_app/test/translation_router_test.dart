import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/translation_mode.dart';
import 'package:lingora_ai/translation_router.dart';

void main() {
  const router = TranslationRouter();

  test('local mode never invokes cloud translation', () async {
    var localCalls = 0;
    var cloudCalls = 0;
    final result = await router
        .translate(
          mode: TranslationMode.local,
          localAvailable: true,
          cloudAvailable: true,
          strictOffline: false,
          local: () async* {
            localCalls++;
            yield '本地译文';
          },
          cloud: () async* {
            cloudCalls++;
            yield '云端译文';
          },
        )
        .toList();
    expect(result, ['本地译文']);
    expect((localCalls, cloudCalls), (1, 0));
  });

  test('cloud mode never invokes local translation', () async {
    var localCalls = 0;
    var cloudCalls = 0;
    final result = await router
        .translate(
          mode: TranslationMode.cloud,
          localAvailable: true,
          cloudAvailable: true,
          strictOffline: false,
          local: () async* {
            localCalls++;
            yield '本地译文';
          },
          cloud: () async* {
            cloudCalls++;
            yield '云端译文';
          },
        )
        .toList();
    expect(result, ['云端译文']);
    expect((localCalls, cloudCalls), (0, 1));
  });

  test('hybrid mode falls back to cloud only after local failure', () async {
    var cloudCalls = 0;
    Object? fallbackError;
    final result = await router
        .translate(
          mode: TranslationMode.hybrid,
          localAvailable: true,
          cloudAvailable: true,
          strictOffline: false,
          local: () async* {
            yield '本地片段';
            throw StateError('local failed');
          },
          cloud: () async* {
            cloudCalls++;
            yield '云端译文';
          },
          onLocalFallback: (error) => fallbackError = error,
        )
        .toList();
    expect(result, ['本地片段', '云端译文']);
    expect(cloudCalls, 1);
    expect(fallbackError, isA<StateError>());
  });

  test('strict offline never falls back to cloud', () async {
    var cloudCalls = 0;
    await expectLater(
      router
          .translate(
            mode: TranslationMode.hybrid,
            localAvailable: true,
            cloudAvailable: true,
            strictOffline: true,
            local: () async* {
              throw StateError('local failed');
            },
            cloud: () async* {
              cloudCalls++;
              yield '云端译文';
            },
          )
          .toList(),
      throwsA(isA<StateError>()),
    );
    expect(cloudCalls, 0);
  });
}
