import 'dart:io';

import 'package:app_core/app_core.dart';

typedef DownloadProgress = ({
  int received,
  double bytesPerSecond,
  bool verifying,
});

final class ModelRangeUnavailable implements Exception {
  const ModelRangeUnavailable();
}

final class ModelDownloader {
  ModelDownloader({
    required this.source,
    this.fallbackSources = const [],
    required this.size,
    required this.partial,
    required this.install,
    HttpClient Function()? createClient,
  }) : _createClient = createClient ?? HttpClient.new;

  final Uri source;
  final List<Uri> fallbackSources;
  final int size;
  final File partial;
  final Future<void> Function(File) install;
  final HttpClient Function() _createClient;
  static const _timeout = Duration(seconds: 30);

  HttpClient? _client;
  bool _running = false;
  bool _paused = false;
  bool _verifying = false;

  void pause() {
    if (!_running || _verifying) return;
    _paused = true;
    _client?.close(force: true);
  }

  Future<int> receivedBytes() async =>
      await partial.exists() ? await partial.length() : 0;

  /// Completes with false when transfer was paused and can be resumed later.
  Future<bool> download(
    void Function(DownloadProgress) progress, {
    bool restart = false,
  }) async {
    if (_running) throw StateError('模型下载已在进行。');
    _running = true;
    _paused = false;
    try {
      NetworkPolicy.requireNetwork('模型下载');
      final sources = <Uri>[source, ...fallbackSources];
      for (final candidate in sources) {
        _requireHttps(candidate);
      }
      await partial.parent.create(recursive: true);
      var offset = restart ? 0 : await receivedBytes();
      if (offset > size) {
        await partial.delete();
        offset = 0;
      }
      if (_paused) return false;
      if (offset != size) {
        Object? lastError;
        var completed = false;
        for (var sourceIndex = 0; sourceIndex < sources.length; sourceIndex++) {
          final activeSource = sources[sourceIndex];
          final isLastSource = sourceIndex == sources.length - 1;
          for (var attempt = 0; attempt < 3; attempt++) {
            if (attempt > 0 || sourceIndex > 0) {
              offset = await receivedBytes();
              if (offset == size) {
                completed = true;
                break;
              }
            }
            final wifiOnly =
                await NetworkPolicy.readWifiOnlyDownloads?.call() ?? false;
            if (wifiOnly) await NetworkPolicy.requireWifi();
            if (_paused) return false;
            final client = _createClient();
            _client = client;
            client
              ..autoUncompress = false
              ..connectionTimeout = _timeout;
            try {
              final response = await _request(
                client,
                offset,
                wifiOnly: wifiOnly,
                targetSource: activeSource,
              );
              if (_paused) return false;
              final append = _validateResponse(response, offset);
              if (!append) offset = 0;
              await _write(
                response,
                offset,
                append,
                progress,
                wifiOnly: wifiOnly,
              );
              if (_paused) return false;
              completed = true;
              break;
            } on HandshakeException catch (error) {
              lastError = error;
              client.close(force: true);
              _client = null;
              if (_paused) rethrow;
              if (attempt == 2) {
                if (isLastSource) rethrow;
                break;
              }
              await Future<void>.delayed(Duration(seconds: attempt + 1));
            } on SocketException catch (error) {
              lastError = error;
              client.close(force: true);
              _client = null;
              if (_paused) rethrow;
              if (attempt == 2) {
                if (isLastSource) rethrow;
                break;
              }
              await Future<void>.delayed(Duration(seconds: attempt + 1));
            } on HttpException catch (error) {
              lastError = error;
              client.close(force: true);
              _client = null;
              if (_paused || isLastSource) rethrow;
              break;
            }
          }
          if (completed) break;
        }
        if (!completed && lastError != null) throw lastError;
      }
      _verifying = true;
      progress((received: size, bytesPerSecond: 0, verifying: true));
      try {
        await install(partial);
      } on FormatException {
        await partial.delete();
        rethrow;
      }
      return true;
    } catch (_) {
      if (_paused) return false;
      rethrow;
    } finally {
      _client?.close(force: true);
      _client = null;
      _running = false;
      _verifying = false;
    }
  }

  Future<HttpClientResponse> _request(
    HttpClient client,
    int offset, {
    required bool wifiOnly,
    Uri? targetSource,
  }) async {
    var uri = targetSource ?? source;
    for (var redirects = 0; redirects <= 5; redirects++) {
      _requireHttps(uri);
      if (redirects > 0 && wifiOnly) await NetworkPolicy.requireWifi();
      final request = await client.getUrl(uri).timeout(_timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, 'LingoraAI/0.1');
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (offset > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
      }
      final response = await request.close().timeout(_timeout);
      if (!const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        return response;
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      await response.listen((_) {}).cancel();
      if (location == null || location.isEmpty) break;
      uri = uri.resolve(location);
    }
    throw const HttpException('模型下载重定向无效。');
  }

  void _requireHttps(Uri uri) {
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const FormatException('模型下载仅允许使用 HTTPS 地址。');
    }
  }

  bool _validateResponse(HttpClientResponse response, int offset) {
    final encoding = response.headers.value(HttpHeaders.contentEncodingHeader);
    if (encoding != null && encoding.toLowerCase() != 'identity') {
      throw const HttpException('模型下载返回了不支持的内容编码。');
    }
    final append = response.statusCode == HttpStatus.partialContent;
    if (append) {
      final span = response.headers.value(HttpHeaders.contentRangeHeader);
      if (span != 'bytes $offset-${size - 1}/$size') {
        throw const HttpException('模型下载的续传区间与本地进度不匹配。');
      }
    } else if (response.statusCode != HttpStatus.ok) {
      throw HttpException('模型服务器返回 HTTP ${response.statusCode}。');
    }
    final expected = size - (append ? offset : 0);
    if (response.contentLength >= 0 && response.contentLength != expected) {
      throw const HttpException('模型下载的响应大小与清单不匹配。');
    }
    if (!append && offset > 0) throw const ModelRangeUnavailable();
    return append;
  }

  Future<void> _write(
    HttpClientResponse response,
    int offset,
    bool append,
    void Function(DownloadProgress) progress, {
    required bool wifiOnly,
  }) async {
    if (wifiOnly) await NetworkPolicy.requireWifi();
    if (_paused) return;
    final output = await partial.open(
      mode: append ? FileMode.append : FileMode.write,
    );
    var received = offset;
    var lastReceived = offset;
    var lastUpdate = 0;
    var lastNetworkCheck = 0;
    final timer = Stopwatch()..start();
    try {
      progress((received: received, bytesPerSecond: 0, verifying: false));
      await for (final bytes in response.timeout(_timeout)) {
        if (_paused) break;
        if (wifiOnly && timer.elapsedMilliseconds - lastNetworkCheck >= 1000) {
          await NetworkPolicy.requireWifi();
          lastNetworkCheck = timer.elapsedMilliseconds;
          if (_paused) break;
        }
        if (bytes.length > size - received) {
          throw const HttpException('模型下载超过清单规定大小。');
        }
        await output.writeFrom(bytes);
        received += bytes.length;
        final elapsed = timer.elapsedMilliseconds;
        if (elapsed - lastUpdate >= 300 || received == size) {
          progress((
            received: received,
            bytesPerSecond:
                1000 *
                (received - lastReceived) /
                (elapsed - lastUpdate).clamp(1, 1 << 30),
            verifying: false,
          ));
          lastReceived = received;
          lastUpdate = elapsed;
        }
      }
    } finally {
      await output.close();
    }
    if (!_paused && received != size) {
      throw const HttpException('模型下载中断，可继续下载。');
    }
  }
}
