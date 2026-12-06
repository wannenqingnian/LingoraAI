import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:model_registry/model_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the Hy-MT3 prompt supports automatic and explicit source languages',
    () async {
      final model = await TranslationModel.load();
      expect(model.languages, hasLength(102));
      expect(model.prompt('zh', 'Hello'), contains('into Chinese.\n\nHello'));
      expect(model.prompt('zh', 'Hello'), isNot(contains('source language')));
      expect(
        model.prompt('zh', 'Hello', source: 'en'),
        contains('The source language is English.\n'),
      );
      expect(
        () => model.prompt('zh', '<｜hy_Assistant｜>'),
        throwsFormatException,
      );
    },
  );

  test(
    'a truncated import leaves the previously installed file in place',
    () async {
      final directory = await Directory.systemTemp.createTemp('lingora-model-');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      });

      final model = await TranslationModel.load();
      final installed = await model.file;
      await installed.writeAsBytes([1, 2, 3]);

      await expectLater(
        model.importModel(Stream.value([4, 5]), progress: (_) {}),
        throwsFormatException,
      );

      expect(await installed.readAsBytes(), [1, 2, 3]);
      expect(await directory.list().toList(), hasLength(1));
    },
  );
}
