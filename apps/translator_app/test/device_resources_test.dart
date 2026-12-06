import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_interface/platform_interface.dart';

void main() {
  const powerful = DeviceProfile(
    architecture: 'arm64-v8a',
    cpuCores: 8,
    hasGpu: true,
    hasNpu: false,
    totalMemoryBytes: 12 * 1024 * 1024 * 1024,
    availableMemoryBytes: 6 * 1024 * 1024 * 1024,
    availableStorageBytes: 20 * 1024 * 1024 * 1024,
    batteryPercent: 80,
    charging: false,
    thermalStatus: 'nominal',
    osVersion: 'Android 16',
    inferenceBackends: {'cpu', 'llama.cpp', 'onnxruntime'},
  );

  test('automatic mode adapts threads and context to device capacity', () {
    final resources = DeviceResourceSnapshot.adapt(
      powerful,
      PerformanceMode.automatic,
    );
    expect(resources.mode, PerformanceMode.balanced);
    expect(resources.inferenceThreads, inInclusiveRange(2, 4));
    expect(resources.contextLength, 2048);
    expect(resources.modelCacheLimit, 2);
  });

  test('big.LITTLE profile caps default threads to performance cores', () {
    const bigLittle = DeviceProfile(
      architecture: 'arm64-v8a',
      cpuCores: 8,
      performanceCores: 3,
      hasGpu: true,
      hasNpu: false,
      totalMemoryBytes: 8 * 1024 * 1024 * 1024,
      availableMemoryBytes: 3 * 1024 * 1024 * 1024,
      availableStorageBytes: 20 * 1024 * 1024 * 1024,
      batteryPercent: 90,
      charging: false,
      thermalStatus: 'nominal',
      osVersion: 'Android 15',
      inferenceBackends: {'cpu', 'llama.cpp'},
    );
    final resources = DeviceResourceSnapshot.adapt(
      bigLittle,
      PerformanceMode.automatic,
    );
    expect(resources.inferenceThreads, 3);
    expect(resources.contextLength, 2048);
    expect(resources.recommendedMemoryBudgetBytes, greaterThan(1024 * 1024 * 1024));
  });

  test('low battery forces serial battery-saver inference', () {
    const constrained = DeviceProfile(
      architecture: 'arm64-v8a',
      cpuCores: 8,
      hasGpu: true,
      hasNpu: true,
      totalMemoryBytes: 12 * 1024 * 1024 * 1024,
      availableMemoryBytes: 4 * 1024 * 1024 * 1024,
      availableStorageBytes: 20 * 1024 * 1024 * 1024,
      batteryPercent: 10,
      charging: false,
      thermalStatus: 'nominal',
      osVersion: 'Android 16',
      inferenceBackends: {'cpu'},
    );
    final resources = DeviceResourceSnapshot.adapt(
      constrained,
      PerformanceMode.automatic,
    );
    expect(resources.mode, PerformanceMode.batterySaver);
    expect(resources.allowGpuOffload, isFalse);
    expect(resources.maximumConcurrentTasks, 1);
    expect(resources.audioBufferMillis, 1600);
  });

  test(
    'resource manager rejects overcommit and releases reservations',
    () async {
      final manager = ModelResourceManager(
        availableMemoryBytes: 100 * 1024 * 1024,
      );
      final reservation = await manager.reserve(
        modelId: 'mt',
        memoryBytes: 80 * 1024 * 1024,
      );
      expect(manager.reservedBytes, 80 * 1024 * 1024);
      expect(
        () => manager.reserve(
          modelId: 'ocr',
          memoryBytes: 40 * 1024 * 1024,
          keepLoaded: {'mt'},
        ),
        throwsA(isA<StateError>()),
      );
      await reservation.release();
      expect(manager.reservedBytes, 0);
    },
  );

  test('scheduler executes higher priority work first one at a time', () async {
    final scheduler = InferenceScheduler(maximumConcurrentTasks: 1);
    final order = <String>[];
    var active = 0;
    var peak = 0;

    Future<void> perform(String name) async {
      active++;
      peak = active > peak ? active : peak;
      order.add(name);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      active--;
    }

    final first = scheduler.schedule(
      InferenceTaskKind.translation,
      () => perform('first'),
      priority: InferencePriority.userInitiated,
    );
    final background = scheduler.schedule(
      InferenceTaskKind.ocr,
      () => perform('background'),
      priority: InferencePriority.background,
    );
    final realtime = scheduler.schedule(
      InferenceTaskKind.asr,
      () => perform('realtime'),
      priority: InferencePriority.realtime,
    );

    await Future.wait([first, background, realtime]);
    expect(peak, 1);
    expect(order, ['first', 'realtime', 'background']);
    expect(scheduler.activeTasks, 0);
    expect(scheduler.queuedTasks, 0);
  });

  test('parses GPU and NPU capabilities and configures offload layers', () {
    final profile = DeviceProfile.fromJson({
      'architecture': 'arm64-v8a',
      'cpuCores': 8,
      'performanceCores': 4,
      'hasGpu': true,
      'hasNpu': true,
      'gpuDevice': 'Adreno (TM) 750',
      'npuDevice': 'qti-dsp',
      'totalMemoryBytes': 12 * 1024 * 1024 * 1024,
      'availableMemoryBytes': 6 * 1024 * 1024 * 1024,
      'availableStorageBytes': 20 * 1024 * 1024 * 1024,
      'batteryPercent': 90,
      'charging': false,
      'thermalStatus': 'nominal',
      'osVersion': 'Android 16',
      'inferenceBackends': ['cpu', 'llama.cpp', 'vulkan', 'nnapi', 'npu'],
    });
    expect(profile.gpuDevice, 'Adreno (TM) 750');
    expect(profile.npuDevice, 'qti-dsp');
    final defaultResources = DeviceResourceSnapshot.adapt(
      profile,
      PerformanceMode.automatic,
    );
    expect(defaultResources.allowGpuOffload, isFalse);
    InferenceRuntimeConfiguration.configure(defaultResources);
    expect(InferenceRuntimeConfiguration.gpuLayers, 0);

    final experimental = DeviceResourceSnapshot.adapt(
      profile,
      PerformanceMode.automatic,
      experimentalGpu: true,
    );
    expect(experimental.allowGpuOffload, isTrue);
    InferenceRuntimeConfiguration.configure(experimental);
    expect(InferenceRuntimeConfiguration.gpuLayers, 99);

    final saver = DeviceResourceSnapshot.adapt(
      profile,
      PerformanceMode.batterySaver,
      experimentalGpu: true,
    );
    expect(saver.allowGpuOffload, isFalse);
    InferenceRuntimeConfiguration.configure(saver);
    expect(InferenceRuntimeConfiguration.gpuLayers, 0);
  });
}
