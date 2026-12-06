import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'cloud_translation_provider.dart';
import 'package:translation_memory/translation_memory.dart';
import 'package:app_core/app_core.dart';

final class CloudTranslationRequest {
  const CloudTranslationRequest({
    required this.text,
    required this.sourceLanguage,
    required this.targetLanguage,
    required this.glossary,
    required this.memories,
    required this.preferences,
  });

  final String text;
  final String sourceLanguage;
  final String targetLanguage;
  final List<GlossaryTerm> glossary;
  final List<({String source, String target})> memories;
  final TranslationPreferences preferences;
}

final class CloudTranslationCancelledException implements Exception {
  const CloudTranslationCancelledException();

  @override
  String toString() => '云端翻译已取消。';
}

final class CloudTranslationClient {
  CloudTranslationClient({
    required String endpoint,
    this.apiKey = '',
    this.provider = '',
    this.model = '',
    HttpClient Function()? createClient,
  }) : endpoint = Uri.parse(endpoint),
       _createClient = createClient ?? HttpClient.new;

  final Uri endpoint;
  final String apiKey;
  final String provider;
  final String model;
  final HttpClient Function() _createClient;
  static const _maximumResponseBytes = 4 * 1024 * 1024;

  Future<String> translate(
    CloudTranslationRequest request, {
    Future<void>? cancelSignal,
  }) async {
    NetworkPolicy.requireNetwork('云端翻译');
    _validateEndpoint();
    if (request.text.trim().isEmpty) {
      throw const FormatException('云端翻译原文为空。');
    }
    if (utf8.encode(request.text).length > 1024 * 1024) {
      throw const FormatException('云端翻译原文超过 1 MiB 限制。');
    }
    final service = CloudTranslationProvider.forEndpoint(endpoint.toString());
    final payload = _prepare(service, request);
    final client = _createClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 20);
    HttpClientRequest? activeRequest;
    var cancelled = false;
    cancelSignal?.then((_) {
      cancelled = true;
      activeRequest?.abort(const CloudTranslationCancelledException());
      client.close(force: true);
    });
    try {
      final http = await client
          .postUrl(payload.url)
          .timeout(const Duration(seconds: 20));
      activeRequest = http;
      if (cancelled) throw const CloudTranslationCancelledException();
      http.followRedirects = false;
      http.headers
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(HttpHeaders.acceptEncodingHeader, 'identity');
      for (final entry in payload.headers.entries) {
        http.headers.set(entry.key, entry.value);
      }
      http.add(utf8.encode(payload.body));
      final response = await http.close().timeout(const Duration(seconds: 30));
      if (cancelled) throw const CloudTranslationCancelledException();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('云端翻译服务返回 HTTP ${response.statusCode}。');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        bytes.addAll(chunk);
        if (bytes.length > _maximumResponseBytes) {
          throw const FormatException('云端翻译响应超过 4 MiB 限制。');
        }
      }
      return _parseTranslation(service, utf8.decode(bytes));
    } finally {
      activeRequest = null;
      client.close(force: true);
    }
  }

  ({Uri url, String body, Map<String, String> headers}) _prepare(
    CloudTranslationProvider service,
    CloudTranslationRequest request,
  ) {
    final key = apiKey.trim();
    if (service != CloudTranslationProvider.custom && key.isEmpty) {
      throw StateError('请在设置中填写 ${service.label} 的 API 密钥。');
    }
    final headers = {
      HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
    };
    var url = endpoint;
    final from = request.sourceLanguage;
    final to = request.targetLanguage;
    final Object body;
    switch (service) {
      case CloudTranslationProvider.custom:
        if (key.isNotEmpty) {
          headers[HttpHeaders.authorizationHeader] = 'Bearer $key';
        }
        body = _payload(request);
      case CloudTranslationProvider.google:
        headers['x-goog-api-key'] = key;
        body = {
          'q': request.text,
          'format': 'text',
          if (from != 'auto') 'source': _chineseCode(from, 'zh-CN', 'zh-TW'),
          'target': _chineseCode(to, 'zh-CN', 'zh-TW'),
        };
      case CloudTranslationProvider.microsoft:
        headers['Ocp-Apim-Subscription-Key'] = key;
        if (provider.trim().isNotEmpty) {
          headers['Ocp-Apim-Subscription-Region'] = provider.trim();
        }
        url = endpoint.replace(
          queryParameters: {
            'api-version': '3.0',
            if (from != 'auto')
              'from': _chineseCode(from, 'zh-Hans', 'zh-Hant'),
            'to': _chineseCode(to, 'zh-Hans', 'zh-Hant'),
          },
        );
        body = [
          {'Text': request.text},
        ];
      case CloudTranslationProvider.baidu:
        final appId = provider.trim();
        if (appId.isEmpty) throw StateError('请在设置中填写百度翻译 APP ID。');
        final salt = Random.secure().nextInt(1 << 32).toString();
        final sign = md5.convert(utf8.encode('$appId${request.text}$salt$key'));
        headers[HttpHeaders.contentTypeHeader] =
            'application/x-www-form-urlencoded';
        return (
          url: endpoint,
          headers: headers,
          body: Uri(
            queryParameters: {
              'q': request.text,
              'from': _baiduCode(from),
              'to': _baiduCode(to),
              'appid': appId,
              'salt': salt,
              'sign': sign.toString(),
            },
          ).query,
        );
      case CloudTranslationProvider.deepLFree:
      case CloudTranslationProvider.deepLPro:
        headers[HttpHeaders.authorizationHeader] = 'DeepL-Auth-Key $key';
        body = {
          'text': [request.text],
          if (from != 'auto')
            'source_lang': _chineseCode(from.toUpperCase(), 'ZH', 'ZH'),
          'target_lang': switch (to) {
            'en' => 'EN-US',
            'pt' => 'PT-BR',
            _ => _chineseCode(to, 'ZH-HANS', 'ZH-HANT').toUpperCase(),
          },
        };
    }
    return (url: url, body: jsonEncode(body), headers: headers);
  }

  static String _chineseCode(
    String code,
    String simplified,
    String traditional,
  ) => switch (code.toLowerCase()) {
    'zh' || 'zh-hans' || 'zh-cn' => simplified,
    'zh-tr' || 'zh-hant' || 'zh-tw' => traditional,
    _ => code,
  };

  static String _baiduCode(String code) =>
      const {
        'zh-TR': 'cht',
        'ja': 'jp',
        'ko': 'kor',
        'fr': 'fra',
        'es': 'spa',
        'ar': 'ara',
        'bg': 'bul',
        'et': 'est',
        'da': 'dan',
        'fi': 'fin',
        'ro': 'rom',
        'sl': 'slo',
        'sv': 'swe',
        'vi': 'vie',
        'he': 'heb',
        'nb': 'nor',
      }[code] ??
      code;

  void _validateEndpoint() {
    if (endpoint.scheme != 'https' ||
        endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty) {
      throw const FormatException('云端翻译地址必须是 HTTPS 地址。');
    }
  }

  Map<String, Object?> _payload(CloudTranslationRequest request) => {
    'text': request.text,
    'source_language': request.sourceLanguage,
    'target_language': request.targetLanguage,
    if (provider.trim().isNotEmpty) 'provider': provider.trim(),
    if (model.trim().isNotEmpty) 'model': model.trim(),
    if (request.glossary.isNotEmpty)
      'glossary': [
        for (final term in request.glossary)
          {'source': term.source, 'target': term.target},
      ],
    if (request.memories.isNotEmpty)
      'translation_memory': [
        for (final memory in request.memories)
          {'source': memory.source, 'target': memory.target},
      ],
    if (!request.preferences.isDefault)
      'preferences': request.preferences.toJson(),
  };

  String _parseTranslation(CloudTranslationProvider service, String source) {
    try {
      final document = jsonDecode(source);
      final Object? value = switch ((service, document)) {
        (
          CloudTranslationProvider.google,
          {'data': {'translations': [{'translatedText': final String text}]}},
        ) =>
          text,
        (
          CloudTranslationProvider.microsoft,
          [{'translations': [{'text': final String text}]}],
        ) =>
          text,
        (
          CloudTranslationProvider.baidu,
          {'trans_result': final List results},
        ) =>
          results
              .map(
                (result) => switch (result) {
                  {'dst': final String text} => text,
                  _ => throw const FormatException('missing Baidu translation'),
                },
              )
              .join('\n'),
        (CloudTranslationProvider.baidu, {'error_code': final code}) =>
          throw StateError('百度翻译返回错误代码 $code。'),
        (
          CloudTranslationProvider.deepLFree ||
              CloudTranslationProvider.deepLPro,
          {'translations': [{'text': final String text}]},
        ) =>
          text,
        (CloudTranslationProvider.custom, final Map data) =>
          data['translation'] ??
              data['translated_text'] ??
              data['translatedText'] ??
              (switch (data['data']) {
                {'translation': final text} => text,
                _ => null,
              }),
        (CloudTranslationProvider.custom, final String text) => text,
        _ => null,
      };
      if (value is! String || value.trim().isEmpty) {
        throw const FormatException('missing translation');
      }
      return value;
    } on FormatException {
      throw const FormatException('云端翻译响应不是有效的翻译 JSON。');
    }
  }
}
