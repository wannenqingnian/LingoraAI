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
    'Korean local speech requires a complete Supertonic installation',
    () async {
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final directory = await Directory.systemTemp.createTemp(
        'lingora-ko-tts-',
      );
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      });
      final resources = await SpeechResources.load();
      final voice = resources.resources.singleWhere(
        (resource) => resource.id == 'supertonic-3-int8',
      );
      const repository = ModelCatalogRepository();
      final catalog = await repository.loadBundled();
      final model = catalog.models.singleWhere((model) => model.id == voice.id);
      final previousCatalog = ModelCatalogPayload(
        schemaVersion: catalog.schemaVersion,
        generatedAt: catalog.generatedAt,
        models: catalog.models.where((item) => item.id != voice.id).toList(),
        bundles: catalog.bundles,
      );
      expect(
        repository.withBundledVoices(previousCatalog, catalog).models,
        contains(model),
      );
      expect(model.sizeBytes, voice.sizeBytes);
      expect(model.sha256, voice.sha256);
      expect(model.downloadUrl.toString(), voice.downloadUrl);
      expect(model.languages, voice.languages);

      Future<void> installFixture(Iterable<String> names) async {
        final files = Archive();
        for (final name in names) {
          files.addFile(ArchiveFile.string('model/$name', 'fixture'));
        }
        final bytes = BZip2Encoder().encodeBytes(
          TarEncoder().encodeBytes(files),
        );
        final archive = await File(
          '${directory.path}/supertonic.tar.bz2',
        ).writeAsBytes(bytes);
        final fixture = SpeechResource(
          id: voice.id,
          name: voice.name,
          type: voice.type,
          publisher: voice.publisher,
          engine: voice.engine,
          license: voice.license,
          source: voice.source,
          sizeBytes: bytes.length,
          languages: voice.languages,
          verified: false,
          sha256: sha256.convert(bytes).toString(),
          ttsFiles: voice.ttsFiles,
        );
        await SpeechResources.installDownload(fixture, archive);
      }

      expect(await resources.installedTtsForLanguage('ko'), isEmpty);
      await expectLater(
        installFixture(voice.ttsFiles.skip(1)),
        throwsFormatException,
      );
      await installFixture(voice.ttsFiles);
      final installed = (await resources.installedTtsForLanguage('ko')).single;
      expect(installed.resource.id, voice.id);
      expect(installed.tokens, isNull);
      expect(await resources.installedTtsForLanguage('zh'), isEmpty);
      await expectLater(
        installFixture(voice.ttsFiles.take(voice.ttsFiles.length - 1)),
        throwsFormatException,
      );
      expect(await SpeechResources.isInstalled(voice), isTrue);
    },
  );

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
