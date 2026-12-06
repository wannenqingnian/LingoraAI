import 'dart:convert';
import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:model_registry/model_registry.dart';

class EngineDescriptor {
  const EngineDescriptor({
    required this.id,
    required this.name,
    required this.version,
    required this.commit,
    required this.license,
    required this.project,
    required this.platforms,
    required this.updateApi,
    required this.active,
  });

  final String id;
  final String name;
  final String version;
  final String commit;
  final String license;
  final Uri project;
  final Set<String> platforms;
  final Uri? updateApi;
  final bool active;

  String get shortCommit =>
      commit.length > 12 ? commit.substring(0, 12) : commit;

  bool supports(String platform) => platforms.contains(platform);
}

class EngineRelease {
  const EngineRelease({
    required this.tag,
    required this.url,
    required this.publishedAt,
    required this.notes,
  });

  final String tag;
  final Uri url;
  final DateTime publishedAt;
  final String notes;
}

final class EngineManager {
  const EngineManager();

  static final engines = [
    EngineDescriptor(
      id: 'llama.cpp',
      name: 'llama.cpp / GGML',
      version: 'v1.1.0',
      commit: '171527522610996f5f0acf12334e185156ca8f44',
      license: 'MIT',
      project: Uri.parse('https://github.com/ggml-org/llama.cpp'),
      platforms: {'android', 'ios', 'ohos'},
      updateApi: Uri.parse(
        'https://api.github.com/repos/ggml-org/llama.cpp/releases/latest',
      ),
      active: true,
    ),
    EngineDescriptor(
      id: 'onnxruntime',
      name: 'ONNX Runtime',
      version: '1.28.2',
      commit: 'release-1.28.2',
      license: 'MIT',
      project: Uri.parse('https://github.com/microsoft/onnxruntime'),
      platforms: {'android', 'ios', 'ohos'},
      updateApi: Uri.parse(
        'https://api.github.com/repos/microsoft/onnxruntime/releases/latest',
      ),
      active: true,
    ),
    EngineDescriptor(
      id: 'sherpa-onnx',
      name: 'sherpa-onnx',
      version: '2.0.3',
      commit: 'v2.0.3',
      license: 'Apache-2.0',
      project: Uri.parse('https://github.com/k2-fsa/sherpa-onnx'),
      platforms: {'android', 'ios', 'ohos'},
      updateApi: Uri.parse(
        'https://api.github.com/repos/k2-fsa/sherpa-onnx/releases/latest',
      ),
      active: true,
    ),
    EngineDescriptor(
      id: 'flutter',
      name: 'Flutter',
      version: '3.47.6',
      commit: '5fc346839b5d0eef006ed8404392afb4dfae428d',
      license: 'BSD-3-Clause',
      project: Uri.parse('https://github.com/flutter/flutter'),
      platforms: {'android', 'ios'},
      updateApi: Uri.parse(
        'https://api.github.com/repos/flutter/flutter/releases/latest',
      ),
      active: true,
    ),
  ];

  Future<EngineRelease> checkUpdate(EngineDescriptor engine) async {
    NetworkPolicy.requireNetwork('推理引擎上游更新检查');
    final api = engine.updateApi;
    if (api == null || api.scheme != 'https' || api.host != 'api.github.com') {
      throw const FormatException('引擎更新接口未配置为可信 HTTPS 地址。');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..autoUncompress = true;
    try {
      final request = await client
          .getUrl(api)
          .timeout(const Duration(seconds: 20));
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..set(HttpHeaders.userAgentHeader, 'Lingora-AI-Engine-Manager');
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('上游引擎接口返回 HTTP ${response.statusCode}。');
      }
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 20));
      if (utf8.encode(body).length > 1024 * 1024) {
        throw const FormatException('上游引擎响应超过大小限制。');
      }
      final document = jsonDecode(body);
      if (document is! Map) throw const FormatException('上游引擎响应格式无效。');
      final tag = document['tag_name'];
      final url = document['html_url'];
      final published = document['published_at'];
      if (tag is! String || url is! String || published is! String) {
        throw const FormatException('上游引擎响应缺少版本字段。');
      }
      return EngineRelease(
        tag: tag,
        url: Uri.parse(url),
        publishedAt: DateTime.parse(published),
        notes: (document['body'] as String? ?? '').trim(),
      );
    } finally {
      client.close(force: true);
    }
  }

  List<ModelArtifact> incompatibleModels(
    ModelCatalogPayload catalog,
    EngineDescriptor engine,
  ) {
    return catalog.models.where((model) {
      final required = model.minimumEngineVersion.toLowerCase();
      final id = engine.id.toLowerCase();
      return required.contains(id) && !_atLeast(engine.version, required);
    }).toList();
  }

  bool _atLeast(String current, String requirement) {
    final currentMatch = _versionPattern.firstMatch(current);
    final requiredMatch = _versionPattern.firstMatch(requirement);
    if (currentMatch == null || requiredMatch == null) return true;
    final currentParts = [
      for (final part in currentMatch.group(1)!.split('.'))
        int.tryParse(part) ?? 0,
    ];
    final requiredParts = [
      for (final part in requiredMatch.group(1)!.split('.'))
        int.tryParse(part) ?? 0,
    ];
    final length = currentParts.length > requiredParts.length
        ? currentParts.length
        : requiredParts.length;
    for (var index = 0; index < length; index++) {
      final left = index < currentParts.length ? currentParts[index] : 0;
      final right = index < requiredParts.length ? requiredParts[index] : 0;
      if (left != right) return left > right;
    }
    return true;
  }

  static final _versionPattern = RegExp(r'(\d+(?:\.\d+){1,3})');
}
