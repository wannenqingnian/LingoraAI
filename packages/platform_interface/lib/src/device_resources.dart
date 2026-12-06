import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';

enum PerformanceMode { automatic, batterySaver, fast, balanced, highAccuracy }

abstract final class InferenceRuntimeConfiguration {
  static int inferenceThreads = math.min(
    4,
    math.max(1, Platform.numberOfProcessors - 1),
  );
  static int contextLength = 2048;
  static int gpuLayers = 0;
  static int warmTranslationBudgetBytes = 0;

  static void configure(DeviceResourceSnapshot resources) {
    inferenceThreads = resources.inferenceThreads;
    contextLength = resources.contextLength;
    gpuLayers = resources.allowGpuOffload ? 99 : 0;
    warmTranslationBudgetBytes = resources.mode == PerformanceMode.batterySaver
        ? 0
        : resources.recommendedMemoryBudgetBytes;
    _syncNativeExperimentalGpu(gpuLayers > 0);
    InferenceRuntime.configure(resources);
  }

  static void _syncNativeExperimentalGpu(bool enabled) {
    if (!Platform.isAndroid) return;
    try {
      final lib = DynamicLibrary.open('liblingora_ai.so');
      if (lib.providesSymbol('lingora_set_experimental_gpu_enabled')) {
        lib.lookupFunction<Void Function(Int32), void Function(int)>(
          'lingora_set_experimental_gpu_enabled',
        )(enabled ? 1 : 0);
      }
    } on Object {
      // Host tests run without liblingora_ai.so.
    }
  }
}

class DeviceProfile {
  const DeviceProfile({
    required this.architecture,
    required this.cpuCores,
    this.performanceCores = 0,
    required this.hasGpu,
    required this.hasNpu,
    this.gpuDevice = '',
    this.npuDevice = '',
    required this.totalMemoryBytes,
    required this.availableMemoryBytes,
    required this.availableStorageBytes,
    required this.batteryPercent,
    required this.charging,
    required this.thermalStatus,
    required this.osVersion,
    required this.inferenceBackends,
  });

  final String architecture;
  final int cpuCores;
  final int performanceCores;
  final bool hasGpu;
  final bool hasNpu;
  final String gpuDevice;
  final String npuDevice;
  final int totalMemoryBytes;
  final int availableMemoryBytes;
  final int availableStorageBytes;
  final int batteryPercent;
  final bool charging;
  final String thermalStatus;
  final String osVersion;
  final Set<String> inferenceBackends;

  factory DeviceProfile.fromJson(Map<String, dynamic> json) => DeviceProfile(
    architecture: json['architecture'] as String,
    cpuCores: json['cpuCores'] as int,
    performanceCores: (json['performanceCores'] as int?) ?? 0,
    hasGpu: json['hasGpu'] as bool,
    hasNpu: json['hasNpu'] as bool,
    gpuDevice: (json['gpuDevice'] as String?) ?? '',
    npuDevice: (json['npuDevice'] as String?) ?? '',
    totalMemoryBytes: json['totalMemoryBytes'] as int,
    availableMemoryBytes: json['availableMemoryBytes'] as int,
    availableStorageBytes: json['availableStorageBytes'] as int,
    batteryPercent: json['batteryPercent'] as int,
    charging: json['charging'] as bool,
    thermalStatus: json['thermalStatus'] as String,
    osVersion: json['osVersion'] as String,
    inferenceBackends: Set.unmodifiable(
      (json['inferenceBackends'] as List).cast<String>(),
    ),
  );
}

class DeviceResourceSnapshot {
  const DeviceResourceSnapshot({
    required this.mode,
    required this.inferenceThreads,
    required this.contextLength,
    required this.allowGpuOffload,
    required this.ocrFramesPerSecond,
    required this.audioBufferMillis,
    required this.maximumConcurrentTasks,
    required this.modelCacheLimit,
    required this.recommendedMemoryBudgetBytes,
    required this.explanation,
  });

  final PerformanceMode mode;
  final int inferenceThreads;
  final int contextLength;
  final bool allowGpuOffload;
  final double ocrFramesPerSecond;
  final int audioBufferMillis;
  final int maximumConcurrentTasks;
  final int modelCacheLimit;
  final int recommendedMemoryBudgetBytes;
  final String explanation;

  factory DeviceResourceSnapshot.adapt(
    DeviceProfile device,
    PerformanceMode requested, {
    bool experimentalGpu = false,
  }) {
    final mode = requested == PerformanceMode.automatic
        ? _automaticMode(device)
        : requested;
    final thermalHot =
        device.thermalStatus == 'severe' ||
        device.thermalStatus == 'critical' ||
        device.thermalStatus == 'emergency';
    final lowBattery = device.batteryPercent <= 15 && !device.charging;
    final constrained = thermalHot || lowBattery;
    final usableCores = math.max(1, device.cpuCores - 1);
    final perfCores = device.performanceCores > 0
        ? math.min(device.performanceCores, device.cpuCores)
        : math.min(4, usableCores);
    final threads = constrained || mode == PerformanceMode.batterySaver
        ? math.max(1, math.min(2, perfCores))
        : mode == PerformanceMode.fast
        ? (device.performanceCores > 0
              ? math.min(perfCores, 6)
              : math.min(4, usableCores))
        : math.min(device.cpuCores, math.max(2, math.min(perfCores, 4)));
    final memoryGiB = device.totalMemoryBytes / (1024 * 1024 * 1024);
    final memoryReserve = math.max(
      256 * 1024 * 1024,
      (device.totalMemoryBytes * 0.12).round(),
    );
    final memoryBudget = math.max(
      256 * 1024 * 1024,
      device.availableMemoryBytes - memoryReserve,
    );
    final contextLength = switch (mode) {
      PerformanceMode.batterySaver => 1024,
      PerformanceMode.fast => 2048,
      PerformanceMode.balanced => 2048,
      PerformanceMode.highAccuracy => 2048,
      PerformanceMode.automatic => 2048,
    };
    final double fps = constrained || mode == PerformanceMode.batterySaver
        ? 1.5
        : mode == PerformanceMode.fast
        ? 6.0
        : 3.0;
    final audioBuffer = lowBattery ? 1600 : (thermalHot ? 1200 : 800);
    final concurrency = constrained || memoryGiB < 6 ? 1 : 2;
    final allowGpuOffload =
        experimentalGpu && device.hasGpu && mode != PerformanceMode.batterySaver;
    final hasVulkan = device.inferenceBackends.contains('vulkan');
    final hasNnapi = device.inferenceBackends.contains('nnapi');
    final reason = thermalHot
        ? '设备温度较高，已降低线程和识别频率。'
        : lowBattery
        ? '电量较低且未充电，已进入节能推理。'
        : allowGpuOffload && hasVulkan
        ? '已开启实验性 Vulkan GPU 加速与自适应调度。'
        : device.hasNpu || hasNnapi
        ? '文本翻译使用 CPU 大核调度，语音与识图优先使用 NPU/NNAPI。'
        : '已根据 CPU 与内存能力选择推理参数。';
    return DeviceResourceSnapshot(
      mode: mode,
      inferenceThreads: threads,
      contextLength: contextLength,
      allowGpuOffload: allowGpuOffload,
      ocrFramesPerSecond: fps,
      audioBufferMillis: audioBuffer,
      maximumConcurrentTasks: concurrency,
      modelCacheLimit: memoryGiB >= 12 ? 2 : 1,
      recommendedMemoryBudgetBytes: memoryBudget,
      explanation: reason,
    );
  }

  static PerformanceMode _automaticMode(DeviceProfile device) {
    if (device.thermalStatus == 'severe' ||
        device.thermalStatus == 'critical' ||
        device.thermalStatus == 'emergency' ||
        (device.batteryPercent <= 15 && !device.charging)) {
      return PerformanceMode.batterySaver;
    }
    if (device.availableMemoryBytes < 1024 * 1024 * 1024) {
      return PerformanceMode.batterySaver;
    }
    if (device.totalMemoryBytes >= 8 * 1024 * 1024 * 1024 &&
        device.cpuCores >= 6) {
      return PerformanceMode.balanced;
    }
    return PerformanceMode.fast;
  }
}

class DeviceResourceDetector {
  const DeviceResourceDetector();

  static const _channel = MethodChannel('app.lingora/device');

  Future<DeviceProfile> read() async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('当前平台尚未接入设备资源原生桥接。');
    }
    final json = await _channel.invokeMapMethod<String, Object?>('profile');
    if (json == null) throw StateError('设备资源信息不可用。');
    return DeviceProfile.fromJson(json);
  }
}

class ModelInstallState {
  const ModelInstallState({
    required this.modelId,
    required this.installedBytes,
    required this.requiredBytes,
    required this.inUse,
    required this.lastUsed,
  });

  final String modelId;
  final int installedBytes;
  final int requiredBytes;
  final bool inUse;
  final DateTime? lastUsed;

  bool get installed => requiredBytes >= 0 && installedBytes >= requiredBytes;
}

class ModelResourceReservation {
  ModelResourceReservation._({
    required this.modelId,
    required this.memoryBytes,
    required this.release,
  });

  final String modelId;
  final int memoryBytes;
  final Future<void> Function() release;
}

class ModelResourceManager {
  ModelResourceManager({required this.availableMemoryBytes});

  final int availableMemoryBytes;
  final _reservations = <String, int>{};

  int get reservedBytes =>
      _reservations.values.fold(0, (total, bytes) => total + bytes);

  Future<ModelResourceReservation> reserve({
    required String modelId,
    required int memoryBytes,
    Set<String> keepLoaded = const {},
  }) async {
    if (memoryBytes < 0) throw ArgumentError.value(memoryBytes, 'memoryBytes');
    _reservations.removeWhere(
      (id, _) => !keepLoaded.contains(id) && id != modelId,
    );
    final previous = _reservations[modelId] ?? 0;
    final projected = reservedBytes - previous + memoryBytes;
    if (projected > availableMemoryBytes) {
      throw StateError(
        '可用内存不足，需要 ${_mib(memoryBytes)} MiB，'
        '当前可用 ${_mib(availableMemoryBytes)} MiB。',
      );
    }
    _reservations[modelId] = memoryBytes;
    var released = false;
    return ModelResourceReservation._(
      modelId: modelId,
      memoryBytes: memoryBytes,
      release: () async {
        if (released) return;
        released = true;
        _reservations.remove(modelId);
      },
    );
  }

  void release(String modelId) => _reservations.remove(modelId);

  String _mib(int bytes) => (bytes / (1024 * 1024)).round().toString();
}

enum InferenceTaskKind { translation, ocr, asr, tts }

enum InferencePriority { realtime, userInitiated, background }

class InferenceScheduler {
  InferenceScheduler({this.maximumConcurrentTasks = 1});

  final int maximumConcurrentTasks;
  final _queue = <_InferenceQueueEntry>[];
  int _active = 0;
  int _sequence = 0;
  bool _draining = false;

  int get activeTasks => _active;
  int get queuedTasks => _queue.length;

  Future<T> schedule<T>(
    InferenceTaskKind kind,
    Future<T> Function() task, {
    InferencePriority priority = InferencePriority.userInitiated,
  }) {
    final completer = Completer<T>();
    _queue.add(
      _InferenceQueueEntry(
        kind: kind,
        priority: priority,
        sequence: _sequence++,
        run: () async {
          try {
            completer.complete(await task());
          } catch (error, stack) {
            completer.completeError(error, stack);
          }
        },
      ),
    );
    _queue.sort(_InferenceQueueEntry.compare);
    unawaited(_drain());
    return completer.future;
  }

  Future<void> _drain() async {
    if (_draining) return;
    _draining = true;
    try {
      while (_queue.isNotEmpty && _active < maximumConcurrentTasks) {
        final entry = _queue.removeAt(0);
        _active++;
        unawaited(
          entry.run().whenComplete(() {
            _active--;
            unawaited(_drain());
          }),
        );
      }
    } finally {
      _draining = false;
    }
  }
}

final class _InferenceQueueEntry {
  const _InferenceQueueEntry({
    required this.kind,
    required this.priority,
    required this.sequence,
    required this.run,
  });

  final InferenceTaskKind kind;
  final InferencePriority priority;
  final int sequence;
  final Future<void> Function() run;

  static int compare(_InferenceQueueEntry left, _InferenceQueueEntry right) {
    final priority = left.priority.index.compareTo(right.priority.index);
    if (priority != 0) return priority;
    final kind = left.kind.index.compareTo(right.kind.index);
    if (kind != 0) return kind;
    return left.sequence.compareTo(right.sequence);
  }
}

abstract final class InferenceRuntime {
  static InferenceScheduler _scheduler = InferenceScheduler();
  static ModelResourceManager? _resources;

  static void configure(DeviceResourceSnapshot snapshot) {
    _scheduler = InferenceScheduler(
      maximumConcurrentTasks: snapshot.maximumConcurrentTasks,
    );
    _resources = ModelResourceManager(
      availableMemoryBytes: snapshot.recommendedMemoryBudgetBytes,
    );
  }

  static Future<T> schedule<T>(
    InferenceTaskKind kind,
    Future<T> Function() task, {
    InferencePriority priority = InferencePriority.userInitiated,
  }) => _scheduler.schedule(kind, task, priority: priority);

  static Future<ModelResourceReservation?> reserve({
    required String modelId,
    required int memoryBytes,
    Set<String> keepLoaded = const {},
  }) async {
    final resources = _resources;
    if (resources == null) return null;
    return resources.reserve(
      modelId: modelId,
      memoryBytes: memoryBytes,
      keepLoaded: keepLoaded,
    );
  }
}
