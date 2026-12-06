/// Configuration for §9.3 audio preprocessing and Bluetooth routing.
class AudioPreprocessingConfig {
  const AudioPreprocessingConfig({
    this.aecEnabled = true,
    this.gtcrnDenoiseEnabled = true,
    this.punctuationEnabled = true,
    this.preferBluetoothHeadset = true,
  });

  final bool aecEnabled;
  final bool gtcrnDenoiseEnabled;
  final bool punctuationEnabled;
  final bool preferBluetoothHeadset;

  AudioPreprocessingConfig copyWith({
    bool? aecEnabled,
    bool? gtcrnDenoiseEnabled,
    bool? punctuationEnabled,
    bool? preferBluetoothHeadset,
  }) => AudioPreprocessingConfig(
    aecEnabled: aecEnabled ?? this.aecEnabled,
    gtcrnDenoiseEnabled: gtcrnDenoiseEnabled ?? this.gtcrnDenoiseEnabled,
    punctuationEnabled: punctuationEnabled ?? this.punctuationEnabled,
    preferBluetoothHeadset:
        preferBluetoothHeadset ?? this.preferBluetoothHeadset,
  );
}

/// Live snapshot of the platform audio route and hardware DSP capabilities.
class AudioRouteState {
  const AudioRouteState({
    required this.bluetoothConnected,
    required this.bluetoothDeviceName,
    required this.activeRoute,
    required this.aecAvailable,
    required this.nsAvailable,
    required this.aecEnabled,
    required this.preferBluetooth,
  });

  const AudioRouteState.fallback()
    : bluetoothConnected = false,
      bluetoothDeviceName = '',
      activeRoute = 'builtin',
      aecAvailable = false,
      nsAvailable = false,
      aecEnabled = false,
      preferBluetooth = false;

  factory AudioRouteState.fromMap(Map<Object?, Object?> map) => AudioRouteState(
    bluetoothConnected: map['bluetoothConnected'] == true,
    bluetoothDeviceName: (map['bluetoothDeviceName'] as String?) ?? '',
    activeRoute: (map['activeRoute'] as String?) ?? 'builtin',
    aecAvailable: map['aecAvailable'] == true,
    nsAvailable: map['nsAvailable'] == true,
    aecEnabled: map['aecEnabled'] == true,
    preferBluetooth: map['preferBluetooth'] == true,
  );

  final bool bluetoothConnected;
  final String bluetoothDeviceName;
  final String activeRoute;
  final bool aecAvailable;
  final bool nsAvailable;
  final bool aecEnabled;
  final bool preferBluetooth;
}

/// Lightweight deterministic punctuation normalizer used only when an offline
/// CT-Transformer punctuation model has not been downloaded yet.
abstract final class PunctuationNormalizer {
  static final _terminalPunct = RegExp(r'[。！？!?\.…]$');
  static final _cjk = RegExp(r'[\u4e00-\u9fff]');

  static String ensureTerminalPunctuation(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty || _terminalPunct.hasMatch(trimmed)) return trimmed;
    final hasCjk = _cjk.hasMatch(trimmed);
    return hasCjk ? '$trimmed。' : '$trimmed.';
  }
}
