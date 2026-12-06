import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class OcrModelFile {
  const OcrModelFile({
    required this.id,
    required this.name,
    required this.role,
    required this.version,
    required this.fileName,
    required this.source,
    required this.sizeBytes,
    required this.sha256,
  });

  final String id;
  final String name;
  final String role;
  final String version;
  final String fileName;
  final Uri source;
  final int sizeBytes;
  final String sha256;

  static OcrModelFile fromJson(Map<String, dynamic> json) => OcrModelFile(
    id: json['id'] as String,
    name: json['name'] as String,
    role: json['role'] as String,
    version: json['version'] as String,
    fileName: json['fileName'] as String,
    source: Uri.parse(json['source'] as String),
    sizeBytes: json['sizeBytes'] as int,
    sha256: json['sha256'] as String,
  );
}

class OcrModelPack {
  const OcrModelPack({
    required this.family,
    required this.publisher,
    required this.packager,
    required this.engine,
    required this.license,
    required this.project,
    required this.files,
  });

  final String family;
  final String publisher;
  final String packager;
  final String engine;
  final String license;
  final Uri project;
  final List<OcrModelFile> files;

  int get sizeBytes => files.fold(0, (total, file) => total + file.sizeBytes);

  OcrModelFile? role(String role) {
    for (final file in files) {
      if (file.role == role) return file;
    }
    return null;
  }

  static Future<OcrModelPack> load() async {
    final json =
        jsonDecode(await rootBundle.loadString('assets/ocr_resources.json'))
            as Map<String, dynamic>;
    return OcrModelPack(
      family: json['family'] as String,
      publisher: json['publisher'] as String,
      packager: json['packager'] as String,
      engine: json['engine'] as String,
      license: json['license'] as String,
      project: Uri.parse(json['project'] as String),
      files: [
        for (final file in json['files'] as List)
          OcrModelFile.fromJson((file as Map).cast()),
      ],
    );
  }

  static Future<Directory> directory() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/ocr');
  }

  Future<File> file(OcrModelFile model) async =>
      File('${(await directory()).path}/${model.fileName}');

  Future<File> partial(OcrModelFile model) async =>
      File('${(await directory()).path}/downloads/${model.fileName}.part');

  Future<bool> isInstalled() async {
    for (final model in files) {
      final installed = await file(model);
      if (!await installed.exists() ||
          await installed.length() != model.sizeBytes) {
        return false;
      }
    }
    return true;
  }

  Future<void> install(OcrModelFile model, File staged) async {
    if (!await staged.exists() || await staged.length() != model.sizeBytes) {
      throw const FormatException('OCR 模型大小与清单不一致。');
    }
    final digest = await sha256.bind(staged.openRead()).first;
    if (digest.toString() != model.sha256) {
      throw const FormatException('OCR 模型 SHA-256 校验失败。');
    }
    final destination = await file(model);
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

  Future<bool> hasBackup(OcrModelFile model) async {
    final destination = await file(model);
    return File('${destination.path}.backup').exists();
  }

  Future<void> rollback(OcrModelFile model) async {
    final destination = await file(model);
    final backup = File('${destination.path}.backup');
    if (!await backup.exists()) {
      throw const FileSystemException('没有可回滚的旧版 OCR 模型。');
    }
    if (await destination.exists()) await destination.delete();
    await backup.rename(destination.path);
  }
}
