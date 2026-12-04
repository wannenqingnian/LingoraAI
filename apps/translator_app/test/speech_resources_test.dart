import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/model_catalog_repository.dart';
import 'package:lingora_ai/speech_resources.dart';
import 'package:lingora_ai/unified_model_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'streaming ASR is an experimental resource with pinned model files',
    () async {
      final resources = await SpeechResources.load();
      final offline = resources.byType(SpeechResourceType.asr)!;
      final streaming = resources.byType(
        SpeechResourceType.asr,
        streaming: true,
      )!;
      final catalog = await const ModelCatalogRepository().loadBundled();
      final model = catalog.models.singleWhere(
        (model) => model.id == streaming.id,
      );

      expect(offline.id, 'sensevoice-small-int8');
      expect(streaming.asrFiles, [
        'encoder.int8.onnx',
        'decoder.onnx',
        'joiner.int8.onnx',
        'tokens.txt',
      ]);
      expect(streaming.languages, ['zh', 'en']);
      expect(model.stage, ModelStage.experimental);
      expect(model.verification, ModelVerification.verified);
      expect(model.sizeBytes, streaming.sizeBytes);
      expect(model.sha256, streaming.sha256);
      expect(model.downloadUrl.toString(), streaming.downloadUrl);
    },
  );

  test(
    'installs a verified ASR archive and retains it after an incomplete update',
    () async {
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final directory = await Directory.systemTemp.createTemp(
        'lingora-asr-pack-',
      );
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      });

      const names = [
        'encoder.int8.onnx',
        'decoder.onnx',
        'joiner.int8.onnx',
        'tokens.txt',
      ];
      final archive = File('${directory.path}/streaming.tar.bz2');
      Future<SpeechResource> stage(Iterable<String> paths) async {
        final files = Archive();
        for (final path in paths) {
          files.addFile(ArchiveFile.string(path, 'fixture'));
        }
        final bytes = BZip2Encoder().encodeBytes(
          TarEncoder().encodeBytes(files),
        );
        await archive.writeAsBytes(bytes);
        return SpeechResource(
          id: 'fixture-asr',
          name: 'Fixture',
          type: SpeechResourceType.asr,
          publisher: 'Fixture',
          engine: 'sherpa-onnx',
          license: 'Apache-2.0',
          source: 'https://example.test/',
          sizeBytes: bytes.length,
          languages: const ['zh', 'en'],
          verified: false,
          sha256: sha256.convert(bytes).toString(),
          streaming: true,
          asrFiles: names,
        );
      }

      final complete = await stage(names.map((name) => 'model/$name'));
      await SpeechResources.installDownload(complete, archive);
      expect(await SpeechResources.isInstalled(complete), isTrue);

      final incomplete = await stage([
        for (final name in names.take(3)) 'model/$name',
        'other-model/tokens.txt',
      ]);
      await expectLater(
        SpeechResources.installDownload(incomplete, archive),
        throwsFormatException,
      );
      expect(await SpeechResources.isInstalled(complete), isTrue);
    },
  );
}
