import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let lingoraPlatform = LingoraPlatform()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let modelStorage = FlutterMethodChannel(
      name: "app.lingora/model_storage",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    modelStorage.setMethodCallHandler { call, result in
      guard call.method == "availableBytes" else {
        result(FlutterMethodNotImplemented)
        return
      }
      do {
        let files = FileManager.default
        let support = try files.url(
          for: .applicationSupportDirectory, in: .userDomainMask,
          appropriateFor: nil, create: true
        )
        var staging = support.appendingPathComponent("model-downloads", isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try staging.setResourceValues(values)
        result(try staging.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity)
      } catch {
        result(FlutterError(
          code: "model_storage", message: "Could not prepare model storage.", details: nil
        ))
      }
    }
    let history = FlutterMethodChannel(
      name: "app.lingora/history",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    history.setMethodCallHandler { call, result in
      guard call.method == "localHistoryDirectory" else {
        result(FlutterMethodNotImplemented)
        return
      }
      do {
        let files = FileManager.default
        let support = try files.url(
          for: .applicationSupportDirectory,
          in: .userDomainMask,
          appropriateFor: nil,
          create: true
        )
        var directory = support.appendingPathComponent("history", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        result(directory.path)
      } catch {
        result(FlutterError(
          code: "history_path", message: "Could not prepare local history storage.", details: nil
        ))
      }
    }
    lingoraPlatform.register(
      messenger: engineBridge.applicationRegistrar.messenger()
    )
  }
}
