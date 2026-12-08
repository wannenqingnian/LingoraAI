import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

enum SpeechResourceType { asr, vad, tts, lexicon }

final class SpeechVoice {
  const SpeechVoice({
    required this.id,
    required this.name,
    required this.gender,
    required this.speakerId,
  });

  final String id;
  final String name;
  final String gender;
  final int speakerId;

  factory SpeechVoice.fromJson(Map<String, dynamic> json) => SpeechVoice(
    id: json['id'] as String,
    name: json['name'] as String,
    gender: json['gender'] as String? ?? 'unspecified',
    speakerId: json['speakerId'] as int? ?? 0,
  );
}

final class InstalledTts {
  const InstalledTts({
    required this.resource,
    required this.model,
    required this.speakerId,
    required this.voice,
    this.tokens,
    this.lexicon,
    this.dataDir,
    this.ruleFsts,
  });

  final SpeechResource resource;
  final File model;
  final File? tokens;
  final File? lexicon;
  final Directory? dataDir;
  final int speakerId;
  final SpeechVoice voice;
  final String? ruleFsts;
}

class SpeechResource {
  const SpeechResource({
    required this.id,
    required this.name,
    required this.type,
    required this.publisher,
    required this.engine,
    required this.license,
    required this.source,
    required this.sizeBytes,
    required this.languages,
    required this.verified,
    this.downloadUrl,
    this.archive,
    this.file,
    this.sha256 = '',
    this.speakerId = 0,
    this.voices = const [],
    this.ruleFsts = const [],
    this.lexiconResourceId,
    this.ttsFiles = const [],
    this.streaming = false,
    this.description,
    this.asrFiles = const ['model.int8.onnx', 'tokens.txt'],
  });

  final String id;
  final String name;
  final SpeechResourceType type;
  final String publisher;
  final String engine;
  final String license;
  final String source;
  final int sizeBytes;
  final List<String> languages;
  final bool verified;
  final String? downloadUrl;
  final String? archive;
  final String? file;
  final String sha256;
  final int speakerId;
  final List<SpeechVoice> voices;
  final List<String> ruleFsts;
  final String? lexiconResourceId;
  final List<String> ttsFiles;
  final bool streaming;
  final String? description;
  final List<String> asrFiles;

  static SpeechResource fromJson(Map<String, dynamic> json) => SpeechResource(
    id: json['id'] as String,
    name: json['name'] as String,
    type: SpeechResourceType.values.byName(json['type'] as String),
    publisher: json['publisher'] as String,
    engine: json['engine'] as String,
    license: json['license'] as String,
    source: json['source'] as String,
    sizeBytes: json['sizeBytes'] as int,
    languages: (json['languages'] as List).cast<String>(),
    verified: json['verified'] as bool,
    downloadUrl: json['downloadUrl'] as String?,
    archive: json['archive'] as String?,
    file: json['file'] as String?,
    sha256: json['sha256'] as String? ?? '',
    speakerId: json['speakerId'] as int? ?? 0,
    voices: [
      for (final voice in (json['voices'] as List? ?? const []))
        SpeechVoice.fromJson((voice as Map).cast()),
    ],
    ruleFsts: (json['ruleFsts'] as List? ?? const []).cast<String>(),
    lexiconResourceId: json['lexiconResourceId'] as String?,
    ttsFiles: (json['ttsFiles'] as List?)?.cast<String>() ?? const [],
    streaming: json['streaming'] as bool? ?? false,
    description: json['description'] as String?,
    asrFiles:
        (json['asrFiles'] as List?)?.cast<String>() ??
        const ['model.int8.onnx', 'tokens.txt'],
  );
}

class SpeechResources {
  const SpeechResources(this.resources);

  final List<SpeechResource> resources;

  static Future<SpeechResources> load() async {
    final data =
        jsonDecode(await rootBundle.loadString('assets/speech_resources.json'))
            as Map<String, dynamic>;
    return SpeechResources([
      for (final resource in data['resources'] as List)
        SpeechResource.fromJson((resource as Map).cast()),
    ]);
  }

  SpeechResource? byType(SpeechResourceType type, {bool streaming = false}) {
    for (final resource in resources) {
      if (resource.type == type && resource.streaming == streaming) {
        return resource;
      }
    }
    return null;
  }

  Future<List<InstalledTts>> installedTts() => _collectInstalledTts();

  Future<List<InstalledTts>> installedTtsForLanguage(
    String language, {
    String? voice,
  }) => _collectInstalledTts(language: language, voice: voice);

  Future<List<InstalledTts>> _collectInstalledTts({
    String? language,
    String? voice,
  }) async {
    final installed = <InstalledTts>[];
    for (final resource in resources) {
      if (resource.type != SpeechResourceType.tts ||
          resource.engine != 'sherpa-onnx' ||
          (language != null && !resource.languages.contains(language)) ||
          !await isInstalled(resource)) {
        continue;
      }
      final directory = await modelDirectory(resource);
      final resourceVoices = resource.voices.isEmpty
          ? [
              SpeechVoice(
                id: resource.id,
                name: resource.name,
                gender: 'unspecified',
                speakerId: resource.speakerId,
              ),
            ]
          : resource.voices;
      if (resource.ttsFiles.isNotEmpty) {
        for (final resourceVoice in resourceVoices) {
          installed.add(
            InstalledTts(
              resource: resource,
              model: File('${directory.path}/${resource.ttsFiles.first}'),
              speakerId: resourceVoice.speakerId,
              voice: resourceVoice,
            ),
          );
        }
        continue;
      }
      final files =
          (await directory.list(recursive: true, followLinks: false).toList())
              .whereType<File>()
              .toList();
      final models =
          files
              .where((file) => file.path.toLowerCase().endsWith('.onnx'))
              .toList()
            ..sort((left, right) => right.path.compareTo(left.path));
      for (final model in models) {
        final tokens = File('${model.parent.path}/tokens.txt');
        if (!await tokens.exists()) continue;
        final lexicons = files
            .where(
              (file) =>
                  file.parent.path == model.parent.path &&
                  file.uri.pathSegments.last.toLowerCase().startsWith(
                    'lexicon',
                  ) &&
                  file.path.toLowerCase().endsWith('.txt'),
            )
            .toList();
        final linkedLexicon = await _linkedLexicon(resource);
        if (linkedLexicon != null) lexicons.add(linkedLexicon);
        final data = Directory('${model.parent.path}/espeak-ng-data');
        final rules =
            files
                .where(
                  (file) =>
                      file.parent.path == model.parent.path &&
                      file.path.toLowerCase().endsWith('.fst'),
                )
                .map((file) => file.path)
                .toList()
              ..sort();
        for (final resourceVoice in resourceVoices) {
          installed.add(
            InstalledTts(
              resource: resource,
              model: model,
              tokens: tokens,
              lexicon: lexicons.isEmpty ? null : lexicons.first,
              dataDir: await data.exists() ? data : null,
              speakerId: resourceVoice.speakerId,
              voice: resourceVoice,
              ruleFsts: rules.isEmpty ? null : rules.join(','),
            ),
          );
        }
        break;
      }
    }
    if (voice != null && voice.isNotEmpty && voice != 'default') {
      if (installed.isEmpty) return installed;
      final selected = installed.firstWhere(
        (item) => item.voice.id == voice,
        orElse: () => installed.first,
      );
      return [selected];
    }
    return installed;
  }

  static Future<File?> _linkedLexicon(SpeechResource resource) async {
    final id = resource.lexiconResourceId;
    if (id == null) return null;
    final loaded = await load();
    for (final candidate in loaded.resources) {
      if (candidate.id != id) continue;
      final file = await installedFile(candidate);
      return await file.exists() && await file.length() > 0 ? file : null;
    }
    return null;
  }

  static Future<Directory> directory() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/speech');
  }

  static Future<File> installedFile(SpeechResource resource) async =>
      File('${(await directory()).path}/${resource.file ?? resource.id}');

  static Future<Directory> modelDirectory(SpeechResource resource) async =>
      Directory('${(await directory()).path}/${resource.id}');

  static Future<File> senseVoiceModel(SpeechResource resource) async =>
      File('${(await modelDirectory(resource)).path}/model.int8.onnx');

  static Future<File> senseVoiceTokens(SpeechResource resource) async =>
      File('${(await modelDirectory(resource)).path}/tokens.txt');

  static Future<bool> isInstalled(SpeechResource resource) async {
    if (resource.type == SpeechResourceType.asr) {
      final model = await modelDirectory(resource);
      for (final name in resource.asrFiles) {
        final file = File('${model.path}/$name');
        if (!await file.exists() || await file.length() == 0) return false;
      }
      return resource.asrFiles.isNotEmpty;
    }
    if (resource.type == SpeechResourceType.tts) {
      final directory = await modelDirectory(resource);
      if (resource.ttsFiles.isNotEmpty) {
        return _hasTtsFiles(directory, resource.ttsFiles);
      }
      if (!await directory.exists()) return false;
      final files =
          (await directory.list(recursive: true, followLinks: false).toList())
              .whereType<File>()
              .toList();
      if (!files.any((file) => file.path.toLowerCase().endsWith('.onnx')) ||
          !files.any((file) => file.uri.pathSegments.last == 'tokens.txt')) {
        return false;
      }
      return resource.lexiconResourceId == null ||
          await _linkedLexicon(resource) != null;
    }
    final file = await installedFile(resource);
    return await file.exists() &&
        await file.length() > 0 &&
        (resource.sizeBytes == 0 || await file.length() == resource.sizeBytes);
  }

  static Future<void> installDownload(
    SpeechResource resource,
    File staged,
  ) async {
    if (!await staged.exists() || await staged.length() != resource.sizeBytes) {
      throw const FormatException('语音资源大小与清单不一致。');
    }
    final digest = await sha256.bind(staged.openRead()).first;
    if (digest.toString() != resource.sha256) {
      throw const FormatException('语音资源 SHA-256 校验失败。');
    }
    if (resource.type == SpeechResourceType.asr) {
      await _installAsrArchive(resource, staged);
      return;
    }
    if (resource.type == SpeechResourceType.vad ||
        resource.type == SpeechResourceType.lexicon) {
      final destination = await installedFile(resource);
      await _replaceFile(staged, destination);
      return;
    }
    if (resource.type == SpeechResourceType.tts) {
      await _installTtsArchive(resource, staged);
      return;
    }
    throw const FormatException('该语音资源不支持直接下载安装。');
  }

  static Future<void> _installAsrArchive(
    SpeechResource resource,
    File staged,
  ) async {
    final parent = await directory();
    await parent.create(recursive: true);
    final extraction = await parent.createTemp('.${resource.id}-extract-');
    final destination = await modelDirectory(resource);
    final backup = Directory(
      '${destination.path}.backup-${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      final archivePath = staged.path;
      final extractionPath = extraction.path;
      final maximumBytes = resource.sizeBytes * 8;
      await Isolate.run(
        () => extractFileToDisk(
          archivePath,
          extractionPath,
          throwOnError: true,
          maxSize: maximumBytes,
          bufferSize: 256 * 1024,
        ),
      );
      final files = await extraction
          .list(recursive: true, followLinks: false)
          .toList();
      if (files.any((entry) => entry is Link)) {
        throw const FormatException('ASR 归档包含不允许的符号链接。');
      }
      final names = resource.asrFiles.toSet();
      if (names.isEmpty ||
          names.length != resource.asrFiles.length ||
          names.any(
            (name) => !RegExp(r'^[a-zA-Z0-9_-][a-zA-Z0-9_.-]*$').hasMatch(name),
          )) {
        throw const FormatException('ASR 归档文件配置无效。');
      }
      final directories = <String, Map<String, File>>{};
      for (final entry in files.whereType<File>()) {
        final name = entry.uri.pathSegments.last;
        if (names.contains(name)) {
          (directories[entry.parent.path] ??= {})[name] = entry;
        }
      }
      final matches = directories.values
          .where((files) => files.length == names.length)
          .toList();
      if (matches.length != 1) {
        throw FormatException('ASR 归档需要一组完整模型文件：${names.join(', ')}。');
      }
      final stagedDirectory = await extraction.createTemp('.validated-');
      for (final entry in matches.single.entries) {
        if (await entry.value.length() == 0) {
          throw FormatException('ASR 归档文件为空：${entry.key}。');
        }
        await entry.value.rename('${stagedDirectory.path}/${entry.key}');
      }
      if (await destination.exists()) await destination.rename(backup.path);
      try {
        await stagedDirectory.rename(destination.path);
      } catch (_) {
        if (await backup.exists()) await backup.rename(destination.path);
        rethrow;
      }
    } finally {
      if (await extraction.exists()) await extraction.delete(recursive: true);
      if (await staged.exists()) await staged.delete();
    }
  }

  static Future<void> _installTtsArchive(
    SpeechResource resource,
    File staged,
  ) async {
    final parent = await directory();
    await parent.create(recursive: true);
    final extraction = await parent.createTemp('.${resource.id}-extract-');
    final staging = await parent.createTemp('.${resource.id}-install-');
    final destination = await modelDirectory(resource);
    final backup = Directory(
      '${destination.path}.backup-${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      final archivePath = staged.path;
      final extractionPath = extraction.path;
      final maximumBytes = resource.sizeBytes * 5;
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
        throw const FormatException('TTS 归档包含不允许的符号链接。');
      }
      final files = entries.whereType<File>().toList();
      Directory? source;
      if (resource.ttsFiles.isNotEmpty) {
        for (final file in files) {
          if (file.uri.pathSegments.last == resource.ttsFiles.first &&
              await _hasTtsFiles(file.parent, resource.ttsFiles)) {
            source = file.parent;
            break;
          }
        }
      } else {
        for (final model in files.where(
          (file) => file.path.toLowerCase().endsWith('.onnx'),
        )) {
          final tokens = File('${model.parent.path}/tokens.txt');
          if (await tokens.exists()) {
            source = model.parent;
            break;
          }
        }
      }
      if (source == null) {
        throw const FormatException('TTS 归档缺少完整的模型文件。');
      }
      for (final entry
          in await source.list(recursive: true, followLinks: false).toList()) {
        if (entry is Link) {
          throw const FormatException('TTS 归档包含不允许的符号链接。');
        }
        final relative = entry.path.substring(source.path.length + 1);
        if (relative == 'rule.far') continue;
        final target = '${staging.path}/$relative';
        if (entry is Directory) {
          await Directory(target).create(recursive: true);
        } else if (entry is File) {
          await File(target).parent.create(recursive: true);
          await entry.copy(target);
        }
      }
      if (await backup.exists()) await backup.delete(recursive: true);
      if (await destination.exists()) await destination.rename(backup.path);
      try {
        await staging.rename(destination.path);
      } catch (_) {
        if (await destination.exists()) {
          await destination.delete(recursive: true);
        }
        if (await backup.exists()) await backup.rename(destination.path);
        rethrow;
      }
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
      if (await extraction.exists()) {
        await extraction.delete(recursive: true);
      }
      if (await staged.exists()) await staged.delete();
    }
  }

  static Future<bool> _hasTtsFiles(
    Directory directory,
    List<String> names,
  ) async {
    for (final name in names) {
      final file = File('${directory.path}/$name');
      if (!await file.exists() || await file.length() == 0) return false;
    }
    return true;
  }

  static Future<void> _replaceFile(File staged, File destination) async {
    await destination.parent.create(recursive: true);
    final backup = File('${destination.path}.backup');
    if (await backup.exists()) await backup.delete();
    if (await destination.exists()) await destination.rename(backup.path);
    try {
      if (staged.parent.path == destination.parent.path) {
        await staged.rename(destination.path);
      } else {
        await staged.copy(destination.path);
        await staged.delete();
      }
    } catch (_) {
      if (await backup.exists()) {
        if (await destination.exists()) await destination.delete();
        await backup.rename(destination.path);
      }
      rethrow;
    }
  }

  static Future<bool> hasBackup(SpeechResource resource) async {
    if (resource.type == SpeechResourceType.asr ||
        resource.type == SpeechResourceType.tts) {
      final directory = await modelDirectory(resource);
      return directory.parent
          .list(followLinks: false)
          .any((entry) => entry.path.startsWith('${directory.path}.backup-'));
    }
    final file = await installedFile(resource);
    return File('${file.path}.backup').exists();
  }

  static Future<void> rollback(SpeechResource resource) async {
    if (resource.type == SpeechResourceType.asr ||
        resource.type == SpeechResourceType.tts) {
      final destination = await modelDirectory(resource);
      final candidates = await destination.parent
          .list(followLinks: false)
          .where(
            (entry) => entry.path.startsWith('${destination.path}.backup-'),
          )
          .cast<Directory>()
          .toList();
      if (candidates.isEmpty) {
        throw const FileSystemException('没有可回滚的旧版 ASR 模型。');
      }
      candidates.sort((left, right) => right.path.compareTo(left.path));
      if (await destination.exists()) {
        await destination.delete(recursive: true);
      }
      await candidates.first.rename(destination.path);
      return;
    }
    final destination = await installedFile(resource);
    final backup = File('${destination.path}.backup');
    if (!await backup.exists()) {
      throw const FileSystemException('没有可回滚的旧版语音资源。');
    }
    if (await destination.exists()) await destination.delete();
    await backup.rename(destination.path);
  }
}
