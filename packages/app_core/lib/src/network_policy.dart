import 'package:flutter/services.dart';

final class NetworkBlockedException implements Exception {
  const NetworkBlockedException();

  @override
  String toString() => '严格离线模式已开启，网络请求已阻止。';
}

abstract final class NetworkPolicy {
  static var strictOffline = false;
  static Future<bool> Function()? readWifiOnlyDownloads;
  static const _network = MethodChannel('app.lingora/network');

  static void requireNetwork(String operation) {
    assert(operation.isNotEmpty);
    if (strictOffline) throw NetworkBlockedException();
  }

  static Future<void> requireWifi() async {
    if (await _network.invokeMethod<bool>('usesWifi') != true) {
      throw const WifiDownloadRequired();
    }
  }
}

final class WifiDownloadRequired implements Exception {
  const WifiDownloadRequired();

  @override
  String toString() => '模型仅允许通过 Wi‑Fi 下载。连接 Wi‑Fi 后可继续。';
}
