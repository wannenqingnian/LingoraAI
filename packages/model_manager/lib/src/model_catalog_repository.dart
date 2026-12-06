import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'package:app_core/app_core.dart';
import 'package:model_registry/model_registry.dart';

final class ModelCatalogRepository {
  const ModelCatalogRepository();

  static const _maximumCatalogBytes = 8 * 1024 * 1024;

  Future<ModelCatalogPayload> loadBundled() async => _parsePayload(
    await rootBundle.loadString('assets/model_catalog.json'),
    requireVerified: true,
  );

  ModelCatalogPayload withBundledVoices(
    ModelCatalogPayload catalog,
    ModelCatalogPayload bundled,
  ) {
    final ids = catalog.models.map((model) => model.id).toSet();
    final missingVoices = bundled.models.where(
      (model) =>
          model.kind == ModelKind.tts &&
          model.runtime == 'sherpa-onnx' &&
          !ids.contains(model.id),
    );
    if (missingVoices.isEmpty) return catalog;
    return ModelCatalogPayload(
      schemaVersion: catalog.schemaVersion,
      generatedAt: catalog.generatedAt,
      models: List.unmodifiable([...catalog.models, ...missingVoices]),
      bundles: catalog.bundles,
    );
  }

  Future<String> trustedPublicKey() async {
    final data =
        jsonDecode(
              await rootBundle.loadString('assets/catalog_public_key.json'),
            )
            as Map<String, dynamic>;
    if (data['algorithm'] != 'Ed25519') {
      throw const FormatException('模型目录信任根算法不是 Ed25519。');
    }
    return data['publicKey'] as String;
  }

  Future<SignedModelCatalog> verifyRemote(
    String signedCatalog, {
    String? publicKey,
  }) async {
    if (utf8.encode(signedCatalog).length > _maximumCatalogBytes) {
      throw const FormatException('远程模型目录超过大小上限。');
    }
    final envelope = jsonDecode(signedCatalog);
    if (envelope is! Map) throw const FormatException('远程模型目录格式无效。');
    final catalog = SignedModelCatalog.fromJson(envelope.cast());
    await catalog.verify(publicKey ?? await trustedPublicKey());
    _validateVerifiedCatalog(catalog.payload);
    return catalog;
  }

  Future<SignedModelCatalog> fetchAndStage(
    Uri source, {
    String? publicKey,
    HttpClient Function()? createClient,
  }) async {
    NetworkPolicy.requireNetwork('模型目录更新');
    if (source.scheme != 'https' || source.host.isEmpty) {
      throw const FormatException('模型目录仅允许 HTTPS 地址。');
    }
    final client = (createClient ?? HttpClient.new)()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final response = await _request(client, source);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('模型目录服务器返回 HTTP ${response.statusCode}。');
      }
      final encoding = response.headers.value(
        HttpHeaders.contentEncodingHeader,
      );
      if (encoding != null && encoding.toLowerCase() != 'identity') {
        throw const HttpException('模型目录返回了不支持的内容编码。');
      }
      if (response.contentLength > _maximumCatalogBytes) {
        throw const FormatException('远程模型目录超过大小上限。');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        bytes.addAll(chunk);
        if (bytes.length > _maximumCatalogBytes) {
          throw const FormatException('远程模型目录超过大小上限。');
        }
      }
      final catalog = await verifyRemote(
        utf8.decode(bytes),
        publicKey: publicKey?.trim().isNotEmpty == true ? publicKey : null,
      );
      await saveLastGood(catalog);
      return catalog;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> saveLastGood(SignedModelCatalog catalog) =>
      _replaceLastGood(utf8.encode(jsonEncode(_signedJson(catalog))));

  Future<SignedModelCatalog?> loadLastGood({String? publicKey}) async {
    final destination = await _lastGoodFile();
    if (!await destination.exists()) return null;
    try {
      return await verifyRemote(
        await destination.readAsString(),
        publicKey: publicKey,
      );
    } on Object {
      return null;
    }
  }

  Future<SignedModelCatalog?> loadCatalogBackup({String? publicKey}) async {
    final backup = await _catalogBackupFile();
    if (!await backup.exists()) return null;
    try {
      return await verifyRemote(
        await backup.readAsString(),
        publicKey: publicKey,
      );
    } on Object {
      return null;
    }
  }

  Future<bool> canRollbackCatalog({String? publicKey}) async {
    final backup = await _catalogBackupFile();
    if (!await backup.exists()) return false;
    try {
      await verifyRemote(await backup.readAsString(), publicKey: publicKey);
      return true;
    } on Object {
      return false;
    }
  }

  Future<SignedModelCatalog> rollbackCatalog({String? publicKey}) async {
    final destination = await _lastGoodFile();
    final backup = await _catalogBackupFile();
    if (!await backup.exists()) {
      throw const FileSystemException('没有可回滚的旧版模型目录。');
    }
    final previous = await verifyRemote(
      await backup.readAsString(),
      publicKey: publicKey,
    );
    if (!await destination.exists()) {
      await backup.rename(destination.path);
      return previous;
    }
    final swapped = File('${destination.path}.rollback');
    if (await swapped.exists()) await swapped.delete();
    await destination.rename(swapped.path);
    try {
      await backup.rename(destination.path);
      await swapped.rename(backup.path);
      return previous;
    } catch (_) {
      if (await swapped.exists()) {
        if (await destination.exists() && !await backup.exists()) {
          await destination.rename(backup.path);
        }
        await swapped.rename(destination.path);
      } else if (!await destination.exists() && await backup.exists()) {
        await backup.rename(destination.path);
      }
      rethrow;
    }
  }

  ModelCatalogPayload _parsePayload(
    String source, {
    required bool requireVerified,
  }) {
    final json = jsonDecode(source);
    if (json is! Map) throw const FormatException('模型目录格式无效。');
    final payload = ModelCatalogPayload.fromJson(json.cast());
    if (requireVerified) _validateVerifiedCatalog(payload);
    return payload;
  }

  void _validateVerifiedCatalog(ModelCatalogPayload catalog) {
    if (catalog.schemaVersion != 1) {
      throw FormatException('不支持的模型目录版本：${catalog.schemaVersion}。');
    }
    final ids = <String>{};
    for (final model in catalog.models) {
      if (!ids.add(model.id)) throw FormatException('模型 ID 重复：${model.id}。');
      if (model.downloadUrl.scheme != 'https' ||
          model.downloadUrl.host.isEmpty ||
          model.downloadUrl.userInfo.isNotEmpty) {
        throw FormatException('模型 ${model.id} 的下载地址不是可信 HTTPS 地址。');
      }
      for (final mirror in model.mirrorUrls) {
        if (mirror.scheme != 'https' ||
            mirror.host.isEmpty ||
            mirror.userInfo.isNotEmpty) {
          throw FormatException('模型 ${model.id} 的镜像地址不是可信 HTTPS 地址。');
        }
      }
      final validIntegrity = model.runtime == 'platform'
          ? model.kind == ModelKind.tts &&
                model.sizeBytes == 0 &&
                model.sha256 == 'platform-managed'
          : model.sizeBytes > 0 &&
                RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(model.sha256);
      if (model.verification == ModelVerification.verified && !validIntegrity) {
        throw FormatException('已验证模型 ${model.id} 的完整性信息无效。');
      }
    }
    for (final model in catalog.models) {
      catalog.resolveDependencies([model.id]);
      if (model.promptTemplate != null &&
          model.promptTemplate!.length > 16384) {
        throw FormatException('模型 ${model.id} 的提示词模板过长。');
      }
    }
    final bundleIds = <String>{};
    for (final bundle in catalog.bundles) {
      if (!bundleIds.add(bundle.id)) {
        throw FormatException('资源包 ID 重复：${bundle.id}。');
      }
      catalog.resolveDependencies(bundle.modelIds);
    }
  }

  Future<HttpClientResponse> _request(HttpClient client, Uri source) async {
    var uri = source;
    for (var redirects = 0; redirects <= 5; redirects++) {
      if (uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw const FormatException('模型目录重定向不是可信 HTTPS 地址。');
      }
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 20));
      request
        ..followRedirects = false
        ..headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (!const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        return response;
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      await response.listen((_) {}).cancel();
      if (location == null || location.isEmpty) {
        throw const HttpException('模型目录重定向缺少目标地址。');
      }
      uri = uri.resolve(location);
    }
    throw const HttpException('模型目录重定向次数过多。');
  }

  Map<String, Object?> _signedJson(SignedModelCatalog catalog) => {
    'signature': catalog.signature,
    'payload': catalog.payload.toJson(),
  };

  Future<File> _lastGoodFile() async {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/model-catalog.last-good.json');
  }

  Future<File> _catalogBackupFile() async =>
      File('${(await _lastGoodFile()).path}.backup');

  Future<void> _replaceLastGood(List<int> content) async {
    final destination = await _lastGoodFile();
    await destination.parent.create(recursive: true);
    final temporary = File('${destination.path}.part');
    final backup = File('${destination.path}.backup');
    if (await temporary.exists()) await temporary.delete();
    if (!await destination.exists() && await backup.exists()) {
      await backup.rename(destination.path);
    }
    await temporary.writeAsBytes(content, flush: true);
    if (await destination.exists()) {
      if (await backup.exists()) await backup.delete();
      await destination.rename(backup.path);
    }
    try {
      await temporary.rename(destination.path);
    } catch (_) {
      if (await destination.exists()) await destination.delete();
      if (await backup.exists()) await backup.rename(destination.path);
      rethrow;
    }
  }
}
