import 'dart:async';

import 'package:app_core/app_core.dart';

typedef TranslationStreamFactory = Stream<String> Function();

final class TranslationRouter {
  const TranslationRouter();

  Stream<String> translate({
    required TranslationMode mode,
    required bool localAvailable,
    required bool cloudAvailable,
    required bool strictOffline,
    required TranslationStreamFactory local,
    required TranslationStreamFactory cloud,
    void Function(Object error)? onLocalFallback,
  }) async* {
    if (mode == TranslationMode.local) {
      if (!localAvailable) {
        throw StateError('本地翻译模型未安装。');
      }
      await for (final chunk in local()) {
        yield chunk;
      }
      return;
    }
    if (mode == TranslationMode.cloud) {
      if (!cloudAvailable) {
        throw StateError('云端翻译未配置。');
      }
      yield* cloud();
      return;
    }
    if (localAvailable) {
      try {
        await for (final chunk in local()) {
          yield chunk;
        }
        return;
      } catch (error) {
        if (strictOffline || !cloudAvailable) rethrow;
        onLocalFallback?.call(error);
      }
    } else if (strictOffline) {
      throw StateError('严格离线模式下没有可用的本地翻译模型。');
    }
    if (!cloudAvailable) {
      throw StateError('本地翻译不可用，云端翻译也未配置。');
    }
    yield* cloud();
  }
}
