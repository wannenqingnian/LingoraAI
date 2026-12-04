import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'model_registry.dart';
import 'ocr_models.dart';
import 'speech_resources.dart';
import 'unified_model_catalog.dart';

/// Resolves signed catalog entries to the installers and files used by the
/// feature pages, so a shared artifact is never downloaded twice.
final class CatalogArtifactInstaller {
  const CatalogArtifactInstaller();

  Future<bool> isInstalled(ModelArtifact artifact) async {
    if (artifact.runtime == 'platform') return true;
    switch (artifact.kind) {
      case ModelKind.translation:
        final model = await TranslationModel.load();
        if (model.id != artifact.id) return false;
        final file = await model.file;
        return await file.exists() && await file.length() == artifact.sizeBytes;
      case ModelKind.ocrDetector:
      case ModelKind.ocrRecognizer:
      case ModelKind.ocrOrientation:
        final entry = await _ocrEntry(artifact);
        final file = await (await OcrModelPack.load()).file(entry);
        return await file.exists() && await file.length() == artifact.sizeBytes;
      case ModelKind.asr:
      case ModelKind.vad:
        final resource = await _speechResource(artifact);
        return SpeechResources.isInstalled(resource);
      case ModelKind.tts:
        return SpeechResources.isInstalled(await _speechResource(artifact));
      case ModelKind.dictionary:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) return SpeechResources.isInstalled(speech);
        final file = await resourceFile(artifact);
        return await file.exists() && await file.length() == artifact.sizeBytes;
      case ModelKind.aiOcr:
      case ModelKind.documentLayout:
      case ModelKind.languageDetection:
      case ModelKind.audioDenoise:
      case ModelKind.punctuation:
      case ModelKind.imageInpainting:
      case ModelKind.font:
      case ModelKind.voice:
        final file = await resourceFile(artifact);
        return await file.exists() && await file.length() == artifact.sizeBytes;
    }
  }

  Future<File> partial(ModelArtifact artifact) async {
    final support = await getApplicationSupportDirectory();
    return File(
      '${support.path}/model-downloads/'
      '${_safeName(artifact.id)}-${artifact.sha256}.part',
    );
  }

  Future<void> install(ModelArtifact artifact, File staged) async {
    if (artifact.runtime == 'platform') {
      throw FormatException('${artifact.id} 由操作系统管理，不需要下载。');
    }
    switch (artifact.kind) {
      case ModelKind.translation:
        final model = await TranslationModel.load();
        if (model.id != artifact.id) {
          throw FormatException('${artifact.id} 尚未接入文本翻译运行时。');
        }
        await model.installStagedModel(staged);
        return;
      case ModelKind.ocrDetector:
      case ModelKind.ocrRecognizer:
      case ModelKind.ocrOrientation:
        final pack = await OcrModelPack.load();
        await pack.install(await _ocrEntry(artifact), staged);
        return;
      case ModelKind.asr:
      case ModelKind.vad:
        await SpeechResources.installDownload(
          await _speechResource(artifact),
          staged,
        );
        return;
      case ModelKind.tts:
        await SpeechResources.installDownload(
          await _speechResource(artifact),
          staged,
        );
        return;
      case ModelKind.dictionary:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) {
          await SpeechResources.installDownload(speech, staged);
          return;
        }
        final destination = await resourceFile(artifact);
        await _replaceGenericFile(artifact, staged, destination);
        return;
      case ModelKind.aiOcr:
      case ModelKind.documentLayout:
      case ModelKind.languageDetection:
      case ModelKind.audioDenoise:
      case ModelKind.punctuation:
      case ModelKind.imageInpainting:
      case ModelKind.font:
      case ModelKind.voice:
        final destination = await resourceFile(artifact);
        await _replaceGenericFile(artifact, staged, destination);
        return;
    }
  }

  Future<void> remove(ModelArtifact artifact) async {
    if (artifact.runtime == 'platform') {
      throw FormatException('系统资源必须由操作系统管理。');
    }
    switch (artifact.kind) {
      case ModelKind.translation:
        final model = await TranslationModel.load();
        if (model.id == artifact.id) {
          final file = await model.file;
          if (await file.exists()) await file.delete();
        }
        break;
      case ModelKind.ocrDetector:
      case ModelKind.ocrRecognizer:
      case ModelKind.ocrOrientation:
        final pack = await OcrModelPack.load();
        final file = await pack.file(await _ocrEntry(artifact));
        if (await file.exists()) await file.delete();
        break;
      case ModelKind.asr:
      case ModelKind.tts:
        final resource = await _speechResource(artifact);
        final directory = await SpeechResources.modelDirectory(resource);
        if (await directory.exists()) await directory.delete(recursive: true);
        break;
      case ModelKind.vad:
        final resource = await _speechResource(artifact);
        final file = await SpeechResources.installedFile(resource);
        if (await file.exists()) await file.delete();
        break;
      case ModelKind.dictionary:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) {
          final file = await SpeechResources.installedFile(speech);
          if (await file.exists()) await file.delete();
          break;
        }
        final file = await resourceFile(artifact);
        if (await file.exists()) await file.delete();
        break;
      case ModelKind.aiOcr:
      case ModelKind.documentLayout:
      case ModelKind.languageDetection:
      case ModelKind.audioDenoise:
      case ModelKind.punctuation:
      case ModelKind.imageInpainting:
      case ModelKind.font:
      case ModelKind.voice:
        final file = await resourceFile(artifact);
        if (await file.exists()) await file.delete();
        break;
    }
    final staging = await partial(artifact);
    if (await staging.exists()) await staging.delete();
  }

  Future<bool> canRollback(ModelArtifact artifact) async {
    if (artifact.runtime == 'platform') return false;
    switch (artifact.kind) {
      case ModelKind.translation:
        final model = await TranslationModel.load();
        return model.id == artifact.id && await model.hasBackup;
      case ModelKind.ocrDetector:
      case ModelKind.ocrRecognizer:
      case ModelKind.ocrOrientation:
        final pack = await OcrModelPack.load();
        return pack.hasBackup(await _ocrEntry(artifact));
      case ModelKind.asr:
      case ModelKind.vad:
      case ModelKind.tts:
        return SpeechResources.hasBackup(await _speechResource(artifact));
      case ModelKind.dictionary:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) return SpeechResources.hasBackup(speech);
        final destination = await resourceFile(artifact);
        return File('${destination.path}.backup').exists();
      case ModelKind.aiOcr:
      case ModelKind.documentLayout:
      case ModelKind.languageDetection:
      case ModelKind.audioDenoise:
      case ModelKind.punctuation:
      case ModelKind.imageInpainting:
      case ModelKind.font:
      case ModelKind.voice:
        final destination = await resourceFile(artifact);
        return File('${destination.path}.backup').exists();
    }
  }

  Future<void> rollback(ModelArtifact artifact) async {
    switch (artifact.kind) {
      case ModelKind.translation:
        final model = await TranslationModel.load();
        if (model.id != artifact.id) {
          throw FormatException('${artifact.id} 尚未接入文本翻译运行时。');
        }
        await model.rollbackStagedModel();
        return;
      case ModelKind.ocrDetector:
      case ModelKind.ocrRecognizer:
      case ModelKind.ocrOrientation:
        final pack = await OcrModelPack.load();
        await pack.rollback(await _ocrEntry(artifact));
        return;
      case ModelKind.asr:
      case ModelKind.vad:
      case ModelKind.tts:
        await SpeechResources.rollback(await _speechResource(artifact));
        return;
      case ModelKind.dictionary:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) {
          await SpeechResources.rollback(speech);
          return;
        }
        final destination = await resourceFile(artifact);
        final backup = File('${destination.path}.backup');
        if (!await backup.exists()) {
          throw const FileSystemException('没有可回滚的旧版模型。');
        }
        if (await destination.exists()) await destination.delete();
        await backup.rename(destination.path);
        return;
      case ModelKind.aiOcr:
      case ModelKind.documentLayout:
      case ModelKind.languageDetection:
      case ModelKind.audioDenoise:
      case ModelKind.punctuation:
      case ModelKind.imageInpainting:
      case ModelKind.font:
      case ModelKind.voice:
        final destination = await resourceFile(artifact);
        final backup = File('${destination.path}.backup');
        if (!await backup.exists()) {
          throw const FileSystemException('没有可回滚的旧版模型。');
        }
        if (await destination.exists()) await destination.delete();
        await backup.rename(destination.path);
        return;
    }
  }

  Future<OcrModelFile> _ocrEntry(ModelArtifact artifact) async {
    final pack = await OcrModelPack.load();
    for (final file in pack.files) {
      if (file.id == artifact.id) return file;
    }
    throw FormatException('${artifact.id} 尚未接入极速 OCR 运行时。');
  }

  Future<SpeechResource> _speechResource(ModelArtifact artifact) async {
    final resource = await _optionalSpeechResource(artifact);
    if (resource != null) return resource;
    throw FormatException('${artifact.id} 尚未接入语音运行时。');
  }

  Future<SpeechResource?> _optionalSpeechResource(
    ModelArtifact artifact,
  ) async {
    final resources = await SpeechResources.load();
    for (final resource in resources.resources) {
      if (resource.id == artifact.id) return resource;
    }
    return null;
  }

  Future<void> _replaceGenericFile(
    ModelArtifact artifact,
    File staged,
    File destination,
  ) async {
    if (await staged.length() != artifact.sizeBytes ||
        (await sha256.bind(staged.openRead()).first).toString() !=
            artifact.sha256.toLowerCase()) {
      throw const FormatException('资源大小或 SHA-256 与目录不一致。');
    }
    await destination.parent.create(recursive: true);
    final backup = File('${destination.path}.backup');
    if (await backup.exists()) await backup.delete();
    if (await destination.exists()) await destination.rename(backup.path);
    try {
      await staged.rename(destination.path);
    } catch (_) {
      if (await destination.exists()) await destination.delete();
      if (await backup.exists()) await backup.rename(destination.path);
      rethrow;
    }
  }

  Future<File> resourceFile(ModelArtifact artifact) async {
    final support = await getApplicationSupportDirectory();
    final name = artifact.downloadUrl.pathSegments.isEmpty
        ? artifact.id
        : artifact.downloadUrl.pathSegments.last;
    return File(
      '${support.path}/models/${_safeName(artifact.id)}/'
      '${_safeName(artifact.version)}/${_safeName(name)}',
    );
  }

  String _safeName(String value) {
    final name = value.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    if (name.isEmpty || name == '.' || name == '..' || name.endsWith('.')) {
      throw const FormatException('模型目录包含无效的文件名。');
    }
    return name;
  }
}
