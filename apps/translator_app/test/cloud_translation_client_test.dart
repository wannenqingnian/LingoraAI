import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/cloud_translation_client.dart';
import 'package:lingora_ai/cloud_translation_provider.dart';
import 'package:lingora_ai/history_store.dart';
import 'package:lingora_ai/main.dart';
import 'package:lingora_ai/network_policy.dart';
import 'package:lingora_ai/translation_mode.dart';
import 'package:lingora_ai/translation_style.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final endpoint = Uri.parse('https://translate.example.test/v1/translate');

  CloudTranslationRequest request() => const CloudTranslationRequest(
    text: 'Hello world',
    sourceLanguage: 'en',
    targetLanguage: 'zh',
    glossary: [
      (
        source: 'world',
        target: '世界',
        sourceLanguage: 'en',
        targetLanguage: 'zh',
        domain: '',
        priority: 5,
      ),
    ],
    memories: [(source: 'Hello', target: '你好')],
    preferences: TranslationPreferences(),
  );

  test('sends a validated HTTPS request and parses the translation', () async {
    final client = _Client((request) {
      expect(request.headers.value('authorization'), 'Bearer session-key');
      expect(
        request.headers.value('content-type'),
        contains('application/json'),
      );
      final body =
          jsonDecode(utf8.decode(request.body)) as Map<String, dynamic>;
      expect(body['text'], 'Hello world');
      expect(body['source_language'], 'en');
      expect(body['target_language'], 'zh');
      expect(body['provider'], 'demo');
      expect(body['model'], 'mt-large');
      return _Response.payload(200, utf8.encode('{"translation":"你好，世界"}'));
    });
    final translation = await CloudTranslationClient(
      endpoint: endpoint.toString(),
      apiKey: 'session-key',
      provider: 'demo',
      model: 'mt-large',
      createClient: () => client,
    ).translate(request());
    expect(translation, '你好，世界');
    expect(client.requests, [endpoint]);
  });

  test('strict offline blocks before opening a connection', () async {
    final client = _Client(
      (_) => _Response.payload(200, utf8.encode('{"translation":"你好"}')),
    );
    NetworkPolicy.strictOffline = true;
    addTearDown(() => NetworkPolicy.strictOffline = false);
    await expectLater(
      CloudTranslationClient(
        endpoint: endpoint.toString(),
        createClient: () => client,
      ).translate(request()),
      throwsA(isA<NetworkBlockedException>()),
    );
    expect(client.requests, isEmpty);
  });

  test('rejects malformed and empty translation responses', () async {
    for (final body in [
      '{"message":"missing"}',
      '{"translation":"  "}',
      '[]',
    ]) {
      final client = _Client((_) => _Response.payload(200, utf8.encode(body)));
      await expectLater(
        CloudTranslationClient(
          endpoint: endpoint.toString(),
          createClient: () => client,
        ).translate(request()),
        throwsA(isA<FormatException>()),
      );
    }
  });

  test('rejects non-HTTPS endpoints before opening a connection', () async {
    final client = _Client(
      (_) => _Response.payload(200, utf8.encode('{"translation":"你好"}')),
    );
    await expectLater(
      CloudTranslationClient(
        endpoint: 'http://translate.example.test/v1/translate',
        createClient: () => client,
      ).translate(request()),
      throwsA(isA<FormatException>()),
    );
    expect(client.requests, isEmpty);
  });

  test('cancel signal stops a cloud translation request', () async {
    final client = _Client(
      (_) => _Response.payload(200, utf8.encode('{"translation":"你好"}')),
    );
    final cancellation = Completer<void>()..complete();
    await expectLater(
      CloudTranslationClient(
        endpoint: endpoint.toString(),
        createClient: () => client,
      ).translate(request(), cancelSignal: cancellation.future),
      throwsA(isA<CloudTranslationCancelledException>()),
    );
  });

  test('Google setup without a session key never opens a client', () async {
    final client = CloudTranslationClient(
      endpoint: CloudTranslationProvider.google.endpoint,
      createClient: () =>
          fail('The session key must be checked before networking.'),
    );
    await expectLater(client.translate(request()), throwsStateError);
  });

  for (final service in CloudTranslationProvider.values.where(
    (service) => service != CloudTranslationProvider.custom,
  )) {
    test(
      '${service.name} uses its official endpoint, credentials and language codes',
      () async {
        const source = CloudTranslationRequest(
          text: 'Bonjour & bienvenue',
          sourceLanguage: 'fr',
          targetLanguage: 'zh-TR',
          glossary: [],
          memories: [],
          preferences: TranslationPreferences(),
        );
        const key = 'test-api-key';
        final client = _Client((request) {
          expect(request.followRedirects, isFalse);
          final payload = utf8.decode(request.body);
          final Object response;
          switch (service) {
            case CloudTranslationProvider.google:
              expect(request.headers.value('x-goog-api-key'), key);
              expect(jsonDecode(payload), {
                'q': source.text,
                'source': 'fr',
                'target': 'zh-TW',
                'format': 'text',
              });
              response = {
                'data': {
                  'translations': [
                    {'translatedText': '歡迎'},
                  ],
                },
              };
            case CloudTranslationProvider.microsoft:
              expect(request.headers.value('Ocp-Apim-Subscription-Key'), key);
              expect(
                request.headers.value('Ocp-Apim-Subscription-Region'),
                'eastasia',
              );
              expect(jsonDecode(payload), [
                {'Text': source.text},
              ]);
              response = [
                {
                  'translations': [
                    {'text': '歡迎'},
                  ],
                },
              ];
            case CloudTranslationProvider.baidu:
              expect(
                request.headers.value(HttpHeaders.contentTypeHeader),
                'application/x-www-form-urlencoded',
              );
              final form = Uri.splitQueryString(payload);
              expect(form['appid'], 'test-app');
              expect(form['q'], source.text);
              expect(form['from'], 'fra');
              expect(form['to'], 'cht');
              expect(
                form['sign'],
                md5
                    .convert(
                      utf8.encode('test-app${source.text}${form['salt']}$key'),
                    )
                    .toString(),
              );
              expect(payload, isNot(contains(key)));
              response = {
                'trans_result': [
                  {'dst': '歡迎'},
                ],
              };
            case CloudTranslationProvider.deepLFree:
            case CloudTranslationProvider.deepLPro:
              expect(
                request.headers.value('authorization'),
                'DeepL-Auth-Key $key',
              );
              expect(jsonDecode(payload), {
                'text': [source.text],
                'source_lang': 'FR',
                'target_lang': 'ZH-HANT',
              });
              response = {
                'translations': [
                  {'text': '歡迎'},
                ],
              };
            case CloudTranslationProvider.custom:
              fail('A custom endpoint has its own test.');
          }
          return _Response.payload(200, utf8.encode(jsonEncode(response)));
        });
        final translator = CloudTranslationClient(
          endpoint: service.endpoint,
          apiKey: key,
          provider: service == CloudTranslationProvider.baidu
              ? 'test-app'
              : 'eastasia',
          createClient: () => client,
        );
        expect(await translator.translate(source), '歡迎');
        final sent = client.requests.single;
        expect(
          sent.replace(query: ''),
          Uri.parse(service.endpoint).replace(query: ''),
        );
        if (service == CloudTranslationProvider.microsoft) {
          expect(sent.queryParameters, {
            'api-version': '3.0',
            'from': 'fr',
            'to': 'zh-Hant',
          });
        } else {
          expect(sent.hasQuery, isFalse);
        }
      },
    );
  }

  testWidgets(
    'live translation debounces edits and aborts a superseded request',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      tester.binding.platformDispatcher.localesTestValue = const [Locale('en')];
      addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfiNoIsolate;
      final directory = Directory.systemTemp.createTempSync(
        'lingora-live-text-',
      );
      final store = (await tester.runAsync(() async {
        await databaseFactory.setDatabasesPath(directory.path);
        final store = await HistoryStore.open();
        await store.setTranslationModeSettings((
          mode: TranslationMode.cloud,
          endpoint: endpoint.toString(),
          provider: '',
          model: '',
        ));
        return store;
      }))!;
      addTearDown(() async {
        await store.close();
        databaseFactory = null;
        directory.deleteSync(recursive: true);
      });

      final sent = <String>[];
      final pending = Completer<_Response>();
      _Request? draft;
      final client = _Client((request) {
        final payload = jsonDecode(utf8.decode(request.body)) as Map;
        final text = payload['text'] as String;
        sent.add(text);
        if (text == 'draft') {
          draft = request;
          return pending.future;
        }
        return _Response.payload(
          200,
          utf8.encode(jsonEncode({'translation': 'Translated $text'})),
        );
      });

      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(const LingoraApp());
        await tester.pumpAndSettle();
        final input = find.byType(TextField);
        final liveSwitch = find.widgetWithText(
          SwitchListTile,
          'Live translation',
        );
        expect(liveSwitch, findsNothing);
        await tester.enterText(input, 'dr');
        await tester.pump(const Duration(milliseconds: 200));
        await tester.enterText(input, 'draft');
        final editor = find.descendant(
          of: input,
          matching: find.byType(EditableText),
        );
        final editorState = tester.state<EditableTextState>(editor);
        final editorTop = tester.getTopLeft(editor).dy;
        await tester.pump(const Duration(milliseconds: 349));
        expect(sent, isEmpty);
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump();
        expect(sent, ['draft']);
        expect(find.byTooltip('Stop'), findsOneWidget);
        expect(tester.state<EditableTextState>(editor), same(editorState));
        expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(tester.getTopLeft(editor).dy, editorTop);

        final controller = tester.widget<TextField>(input).controller!;
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'final',
            selection: TextSelection.collapsed(offset: 5),
            composing: TextRange(start: 0, end: 5),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(draft?.aborted, isTrue);
        expect(sent, ['draft']);

        tester.testTextInput.updateEditingValue(
          controller.value.copyWith(composing: TextRange.empty),
        );
        await tester.pump(const Duration(milliseconds: 649));
        expect(sent, ['draft']);
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump();
        expect(sent, ['draft', 'final']);
        expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        pending.complete(
          _Response.payload(200, utf8.encode('{"translation":"Stale"}')),
        );
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
        expect(sent, ['draft', 'final']);
        expect(
          tester.widget<SelectableText>(find.byType(SelectableText)).data,
          'Translated final',
        );
        expect(find.text('Stale'), findsNothing);
        final records = await store.find();
        expect(records.map((entry) => entry.source), ['final']);
        expect(tester.takeException(), isNull);

        tester.view.devicePixelRatio = 1;
        tester.view.viewInsets = const FakeViewPadding(bottom: 365);
        await tester.binding.setSurfaceSize(const Size(360, 720));
        await tester.pumpAndSettle();
        expect(
          tester.getBottomLeft(find.byType(SelectableText)).dy,
          lessThan(355),
        );
        expect(tester.testTextInput.isVisible, isTrue);
        expect(tester.takeException(), isNull);
        tester.view.resetViewInsets();
        tester.view.resetDevicePixelRatio();
        await tester.binding.setSurfaceSize(const Size(800, 1000));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          liveSwitch,
          350,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(liveSwitch);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.widget<SwitchListTile>(liveSwitch).value, isTrue);
        await tester.tap(liveSwitch);
        await tester.pumpAndSettle();
        expect(await store.automaticTranslationEnabled(), isFalse);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.enterText(input, 'disabled');
        await tester.pump(const Duration(seconds: 1));
        expect(sent, ['draft', 'final']);
        await tester.pumpWidget(const SizedBox());
      }, createHttpClient: (_) => client);
    },
  );
}

class _Stub {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client extends _Stub implements HttpClient {
  _Client(this.respond);

  final FutureOr<_Response> Function(_Request) respond;
  final requests = <Uri>[];
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    requests.add(url);
    return _Request(respond);
  }

  @override
  void close({bool force = false}) {}
}

class _Request extends _Stub implements HttpClientRequest {
  _Request(this.respond);

  final FutureOr<_Response> Function(_Request) respond;
  final _abort = Completer<HttpClientResponse>();
  bool get aborted => _abort.isCompleted;
  final body = <int>[];
  @override
  bool followRedirects = true;
  @override
  final HttpHeaders headers = _Headers();

  @override
  void add(List<int> data) => body.addAll(data);

  @override
  Future<HttpClientResponse> close() => Future.any([
    Future<HttpClientResponse>.sync(() => respond(this)),
    _abort.future,
  ]);

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    _abort.completeError(
      exception ?? StateError('Request aborted'),
      stackTrace,
    );
  }
}

class _Headers extends _Stub implements HttpHeaders {
  final _values = <String, String>{};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = value.toString();
  }

  @override
  String? value(String name) => _values[name.toLowerCase()];
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.statusCode, this.contentLength, this.body)
    : headers = _Headers();

  factory _Response.payload(int status, List<int> bytes) =>
      _Response(status, bytes.length, Stream.value(bytes));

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
