import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/model_downloader.dart';
import 'package:lingora_ai/network_policy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final source = Uri.parse('https://models.example.test/pinned/weights.gguf');
  const bytes = [1, 2, 3, 4, 5, 6];
  late File partial;
  late File installed;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'lingora-download-',
    );
    addTearDown(() => directory.delete(recursive: true));
    partial = File('${directory.path}/weights.part');
    installed = await File('${directory.path}/weights.gguf').writeAsBytes([0]);
  });

  ModelDownloader create(_Client client) => ModelDownloader(
    source: source,
    size: bytes.length,
    partial: partial,
    createClient: () => client,
    install: (file) async {
      if ((await file.readAsBytes()).join(',') != bytes.join(',')) {
        throw const FormatException('digest mismatch');
      }
      await file.rename(installed.path);
    },
  );

  test('pauses and resumes persisted bytes in a new downloader', () async {
    late ModelDownloader first;
    Stream<List<int>> interrupted() async* {
      yield [1, 2];
      first.pause();
      yield [3, 4, 5, 6];
    }

    first = create(_Client((_) => _Response(200, bytes.length, interrupted())));
    expect(await first.download((_) {}), isFalse);
    expect(await partial.readAsBytes(), [1, 2]);
    expect(await installed.readAsBytes(), [0]);
    final next = _Client((request) {
      expect(request.headers.value('range'), 'bytes=2-');
      expect(request.headers.value('accept-encoding'), 'identity');
      return _Response.payload(
        206,
        [3, 4, 5, 6],
        {'content-range': 'bytes 2-5/6'},
      );
    });
    final progress = <DownloadProgress>[];
    expect(await create(next).download(progress.add), isTrue);
    expect(progress.last.verifying, isTrue);
    expect(await installed.readAsBytes(), bytes);
    expect(await partial.exists(), isFalse);
  });

  test('retains staging on a mismatched server range', () async {
    await partial.writeAsBytes([1, 2]);
    final client = _Client(
      (_) => _Response.payload(
        206,
        [3, 4, 5, 6],
        {'content-range': 'bytes 1-4/6'},
      ),
    );
    await expectLater(
      create(client).download((_) {}),
      throwsA(isA<HttpException>()),
    );
    expect(await partial.readAsBytes(), [1, 2]);
    expect(await installed.readAsBytes(), [0]);
  });

  test('requires an explicit restart when the server ignores Range', () async {
    await partial.writeAsBytes([9, 9]);
    final client = _Client((request) {
      expect(request.headers.value('range'), 'bytes=2-');
      return _Response.payload(200, bytes);
    });
    final transfer = create(client);
    await expectLater(
      transfer.download((_) {}),
      throwsA(isA<ModelRangeUnavailable>()),
    );
    expect(await partial.readAsBytes(), [9, 9]);
    final fresh = _Client((request) {
      expect(request.headers.value('range'), isNull);
      return _Response.payload(200, bytes);
    });
    expect(await create(fresh).download((_) {}, restart: true), isTrue);
    expect(await installed.readAsBytes(), bytes);
  });

  test(
    'bad checksum discards the part but keeps the installed model',
    () async {
      final client = _Client((_) => _Response.payload(200, [6, 5, 4, 3, 2, 1]));
      await expectLater(create(client).download((_) {}), throwsFormatException);
      expect(await partial.exists(), isFalse);
      expect(await installed.readAsBytes(), [0]);
    },
  );

  test('blocks redirects to HTTP', () async {
    final client = _Client(
      (_) => _Response.payload(302, [], {
        'location': 'http://mirror.example.test/weights.gguf',
      }),
    );
    await expectLater(create(client).download((_) {}), throwsFormatException);
    expect(client.requests, [source]);
    expect(await partial.exists(), isFalse);
  });

  test(
    'Wi-Fi policy preserves staged bytes and permits later resume',
    () async {
      await partial.writeAsBytes([1, 2]);
      var wifi = false;
      const channel = MethodChannel('app.lingora/network');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => wifi);
      NetworkPolicy.readWifiOnlyDownloads = () async => true;
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        NetworkPolicy.readWifiOnlyDownloads = null;
      });
      final client = _Client((request) {
        expect(request.headers.value('range'), 'bytes=2-');
        return _Response.payload(
          206,
          [3, 4, 5, 6],
          {'content-range': 'bytes 2-5/6'},
        );
      });
      final downloader = create(client);
      await expectLater(
        downloader.download((_) {}),
        throwsA(isA<WifiDownloadRequired>()),
      );
      expect(client.requests, isEmpty);
      expect(await partial.readAsBytes(), [1, 2]);
      wifi = true;
      expect(await downloader.download((_) {}), isTrue);
      expect(await installed.readAsBytes(), bytes);
    },
  );

  test(
    'strict offline mode blocks downloads before opening a connection',
    () async {
      final client = _Client((_) => _Response.payload(200, bytes));
      NetworkPolicy.strictOffline = true;
      addTearDown(() => NetworkPolicy.strictOffline = false);
      await expectLater(
        create(client).download((_) {}),
        throwsA(isA<NetworkBlockedException>()),
      );
      expect(client.requests, isEmpty);
      expect(await partial.exists(), isFalse);
    },
  );
}

class _Stub {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client extends _Stub implements HttpClient {
  _Client(this.respond);
  final _Response Function(_Request) respond;
  final requests = <Uri>[];
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requests.add(url);
    return _Request(respond);
  }

  @override
  void close({bool force = false}) {}
}

class _Request extends _Stub implements HttpClientRequest {
  _Request(this.respond);
  final _Response Function(_Request) respond;
  @override
  final HttpHeaders headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => respond(this);
}

class _Headers extends _Stub implements HttpHeaders {
  _Headers([Map<String, String> values = const {}]) : _values = {...values};
  final Map<String, String> _values;
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = value.toString();
  }

  @override
  String? value(String name) => _values[name.toLowerCase()];
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(
    this.statusCode,
    this.contentLength,
    this.body, [
    Map<String, String> headers = const {},
  ]) : headers = _Headers(headers);
  factory _Response.payload(
    int status,
    List<int> bytes, [
    Map<String, String> headers = const {},
  ]) => _Response(status, bytes.length, Stream.value(bytes), headers);
  @override
  final int statusCode;
  @override
  final int contentLength;
  @override
  final HttpHeaders headers;
  final Stream<List<int>> body;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => body.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
