import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';

import 'package:platform_interface/platform_interface.dart';
import 'package:app_core/app_core.dart';

abstract interface class TranslationEngine {
  Stream<List<int>> translate(String modelPath, String prompt);
}

typedef _InferenceConfig = ({
  int threads,
  int context,
  int gpuLayers,
  bool reuse,
});

final class LocalEngine implements TranslationEngine {
  const LocalEngine();
  static const _idleKeepAlive = Duration(minutes: 5);
  static const _minWarmMemoryBytes = 384 * 1024 * 1024;
  static const _maxMmapWorkingReserveBytes = 640 * 1024 * 1024;
  static final _gate = _SerialInferenceGate();
  static Timer? _idleTimer;
  static var _warmRevision = 0;
  static var _nextRequestId = 0;
  static int? _activeWarmRequestId;
  static var _hasWarmSession = false;
  static void Function(int)? _nativeCancelFn;
  static var _nativeCancelResolved = false;

  static int _workingMemoryBytes(int modelBytes) {
    if (modelBytes <= 0) return 0;
    // File-backed mmap shares clean weight pages with the OS page cache; only
    // KV buffers, compute graphs, and hot pages require committed RAM headroom.
    return math.min(
      _maxMmapWorkingReserveBytes,
      math.max(_minWarmMemoryBytes, (modelBytes * 0.45).round()),
    );
  }

  static _InferenceConfig _config(
    int reservedBytes, {
    required bool allowReuse,
  }) => (
    threads: InferenceRuntimeConfiguration.inferenceThreads,
    context: InferenceRuntimeConfiguration.contextLength,
    gpuLayers: InferenceRuntimeConfiguration.gpuLayers,
    reuse:
        allowReuse &&
        Platform.isAndroid &&
        InferenceRuntimeConfiguration.warmTranslationBudgetBytes > 0 &&
        reservedBytes > 0 &&
        (reservedBytes <=
                InferenceRuntimeConfiguration.warmTranslationBudgetBytes ||
            InferenceRuntimeConfiguration.warmTranslationBudgetBytes >=
                _minWarmMemoryBytes),
  );

  static bool get hasWarmModel => _hasWarmSession;

  static void setForeground(bool foreground) {
    // Keep the reusable session warm across brief app switches; idle timer and
    // OS memory pressure handle unloading.
  }

  static void _abortRequest(int requestId) {
    if (requestId <= 0) return;
    if (!_nativeCancelResolved) {
      _nativeCancelResolved = true;
      try {
        final library = DynamicLibrary.open(_defaultLibraryName());
        if (library.providesSymbol('lingora_cancel_request')) {
          _nativeCancelFn = library
              .lookupFunction<Void Function(Uint64), void Function(int)>(
                'lingora_cancel_request',
              );
        }
      } on Object {
        // Test hosts without native libraries fall back to Dart-side control.
      }
    }
    _nativeCancelFn?.call(requestId);
  }

  static void releaseWarmModel() {
    if (!Platform.isAndroid) return;
    _idleTimer?.cancel();
    _idleTimer = null;
    _warmRevision++;
    _hasWarmSession = false;
    final warmId = _activeWarmRequestId;
    if (warmId != null) {
      _activeWarmRequestId = null;
      _abortRequest(warmId);
    }
    unawaited(_PersistentWorker.dropIdle().catchError((Object _) {}));
  }

  static void _expireIdleModel(int revision) {
    if (revision != _warmRevision) {
      releaseWarmModel();
      return;
    }
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleKeepAlive, releaseWarmModel);
  }

  static Future<void> prefetchModel(
    String modelPath,
    int modelBytes, {
    String warmPrefix = '',
  }) async {
    final reservedBytes = _workingMemoryBytes(modelBytes);
    final config = _config(reservedBytes, allowReuse: true);
    if (!config.reuse) return;
    final revision = _warmRevision;
    final requestId = ++_nextRequestId;
    _activeWarmRequestId = requestId;
    try {
      await InferenceRuntime.schedule(InferenceTaskKind.translation, () async {
        final release = await _gate.enter();
        ModelResourceReservation? reservation;
        try {
          if (revision != _warmRevision || _activeWarmRequestId != requestId) {
            return;
          }
          reservation = await InferenceRuntime.reserve(
            modelId: modelPath,
            memoryBytes: reservedBytes,
          );
          await _PersistentWorker.warm(
            modelPath: modelPath,
            config: config,
            warmPrefix: warmPrefix,
            requestId: requestId,
          );
          if (revision == _warmRevision) {
            _hasWarmSession = true;
            _expireIdleModel(revision);
          }
        } finally {
          if (_activeWarmRequestId == requestId) _activeWarmRequestId = null;
          await reservation?.release();
          release();
        }
      });
    } on Object {
      // The real translation request can still open the model on demand.
    }
  }

  @override
  Stream<List<int>> translate(String modelPath, String prompt) => translatePlan(
    modelPath,
    (segments: [(before: '', text: prompt)], after: ''),
  );

  Stream<List<int>> translatePlan(
    String modelPath,
    TranslationPlan prompts, {
    void Function(int)? onSegment,
    Future<void>? cancelSignal,
    bool allowReuse = false,
  }) {
    final finished = Completer<void>();
    final requestId = ++_nextRequestId;
    var cancelled = false;
    void Function()? release;
    final stream = StreamController<List<int>>();

    void cancel() {
      if (cancelled || finished.isCompleted) return;
      cancelled = true;
      _abortRequest(requestId);
      _PersistentWorker.cancelRequest(requestId);
    }

    // Abort any running warmup prompt prefill immediately so a user translation
    // does not wait behind prefetch decoding, while keeping the loaded session.
    final warmId = _activeWarmRequestId;
    if (warmId != null) {
      _activeWarmRequestId = null;
      _abortRequest(warmId);
      _PersistentWorker.cancelRequest(warmId);
    }

    unawaited(cancelSignal?.then((_) => cancel()));
    stream.onListen = () async {
      void finish() {
        if (finished.isCompleted) return;
        release?.call();
        finished.complete();
        unawaited(stream.close());
      }

      try {
        unawaited(
          InferenceRuntime.schedule(InferenceTaskKind.translation, () async {
            ModelResourceReservation? reservation;
            try {
              release = await _gate.enter();
              if (cancelled) {
                finish();
                return;
              }
              var modelBytes = 0;
              try {
                modelBytes = await File(modelPath).length();
              } on FileSystemException {
                // The native loader reports missing model files consistently.
              }
              final reservedBytes = _workingMemoryBytes(modelBytes);
              if (reservedBytes > 0) {
                reservation = await InferenceRuntime.reserve(
                  modelId: modelPath,
                  memoryBytes: reservedBytes,
                );
              }
              if (cancelled) {
                finish();
                return;
              }
              final config = _config(reservedBytes, allowReuse: allowReuse);
              final revision = _warmRevision;
              if (config.reuse) _idleTimer?.cancel();
              await _PersistentWorker.translate(
                requestId: requestId,
                modelPath: modelPath,
                prompts: prompts,
                config: config,
                isCancelled: () => cancelled,
                onSegment: onSegment,
                onChunk: (chunk) {
                  if (!cancelled && !stream.isClosed) {
                    stream.add(chunk);
                  }
                },
                onError: (error) {
                  if (!cancelled && !stream.isClosed) {
                    stream.addError(error);
                  }
                },
              );
              if (!cancelled && config.reuse && revision == _warmRevision) {
                _hasWarmSession = true;
                _expireIdleModel(revision);
              }
              finish();
            } finally {
              await reservation?.release();
            }
          }).catchError((Object error, StackTrace stack) {
            if (!cancelled && !stream.isClosed) {
              stream.addError(error, stack);
            }
            finish();
          }),
        );
      } catch (error, stack) {
        if (!cancelled && !stream.isClosed) stream.addError(error, stack);
        finish();
      }
    };
    stream.onCancel = () {
      cancel();
      return finished.future;
    };
    return stream.stream;
  }

  static String _defaultLibraryName() => Platform.isIOS
      ? '@executable_path/Frameworks/LingoraEngine.framework/LingoraEngine'
      : 'liblingora_ai.so';
}

final class _PersistentWorker {
  static _PersistentWorker? _instance;
  static Future<_PersistentWorker>? _starting;

  _PersistentWorker._(this._commands, this._events);

  final SendPort _commands;
  final ReceivePort _events;
  final _pendingWarm = <int, Completer<void>>{};
  final _activeTranslations =
      <
        int,
        ({
          Completer<void> done,
          void Function(int)? onSegment,
          void Function(List<int>) onChunk,
          void Function(Object) onError,
        })
      >{};
  Completer<void>? _pendingDrop;
  var _disposed = false;

  static Future<_PersistentWorker> _ensure() async {
    final existing = _instance;
    if (existing != null && !existing._disposed) return existing;
    final inFlight = _starting;
    if (inFlight != null) return inFlight;

    final startFuture = () async {
      final events = ReceivePort();
      final ready = Completer<SendPort>();
      late final _PersistentWorker worker;
      final exitPort = ReceivePort();
      await Isolate.spawn(
        _workerMain,
        (
          events: events.sendPort,
          libraryName: Platform.isAndroid
              ? 'liblingora_ai.so'
              : (Platform.isIOS
                    ? '@executable_path/Frameworks/LingoraEngine.framework/LingoraEngine'
                    : null),
        ),
        onExit: exitPort.sendPort,
        onError: events.sendPort,
      );
      events.listen((message) {
        if (!ready.isCompleted && message is SendPort) {
          ready.complete(message);
          return;
        }
        worker._handleEvent(message);
      });
      exitPort.listen((_) {
        exitPort.close();
        if (!ready.isCompleted) {
          ready.completeError(
            StateError('The persistent inference worker exited during startup.'),
          );
        } else {
          worker._handleUnexpectedExit();
        }
      });
      final commands = await ready.future;
      worker = _PersistentWorker._(commands, events);
      _instance = worker;
      return worker;
    }();

    _starting = startFuture;
    try {
      return await startFuture;
    } finally {
      if (identical(_starting, startFuture)) _starting = null;
    }
  }

  void _handleUnexpectedExit() {
    if (_disposed) return;
    _disposed = true;
    _events.close();
    if (identical(_instance, this)) _instance = null;
    final error = StateError('The inference worker exited unexpectedly.');
    for (final completer in _pendingWarm.values) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    _pendingWarm.clear();
    for (final entry in _activeTranslations.values) {
      entry.onError(error);
      if (!entry.done.isCompleted) entry.done.complete();
    }
    _activeTranslations.clear();
    if (_pendingDrop != null && !_pendingDrop!.isCompleted) {
      _pendingDrop!.complete();
      _pendingDrop = null;
    }
  }

  void _handleEvent(Object? event) {
    if (event is! List || event.isEmpty) {
      // Uncaught isolate error from onError is a 2-element list [err, stack].
      return;
    }
    final kind = event[0];
    if (kind == 'dropped') {
      final drop = _pendingDrop;
      _pendingDrop = null;
      if (drop != null && !drop.isCompleted) drop.complete();
      return;
    }
    if (event.length < 2 || event[1] is! int) return;
    final requestId = event[1] as int;
    if (kind == 'warmDone') {
      final completer = _pendingWarm.remove(requestId);
      if (completer != null && !completer.isCompleted) completer.complete();
      return;
    }
    final entry = _activeTranslations[requestId];
    if (entry == null) return;
    switch (kind) {
      case 'segment':
        entry.onSegment?.call(event[2] as int);
      case 'chunk':
        entry.onChunk(event[2] as List<int>);
      case 'error':
        entry.onError(StateError('${event[2]}'));
      case 'done':
        _activeTranslations.remove(requestId);
        if (!entry.done.isCompleted) entry.done.complete();
    }
  }

  static void cancelRequest(int requestId) {
    final instance = _instance;
    if (instance == null || instance._disposed) return;
    instance._commands.send(['cancel', requestId]);
  }

  static Future<void> dropIdle() async {
    final instance = _instance;
    if (instance == null || instance._disposed) return;
    final done = instance._pendingDrop ??= Completer<void>();
    instance._commands.send(['drop']);
    await done.future;
  }

  static Future<void> warm({
    required String modelPath,
    required _InferenceConfig config,
    required String warmPrefix,
    required int requestId,
  }) async {
    final worker = await _ensure();
    final done = Completer<void>();
    worker._pendingWarm[requestId] = done;
    worker._commands.send(['warm', requestId, modelPath, config, warmPrefix]);
    await done.future;
  }

  static Future<void> translate({
    required int requestId,
    required String modelPath,
    required TranslationPlan prompts,
    required _InferenceConfig config,
    required bool Function() isCancelled,
    required void Function(int)? onSegment,
    required void Function(List<int>) onChunk,
    required void Function(Object) onError,
  }) async {
    final worker = await _ensure();
    if (isCancelled()) return;
    final done = Completer<void>();
    worker._activeTranslations[requestId] = (
      done: done,
      onSegment: onSegment,
      onChunk: onChunk,
      onError: onError,
    );
    worker._commands.send(['translate', requestId, modelPath, prompts, config]);
    await done.future;
  }

  static Future<void> _workerMain(
    ({SendPort events, String? libraryName}) startup,
  ) async {
    final commands = ReceivePort();
    startup.events.send(commands.sendPort);
    var latestCancelledId = 0;
    _NativeEngine? engine;

    _NativeEngine resolveEngine() =>
        engine ??= _NativeEngine(libraryName: startup.libraryName);

    await for (final message in commands) {
      if (message is! List || message.isEmpty) continue;
      final command = message[0] as String;
      switch (command) {
        case 'cancel':
          final id = message[1] as int;
          if (id > latestCancelledId) latestCancelledId = id;
        case 'drop':
          try {
            engine?.dropIdleSession();
          } catch (_) {}
          startup.events.send(['dropped']);
        case 'warm':
          final requestId = message[1] as int;
          final path = message[2] as String;
          final config = message[3] as _InferenceConfig;
          final warmPrefix = message[4] as String;
          try {
            if (latestCancelledId < requestId) {
              resolveEngine().warm(
                path,
                config,
                warmPrefix: warmPrefix,
                requestId: requestId,
                cancelled: () => latestCancelledId >= requestId,
              );
            }
          } catch (_) {
            // Warmup is best-effort.
          } finally {
            startup.events.send(['warmDone', requestId]);
          }
        case 'translate':
          final requestId = message[1] as int;
          final path = message[2] as String;
          final prompts = message[3] as TranslationPlan;
          final config = message[4] as _InferenceConfig;
          try {
            if (latestCancelledId < requestId) {
              await resolveEngine().run(
                path,
                prompts,
                startup.events,
                requestId,
                () => latestCancelledId >= requestId,
                config: config,
              );
            }
          } catch (error) {
            startup.events.send(['error', requestId, error.toString()]);
          } finally {
            startup.events.send(['done', requestId]);
          }
      }
    }
  }
}

final class _SerialInferenceGate {
  Future<void> _tail = Future<void>.value();

  Future<void Function()> enter() async {
    final predecessor = _tail;
    final completion = Completer<void>();
    _tail = completion.future;
    await predecessor;
    var released = false;
    return () {
      if (released) return;
      released = true;
      completion.complete();
    };
  }
}

final class _NativeEngine {
  _NativeEngine({String? libraryName})
    : _library = DynamicLibrary.open(
        libraryName ??
            (Platform.isIOS
                ? '@executable_path/Frameworks/LingoraEngine.framework/LingoraEngine'
                : 'liblingora_ai.so'),
      );

  final DynamicLibrary _library;

  bool get _supportsReuse =>
      _library.providesSymbol('lingora_load_reusable') &&
      _library.providesSymbol('lingora_close_reusable');

  void dropIdleSession() {
    if (_library.providesSymbol('lingora_drop_idle_translation')) {
      _library.lookupFunction<Void Function(), void Function()>(
        'lingora_drop_idle_translation',
      )();
    }
  }

  void _syncExperimentalGpu(bool enabled) {
    if (!Platform.isAndroid ||
        !_library.providesSymbol('lingora_set_experimental_gpu_enabled')) {
      return;
    }
    _library.lookupFunction<Void Function(Int32), void Function(int)>(
      'lingora_set_experimental_gpu_enabled',
    )(enabled ? 1 : 0);
  }

  Pointer<Void> _load(String path, _InferenceConfig config, bool reuse) {
    _syncExperimentalGpu(config.gpuLayers > 0);
    final nativePath = path.toNativeUtf8();
    try {
      final symbol = reuse
          ? 'lingora_load_reusable'
          : 'lingora_load_with_config';
      if (_library.providesSymbol(symbol)) {
        return _library.lookupFunction<
          Pointer<Void> Function(Pointer<Utf8>, Int32, Int32, Int32),
          Pointer<Void> Function(Pointer<Utf8>, int, int, int)
        >(symbol)(nativePath, config.threads, config.context, config.gpuLayers);
      }
      return _library.lookupFunction<
        Pointer<Void> Function(Pointer<Utf8>),
        Pointer<Void> Function(Pointer<Utf8>)
      >('lingora_load')(nativePath);
    } finally {
      calloc.free(nativePath);
    }
  }

  void _close(Pointer<Void> session, bool reuse) {
    _library.lookupFunction<
      Void Function(Pointer<Void>),
      void Function(Pointer<Void>)
    >(reuse ? 'lingora_close_reusable' : 'lingora_close')(session);
  }

  void warm(
    String path,
    _InferenceConfig config, {
    required String warmPrefix,
    required int requestId,
    required bool Function() cancelled,
  }) {
    if (!_supportsReuse || cancelled()) return;
    final session = _load(path, config, true);
    if (session == nullptr) return;
    try {
      if (!cancelled() &&
          warmPrefix.isNotEmpty &&
          _library.providesSymbol('lingora_warm_prompt')) {
        final nativePrefix = warmPrefix.toNativeUtf8();
        try {
          _library.lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Utf8>, Uint64),
            int Function(Pointer<Void>, Pointer<Utf8>, int)
          >('lingora_warm_prompt')(session, nativePrefix, requestId);
        } finally {
          calloc.free(nativePrefix);
        }
      }
    } finally {
      _close(session, true);
    }
  }

  Future<void> run(
    String path,
    TranslationPlan prompts,
    SendPort events,
    int requestId,
    bool Function() cancelled, {
    required _InferenceConfig config,
  }) async {
    final reuse = config.reuse && _supportsReuse;
    final supportsBeginRequest = _library.providesSymbol('lingora_begin_request');
    final beginRequest = supportsBeginRequest
        ? _library.lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Utf8>, Uint64),
            int Function(Pointer<Void>, Pointer<Utf8>, int)
          >('lingora_begin_request')
        : null;
    final begin = _library
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8>),
          int Function(Pointer<Void>, Pointer<Utf8>)
        >('lingora_begin');
    final next = _library
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Uint8>, Int32),
          int Function(Pointer<Void>, Pointer<Uint8>, int)
        >('lingora_next');
    final error = _library
        .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
          'lingora_error',
        );
    final buffer = calloc<Uint8>(8192);
    var session = nullptr.cast<Void>();
    try {
      session = _load(path, config, reuse);
      if (session == nullptr) throw StateError(error().toDartString());
      for (final (index, segment) in prompts.segments.indexed) {
        await Future<void>.delayed(Duration.zero);
        if (cancelled()) return;
        events.send(['segment', requestId, index + 1]);
        final nativePrompt = segment.text.toNativeUtf8();
        final int beginStatus;
        try {
          beginStatus = beginRequest != null
              ? beginRequest(session, nativePrompt, requestId)
              : begin(session, nativePrompt);
        } finally {
          calloc.free(nativePrompt);
        }
        if (beginStatus == 1 || cancelled()) return;
        if (beginStatus != 0) throw StateError(error().toDartString());
        if (segment.before.isNotEmpty) {
          events.send(['chunk', requestId, utf8.encode(segment.before)]);
        }
        var emitted = false;
        while (!cancelled()) {
          final size = next(session, buffer, 8192);
          if (size == -1) break;
          if (size == -3) return;
          if (size < -1) throw StateError(error().toDartString());
          if (size > 0) {
            emitted = true;
            events.send(['chunk', requestId, buffer.asTypedList(size).toList()]);
          }
          await Future<void>.delayed(Duration.zero);
        }
        if (cancelled()) return;
        if (!emitted) throw StateError('第 ${index + 1} 段未生成译文。');
      }
      if (prompts.after.isNotEmpty) {
        events.send(['chunk', requestId, utf8.encode(prompts.after)]);
      }
    } finally {
      if (session != nullptr) _close(session, reuse);
      calloc.free(buffer);
    }
  }
}

extension TranslationText on Stream<List<int>> {
  Stream<String> decodeText() =>
      transform(const Utf8Decoder(allowMalformed: true));
}
