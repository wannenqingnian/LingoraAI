import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'package:model_registry/model_registry.dart';

/// Resolves signed catalog entries to the installers and files used by the
/// feature pages, so a shared artifact is never downloaded twice.
final class CatalogArtifactInstaller {
  const CatalogArtifactInstaller();

  Future<bool> isInstalled(ModelArtifact artifact) async {
    if (artifact.runtime == 'platform') return true;
    switch (artifact.kind) {
      case ModelKind.translation:
        final model = await TranslationModel.load();
        if (model.id == artifact.id) {
          final file = await model.file;
          return await file.exists() && await file.length() == artifact.sizeBytes;
        }
        return _isGenericInstalled(artifact);
      case ModelKind.ocrDetector:
      case ModelKind.ocrRecognizer:
      case ModelKind.ocrOrientation:
        final entry = await _ocrEntry(artifact);
        final file = await (await OcrModelPack.load()).file(entry);
        return await file.exists() && await file.length() == artifact.sizeBytes;
      case ModelKind.asr:
      case ModelKind.vad:
      case ModelKind.tts:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) return SpeechResources.isInstalled(speech);
        return _isGenericInstalled(artifact);
      case ModelKind.dictionary:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) return SpeechResources.isInstalled(speech);
        return _isGenericInstalled(artifact);
      case ModelKind.aiOcr:
      case ModelKind.documentLayout:
      case ModelKind.languageDetection:
      case ModelKind.audioDenoise:
      case ModelKind.punctuation:
      case ModelKind.imageInpainting:
      case ModelKind.font:
      case ModelKind.voice:
        return _isGenericInstalled(artifact);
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
        if (model.id == artifact.id) {
          await model.installStagedModel(staged);
          return;
        }
        await _installGenericOrArchive(artifact, staged);
        return;
      case ModelKind.ocrDetector:
      case ModelKind.ocrRecognizer:
      case ModelKind.ocrOrientation:
        final pack = await OcrModelPack.load();
        await pack.install(await _ocrEntry(artifact), staged);
        return;
      case ModelKind.asr:
      case ModelKind.vad:
      case ModelKind.tts:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) {
          await SpeechResources.installDownload(speech, staged);
          return;
        }
        await _installGenericOrArchive(artifact, staged);
        return;
      case ModelKind.dictionary:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) {
          await SpeechResources.installDownload(speech, staged);
          return;
        }
        await _installGenericOrArchive(artifact, staged);
        return;
      case ModelKind.aiOcr:
      case ModelKind.documentLayout:
      case ModelKind.languageDetection:
      case ModelKind.audioDenoise:
      case ModelKind.punctuation:
      case ModelKind.imageInpainting:
      case ModelKind.font:
      case ModelKind.voice:
        await _installGenericOrArchive(artifact, staged);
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
        } else {
          await _removeGeneric(artifact);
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
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) {
          final directory = await SpeechResources.modelDirectory(speech);
          if (await directory.exists()) await directory.delete(recursive: true);
        } else {
          await _removeGeneric(artifact);
        }
        break;
      case ModelKind.vad:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) {
          final file = await SpeechResources.installedFile(speech);
          if (await file.exists()) await file.delete();
        } else {
          await _removeGeneric(artifact);
        }
        break;
      case ModelKind.dictionary:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) {
          final file = await SpeechResources.installedFile(speech);
          if (await file.exists()) await file.delete();
          break;
        }
        await _removeGeneric(artifact);
        break;
      case ModelKind.aiOcr:
      case ModelKind.documentLayout:
      case ModelKind.languageDetection:
      case ModelKind.audioDenoise:
      case ModelKind.punctuation:
      case ModelKind.imageInpainting:
      case ModelKind.font:
      case ModelKind.voice:
        await _removeGeneric(artifact);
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
        if (model.id == artifact.id) return model.hasBackup;
        return _canRollbackGeneric(artifact);
      case ModelKind.ocrDetector:
      case ModelKind.ocrRecognizer:
      case ModelKind.ocrOrientation:
        final pack = await OcrModelPack.load();
        return pack.hasBackup(await _ocrEntry(artifact));
      case ModelKind.asr:
      case ModelKind.vad:
      case ModelKind.tts:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) return SpeechResources.hasBackup(speech);
        return _canRollbackGeneric(artifact);
      case ModelKind.dictionary:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) return SpeechResources.hasBackup(speech);
        return _canRollbackGeneric(artifact);
      case ModelKind.aiOcr:
      case ModelKind.documentLayout:
      case ModelKind.languageDetection:
      case ModelKind.audioDenoise:
      case ModelKind.punctuation:
      case ModelKind.imageInpainting:
      case ModelKind.font:
      case ModelKind.voice:
        return _canRollbackGeneric(artifact);
    }
  }

  Future<void> rollback(ModelArtifact artifact) async {
    switch (artifact.kind) {
      case ModelKind.translation:
        final model = await TranslationModel.load();
        if (model.id == artifact.id) {
          await model.rollbackStagedModel();
          return;
        }
        await _rollbackGeneric(artifact);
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
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) {
          await SpeechResources.rollback(speech);
          return;
        }
        await _rollbackGeneric(artifact);
        return;
      case ModelKind.dictionary:
        final speech = await _optionalSpeechResource(artifact);
        if (speech != null) {
          await SpeechResources.rollback(speech);
          return;
        }
        await _rollbackGeneric(artifact);
        return;
      case ModelKind.aiOcr:
      case ModelKind.documentLayout:
      case ModelKind.languageDetection:
      case ModelKind.audioDenoise:
      case ModelKind.punctuation:
      case ModelKind.imageInpainting:
      case ModelKind.font:
      case ModelKind.voice:
        await _rollbackGeneric(artifact);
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

  Future<SpeechResource?> _optionalSpeechResource(
    ModelArtifact artifact,
  ) async {
    final resources = await SpeechResources.load();
    for (final resource in resources.resources) {
      if (resource.id == artifact.id) return resource;
    }
    return null;
  }

  bool _isArchive(ModelArtifact artifact) {
    final lower = artifact.downloadUrl.path.toLowerCase();
    return lower.endsWith('.tar.bz2') ||
        lower.endsWith('.tar.gz') ||
        lower.endsWith('.tgz') ||
        lower.endsWith('.zip');
  }

  Future<Directory> resourceDirectory(ModelArtifact artifact) async {
    final support = await getApplicationSupportDirectory();
    return Directory(
      '${support.path}/models/${_safeName(artifact.id)}/'
      '${_safeName(artifact.version)}',
    );
  }

  Future<bool> _isGenericInstalled(ModelArtifact artifact) async {
    if (_isArchive(artifact)) {
      final dir = await resourceDirectory(artifact);
      final marker = File('${dir.path}/.installed.sha256');
      if (!await marker.exists()) return false;
      final stored = (await marker.readAsString()).trim().toLowerCase();
      return stored == artifact.sha256.toLowerCase();
    }
    final file = await resourceFile(artifact);
    return await file.exists() && await file.length() == artifact.sizeBytes;
  }

  Future<void> _installGenericOrArchive(
    ModelArtifact artifact,
    File staged,
  ) async {
    if (await staged.length() != artifact.sizeBytes ||
        (await sha256.bind(staged.openRead()).first).toString() !=
            artifact.sha256.toLowerCase()) {
      throw const FormatException('资源大小或 SHA-256 与目录不一致。');
    }
    if (!_isArchive(artifact)) {
      final destination = await resourceFile(artifact);
      await _replaceGenericFile(staged, destination);
      return;
    }
    final destination = await resourceDirectory(artifact);
    await destination.parent.create(recursive: true);
    final extraction = await destination.parent.createTemp(
      '.${_safeName(artifact.id)}-extract-',
    );
    final backup = Directory('${destination.path}.backup');
    try {
      final archivePath = staged.path;
      final extractionPath = extraction.path;
      final maximumBytes = (artifact.sizeBytes * 8).clamp(64 * 1024 * 1024, 1 << 34);
      await Isolate.run(
        () => extractFileToDisk(
          archivePath,
          extractionPath,
          throwOnError: true,
          maxSize: maximumBytes,
          bufferSize: 256 * 1024,
        ),
      );
      final entries = await extraction
          .list(recursive: true, followLinks: false)
          .toList();
      if (entries.any((entry) => entry is Link)) {
        throw const FormatException('模型归档包含不允许的符号链接。');
      }
      if (!entries.any((entry) => entry is File)) {
        throw const FormatException('模型归档为空。');
      }
      await File(
        '${extraction.path}/.installed.sha256',
      ).writeAsString('${artifact.sha256.toLowerCase()}\n', flush: true);
      if (await backup.exists()) await backup.delete(recursive: true);
      if (await destination.exists()) await destination.rename(backup.path);
      try {
        await extraction.rename(destination.path);
      } catch (_) {
        if (await destination.exists()) {
          await destination.delete(recursive: true);
        }
        if (await backup.exists()) await backup.rename(destination.path);
        rethrow;
      }
    } finally {
      if (await extraction.exists()) await extraction.delete(recursive: true);
      if (await staged.exists()) await staged.delete();
    }
  }

  Future<void> _removeGeneric(ModelArtifact artifact) async {
    if (_isArchive(artifact)) {
      final dir = await resourceDirectory(artifact);
      if (await dir.exists()) await dir.delete(recursive: true);
      return;
    }
    final file = await resourceFile(artifact);
    if (await file.exists()) await file.delete();
  }

  Future<bool> _canRollbackGeneric(ModelArtifact artifact) async {
    if (_isArchive(artifact)) {
      final dir = await resourceDirectory(artifact);
      return Directory('${dir.path}.backup').exists();
    }
    final destination = await resourceFile(artifact);
    return File('${destination.path}.backup').exists();
  }

  Future<void> _rollbackGeneric(ModelArtifact artifact) async {
    if (_isArchive(artifact)) {
      final destination = await resourceDirectory(artifact);
      final backup = Directory('${destination.path}.backup');
      if (!await backup.exists()) {
        throw const FileSystemException('没有可回滚的旧版模型。');
      }
      if (await destination.exists()) {
        await destination.delete(recursive: true);
      }
      await backup.rename(destination.path);
      return;
    }
    final destination = await resourceFile(artifact);
    final backup = File('${destination.path}.backup');
    if (!await backup.exists()) {
      throw const FileSystemException('没有可回滚的旧版模型。');
    }
    if (await destination.exists()) await destination.delete();
    await backup.rename(destination.path);
  }

  Future<void> _replaceGenericFile(
    File staged,
    File destination,
  ) async {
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
