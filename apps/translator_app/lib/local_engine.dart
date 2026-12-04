import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'device_resources.dart';
import 'translation_plan.dart';

abstract interface class TranslationEngine {
  Stream<List<int>> translate(String modelPath, String prompt);
}

final class LocalEngine implements TranslationEngine {
  const LocalEngine();
  static final _gate = _SerialInferenceGate();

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
  }) {
    final finished = Completer<void>();
    var cancelled = false;
    var completed = false;
    SendPort? control;
    void Function()? release;
    final stream = StreamController<List<int>>();

    void cancel() {
      if (cancelled || finished.isCompleted) return;
      cancelled = true;
      control?.send(true);
    }

    unawaited(cancelSignal?.then((_) => cancel()));
    stream.onListen = () async {
      final events = ReceivePort();
      void finish() {
        if (finished.isCompleted) return;
        events.close();
        finished.complete();
        release?.call();
        unawaited(stream.close());
      }

      events.listen((event) {
        if (event == null) {
          if (!completed && !cancelled) {
            stream.addError(
              StateError('The inference worker exited unexpectedly.'),
            );
          }
          finish();
        } else if (event is SendPort) {
          control = event;
          if (cancelled) event.send(true);
        } else if (event == true) {
          completed = true;
        } else if (!cancelled) {
          if (event is int) {
            onSegment?.call(event);
          } else if (event is List<int>) {
            stream.add(event);
          } else {
            completed = true;
            stream.addError(StateError('$event'));
          }
        }
      });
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
              if (modelBytes > 0) {
                reservation = await InferenceRuntime.reserve(
                  modelId: modelPath,
                  memoryBytes: (modelBytes * 1.5).round(),
                );
              }
              if (cancelled) {
                finish();
                return;
              }
              await Isolate.spawn(
                _run,
                (
                  events: events.sendPort,
                  modelPath: modelPath,
                  prompts: prompts,
                  libraryName: Platform.isAndroid ? 'liblingora_ai.so' : null,
                  inferenceThreads:
                      InferenceRuntimeConfiguration.inferenceThreads,
                  contextLength: InferenceRuntimeConfiguration.contextLength,
                  gpuLayers: InferenceRuntimeConfiguration.gpuLayers,
                ),
                onExit: events.sendPort,
                onError: events.sendPort,
              );
              await finished.future;
            } finally {
              await reservation?.release();
            }
          }).catchError((Object error, StackTrace stack) {
            if (!cancelled) stream.addError(error, stack);
            finish();
          }),
        );
      } catch (error, stack) {
        if (!cancelled) stream.addError(error, stack);
        finish();
      }
    };
    stream.onCancel = () {
      cancel();
      return finished.future;
    };
    return stream.stream;
  }

  static Future<void> _run(
    ({
      SendPort events,
      String modelPath,
      TranslationPlan prompts,
      String? libraryName,
      int inferenceThreads,
      int contextLength,
      int gpuLayers,
    })
    args,
  ) async {
    final commands = ReceivePort();
    var cancelled = false;
    final subscription = commands.listen((_) => cancelled = true);
    args.events.send(commands.sendPort);
    try {
      final engine = _NativeEngine(libraryName: args.libraryName);
      await engine.run(
        args.modelPath,
        args.prompts,
        args.events,
        () => cancelled,
        inferenceThreads: args.inferenceThreads,
        contextLength: args.contextLength,
        gpuLayers: args.gpuLayers,
      );
      args.events.send(true);
    } catch (error) {
      args.events.send(error.toString());
    } finally {
      await subscription.cancel();
      commands.close();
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

  Future<void> run(
    String path,
    TranslationPlan prompts,
    SendPort events,
    bool Function() cancelled, {
    required int inferenceThreads,
    required int contextLength,
    required int gpuLayers,
  }) async {
    final load = _library
        .lookupFunction<
          Pointer<Void> Function(Pointer<Utf8>),
          Pointer<Void> Function(Pointer<Utf8>)
        >('lingora_load');
    final loadWithConfig = _library.providesSymbol('lingora_load_with_config')
        ? _library.lookupFunction<
            Pointer<Void> Function(Pointer<Utf8>, Int32, Int32, Int32),
            Pointer<Void> Function(Pointer<Utf8>, int, int, int)
          >('lingora_load_with_config')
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
    final close = _library
        .lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('lingora_close');
    final error = _library
        .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
          'lingora_error',
        );
    final nativePath = path.toNativeUtf8();
    final buffer = calloc<Uint8>(8192);
    var session = nullptr.cast<Void>();
    try {
      session =
          loadWithConfig?.call(
            nativePath,
            inferenceThreads,
            contextLength,
            gpuLayers,
          ) ??
          load(nativePath);
      if (session == nullptr) throw StateError(error().toDartString());
      for (final (index, segment) in prompts.segments.indexed) {
        await Future<void>.delayed(Duration.zero);
        if (cancelled()) return;
        events.send(index + 1);
        final nativePrompt = segment.text.toNativeUtf8();
        try {
          if (begin(session, nativePrompt) != 0) {
            throw StateError(error().toDartString());
          }
        } finally {
          calloc.free(nativePrompt);
        }
        if (segment.before.isNotEmpty) events.send(utf8.encode(segment.before));
        var emitted = false;
        while (!cancelled()) {
          final size = next(session, buffer, 8192);
          if (size == -1) break;
          if (size < -1) throw StateError(error().toDartString());
          if (size > 0) {
            emitted = true;
            events.send(buffer.asTypedList(size).toList());
          }
          await Future<void>.delayed(Duration.zero);
        }
        if (cancelled()) return;
        if (!emitted) throw StateError('第 ${index + 1} 段未生成译文。');
      }
      if (prompts.after.isNotEmpty) events.send(utf8.encode(prompts.after));
    } finally {
      if (session != nullptr) close(session);
      calloc.free(buffer);
      calloc.free(nativePath);
    }
  }
}

extension TranslationText on Stream<List<int>> {
  Stream<String> decodeText() => transform(utf8.decoder);
}
