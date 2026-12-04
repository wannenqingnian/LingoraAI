import AVFoundation
import Darwin
import Flutter
import ImageIO
import Metal
import Photos
import Speech
import UIKit
import Vision

final class LingoraPlatform: NSObject, AVSpeechSynthesizerDelegate,
  UIImagePickerControllerDelegate, UINavigationControllerDelegate
{
  private let speechSynthesizer = AVSpeechSynthesizer()
  private var pendingUtterances: [ObjectIdentifier: FlutterResult] = [:]
  private var audioRecorder: AVAudioRecorder?
  private var recordingStartedAt: Date?
  private var pendingCameraResult: FlutterResult?
  private var recognitionTask: SFSpeechRecognitionTask?

  func register(messenger: FlutterBinaryMessenger) {
    speechSynthesizer.delegate = self

    let device = FlutterMethodChannel(
      name: "app.lingora/device",
      binaryMessenger: messenger
    )
    device.setMethodCallHandler { [weak self] call, result in
      guard call.method == "profile", let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(self.deviceProfile())
    }

    let permissions = FlutterMethodChannel(
      name: "app.lingora/permissions",
      binaryMessenger: messenger
    )
    permissions.setMethodCallHandler { call, result in
      switch call.method {
      case "requestMicrophone":
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
          DispatchQueue.main.async { result(granted) }
        }
      case "requestCamera":
        AVCaptureDevice.requestAccess(for: .video) { granted in
          DispatchQueue.main.async { result(granted) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let speech = FlutterMethodChannel(
      name: "app.lingora/speech",
      binaryMessenger: messenger
    )
    speech.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(
          FlutterError(
            code: "speech",
            message: "Native speech service is unavailable.",
            details: nil
          )
        )
        return
      }
      let arguments = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "isAvailable":
        result(true)
      case "offlineTtsAvailable":
        let language = arguments["language"] as? String ?? "en"
        result(self.offlineVoiceAvailable(language))
      case "speak":
        self.speak(arguments, result: result)
      case "stopSpeaking":
        self.speechSynthesizer.stopSpeaking(at: .immediate)
        self.completeUtterances()
        result(nil)
      case "startRecording":
        self.startRecording(result)
      case "stopRecording":
        self.stopRecording(result)
      case "recordingActive":
        result(self.audioRecorder?.isRecording == true)
      case "recordedLevel":
        guard let recorder = self.audioRecorder, recorder.isRecording else {
          result(0.0)
          return
        }
        recorder.updateMeters()
        let power = max(
          -60.0,
          min(0.0, Double(recorder.averagePower(forChannel: 0)))
        )
        result(pow(10.0, power / 20.0))
      case "recognizeAppleSpeech", "recognizeSenseVoice":
        self.recognizeSpeech(arguments, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let ocr = FlutterMethodChannel(
      name: "app.lingora/ocr",
      binaryMessenger: messenger
    )
    ocr.setMethodCallHandler { [weak self] call, result in
      guard
        call.method == "recognizePpOcr"
          || call.method == "recognizeVision"
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      let arguments = call.arguments as? [String: Any] ?? [:]
      guard let path = arguments["imagePath"] as? String else {
        result(
          FlutterError(
            code: "ocr",
            message: "Image path is missing.",
            details: nil
          )
        )
        return
      }
      self?.recognizeVision(path: path, result: result)
    }

    let media = FlutterMethodChannel(
      name: "app.lingora/media",
      binaryMessenger: messenger
    )
    media.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(
          FlutterError(
            code: "media",
            message: "Native media service is unavailable.",
            details: nil
          )
        )
        return
      }
      let arguments = call.arguments as? [String: Any] ?? [:]
      if call.method == "captureImage" {
        self.captureImage(result)
        return
      }
      guard let path = arguments["path"] as? String else {
        result(
          FlutterError(
            code: "media",
            message: "Image path is missing.",
            details: nil
          )
        )
        return
      }
      switch call.method {
      case "normalizeImage":
        self.normalizeImage(path: path, result: result)
      case "saveImage":
        self.saveImage(path: path, result: result)
      case "shareImage":
        self.shareImage(path: path, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func deviceProfile() -> [String: Any] {
    var info = utsname()
    uname(&info)
    let architecture = withUnsafePointer(to: &info.machine) {
      $0.withMemoryRebound(to: CChar.self, capacity: 1) {
        String(cString: $0)
      }
    }
    let process = ProcessInfo.processInfo
    let thermal: String
    switch process.thermalState {
    case .nominal: thermal = "nominal"
    case .fair: thermal = "light"
    case .serious: thermal = "severe"
    case .critical: thermal = "critical"
    @unknown default: thermal = "unknown"
    }
    UIDevice.current.isBatteryMonitoringEnabled = true
    let level = UIDevice.current.batteryLevel
    let battery = level < 0 ? 0 : Int((level * 100).rounded())
    let support = try? FileManager.default.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
    let availableStorage =
      (try? support?.resourceValues(
        forKeys: [.volumeAvailableCapacityForImportantUsageKey]
      ).volumeAvailableCapacityForImportantUsage) ?? 0
    return [
      "architecture": architecture,
      "cpuCores": process.processorCount,
      "hasGpu": MTLCreateSystemDefaultDevice() != nil,
      "hasNpu": false,
      "totalMemoryBytes": process.physicalMemory,
      "availableMemoryBytes": os_proc_available_memory(),
      "availableStorageBytes": availableStorage,
      "batteryPercent": battery,
      "charging": UIDevice.current.batteryState == .charging
        || UIDevice.current.batteryState == .full,
      "thermalStatus": thermal,
      "osVersion": "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
      "inferenceBackends": ["cpu", "metal", "llama.cpp"],
    ]
  }

  private func offlineVoiceAvailable(_ language: String) -> Bool {
    let normalized = language
      .replacingOccurrences(of: "_", with: "-")
      .lowercased()
    let prefix =
      normalized.split(separator: "-").first.map(String.init) ?? normalized
    return AVSpeechSynthesisVoice.speechVoices().contains {
      $0.language.lowercased().hasPrefix(prefix)
    }
  }

  private func speak(
    _ arguments: [String: Any],
    result: @escaping FlutterResult
  ) {
    guard let text = arguments["text"] as? String, !text.isEmpty else {
      result(
        FlutterError(code: "tts", message: "No text to speak.", details: nil)
      )
      return
    }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(
        .playback,
        mode: .spokenAudio,
        options: [.duckOthers]
      )
      try session.setActive(true)
    } catch {
      result(
        FlutterError(
          code: "tts",
          message: error.localizedDescription,
          details: nil
        )
      )
      return
    }
    let utterance = AVSpeechUtterance(string: text)
    let language = arguments["language"] as? String ?? "en"
    utterance.voice = AVSpeechSynthesisVoice(language: language)
    let rate = clamped(arguments["rate"] as? Double ?? 1, 0.5, 2)
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(rate)
    utterance.volume = Float(
      clamped(arguments["volume"] as? Double ?? 1, 0, 1)
    )
    pendingUtterances[ObjectIdentifier(utterance)] = result
    speechSynthesizer.speak(utterance)
  }

  private func completeUtterances() {
    let pending = pendingUtterances
    pendingUtterances.removeAll()
    pending.values.forEach { $0(nil) }
  }

  func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer,
    didFinish utterance: AVSpeechUtterance
  ) {
    pendingUtterances.removeValue(forKey: ObjectIdentifier(utterance))?(nil)
  }

  func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer,
    didCancel utterance: AVSpeechUtterance
  ) {
    pendingUtterances.removeValue(forKey: ObjectIdentifier(utterance))?(nil)
  }

  private func startRecording(_ result: @escaping FlutterResult) {
    guard audioRecorder?.isRecording != true else {
      result(
        FlutterError(
          code: "recording",
          message: "Recording is already active.",
          details: nil
        )
      )
      return
    }
    AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
      guard granted else {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "permission",
              message: "Microphone permission denied.",
              details: nil
            )
          )
        }
        return
      }
      do {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
        try session.setActive(true)
        let cache = try FileManager.default.url(
          for: .cachesDirectory,
          in: .userDomainMask,
          appropriateFor: nil,
          create: true
        ).appendingPathComponent("speech-recordings", isDirectory: true)
        try FileManager.default.createDirectory(
          at: cache,
          withIntermediateDirectories: true
        )
        let output = cache
          .appendingPathComponent(UUID().uuidString)
          .appendingPathExtension("m4a")
        let recorder = try AVAudioRecorder(
          url: output,
          settings: [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
          ]
        )
        recorder.isMeteringEnabled = true
        guard recorder.record() else {
          throw NSError(
            domain: "Lingora",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Could not start recording."]
          )
        }
        DispatchQueue.main.async {
          self?.audioRecorder = recorder
          self?.recordingStartedAt = Date()
          result(nil)
        }
      } catch {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "recording",
              message: error.localizedDescription,
              details: nil
            )
          )
        }
      }
    }
  }

  private func stopRecording(_ result: @escaping FlutterResult) {
    guard let recorder = audioRecorder else {
      result(
        FlutterError(
          code: "recording",
          message: "No recording is active.",
          details: nil
        )
      )
      return
    }
    let duration = recordingStartedAt.map {
      Date().timeIntervalSince($0)
    } ?? 0
    recorder.stop()
    audioRecorder = nil
    recordingStartedAt = nil
    try? AVAudioSession.sharedInstance().setActive(
      false,
      options: .notifyOthersOnDeactivation
    )
    let attributes = try? FileManager.default.attributesOfItem(
      atPath: recorder.url.path
    )
    let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    result([
      "path": recorder.url.path,
      "sampleRate": 16000,
      "durationMillis": Int(duration * 1000),
      "bytes": size,
      "automaticStop": false,
    ])
  }

  private func recognizeSpeech(
    _ arguments: [String: Any],
    result: @escaping FlutterResult
  ) {
    guard let path = arguments["audioPath"] as? String else {
      result(
        FlutterError(code: "asr", message: "Audio path is missing.", details: nil)
      )
      return
    }
    SFSpeechRecognizer.requestAuthorization { status in
      guard status == .authorized else {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "asr",
              message: "Speech recognition permission denied.",
              details: nil
            )
          )
        }
        return
      }
      let requested = arguments["language"] as? String ?? "en"
      let locale = Locale(identifier: requested == "auto" ? "en-US" : requested)
      guard let recognizer = SFSpeechRecognizer(locale: locale) else {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "asr",
              message: "No speech recognizer is available for this language.",
              details: nil
            )
          )
        }
        return
      }
      guard recognizer.supportsOnDeviceRecognition else {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "asr",
              message: "No verified on-device recognizer is installed.",
              details: nil
            )
          )
        }
        return
      }
      let request = SFSpeechURLRecognitionRequest(
        url: URL(fileURLWithPath: path)
      )
      request.requiresOnDeviceRecognition = true
      request.shouldReportPartialResults = false
      self.recognitionTask?.cancel()
      self.recognitionTask = recognizer.recognitionTask(with: request) {
        speechResult, error in
        if let error {
          DispatchQueue.main.async {
            result(
              FlutterError(
                code: "asr",
                message: error.localizedDescription,
                details: nil
              )
            )
          }
          return
        }
        guard let speechResult, speechResult.isFinal else {
          return
        }
        let text = speechResult.bestTranscription.formattedString
        DispatchQueue.main.async {
          result(
            text.isEmpty
              ? FlutterError(
                code: "asr",
                message: "No speech was recognized.",
                details: nil
              )
              : ["text": text]
          )
        }
      }
    }
  }

  private func recognizeVision(
    path: String,
    result: @escaping FlutterResult
  ) {
    guard
      let image = UIImage(contentsOfFile: path),
      let cgImage = image.cgImage
    else {
      result(
        FlutterError(
          code: "ocr",
          message: "Could not decode the image.",
          details: nil
        )
      )
      return
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.recognitionLanguages = [
      "zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR",
    ]
    let handler = VNImageRequestHandler(
      cgImage: cgImage,
      orientation: cgImageOrientation(image.imageOrientation),
      options: [:]
    )
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try handler.perform([request])
        let observations = (request.results ?? []).sorted {
          if abs($0.boundingBox.midY - $1.boundingBox.midY) > 0.015 {
            return $0.boundingBox.midY > $1.boundingBox.midY
          }
          return $0.boundingBox.minX < $1.boundingBox.minX
        }
        let width = cgImage.width
        let height = cgImage.height
        var lines: [[String: Any]] = []
        for (index, observation) in observations.enumerated() {
          guard let candidate = observation.topCandidates(1).first else {
            continue
          }
          let box = observation.boundingBox
          let left = box.minX * CGFloat(width)
          let right = box.maxX * CGFloat(width)
          let top = (1 - box.maxY) * CGFloat(height)
          let bottom = (1 - box.minY) * CGFloat(height)
          let text = candidate.string
          lines.append([
            "id": "vision-\(index)",
            "text": text,
            "language": "auto",
            "confidence": Double(candidate.confidence),
            "background": "#FFFFFF",
            "points": [
              ["x": left, "y": top],
              ["x": right, "y": top],
              ["x": right, "y": bottom],
              ["x": left, "y": bottom],
            ],
            "angle": 0.0,
            "readingOrder": index,
            "paragraph": 0,
            "textDirection": isRightToLeft(text) ? "rtl" : "ltr",
          ])
        }
        let payload: [String: Any] = [
          "width": width,
          "height": height,
          "lines": lines,
          "modelFamily": "Apple Vision",
          "modelVersion": UIDevice.current.systemVersion,
          "engine": "Vision",
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        guard let json = String(data: data, encoding: .utf8) else {
          throw NSError(domain: "Lingora", code: 2)
        }
        DispatchQueue.main.async { result(json) }
      } catch {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "ocr",
              message: error.localizedDescription,
              details: nil
            )
          )
        }
      }
    }
  }

  private func captureImage(_ result: @escaping FlutterResult) {
    guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
      result(
        FlutterError(code: "camera", message: "Camera is unavailable.", details: nil)
      )
      return
    }
    guard let presenter = topViewController() else {
      result(
        FlutterError(
          code: "camera",
          message: "Could not present the camera.",
          details: nil
        )
      )
      return
    }
    pendingCameraResult = result
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.cameraCaptureMode = .photo
    picker.delegate = self
    presenter.present(picker, animated: true)
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true)
    pendingCameraResult?(
      FlutterError(
        code: "camera_cancelled",
        message: "Camera cancelled.",
        details: nil
      )
    )
    pendingCameraResult = nil
  }

  func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [
      UIImagePickerController.InfoKey: Any
    ]
  ) {
    picker.dismiss(animated: true)
    guard let image = info[.originalImage] as? UIImage else {
      pendingCameraResult?(
        FlutterError(
          code: "camera",
          message: "Camera returned no image.",
          details: nil
        )
      )
      pendingCameraResult = nil
      return
    }
    writeNormalizedImage(image) { outcome in
      DispatchQueue.main.async {
        self.pendingCameraResult?(outcome)
        self.pendingCameraResult = nil
      }
    }
  }

  private func normalizeImage(
    path: String,
    result: @escaping FlutterResult
  ) {
    guard let image = UIImage(contentsOfFile: path) else {
      result(
        FlutterError(
          code: "image",
          message: "Could not decode the image.",
          details: nil
        )
      )
      return
    }
    writeNormalizedImage(image) { outcome in
      DispatchQueue.main.async { result(outcome) }
    }
  }

  private func writeNormalizedImage(
    _ image: UIImage,
    completion: @escaping (Any?) -> Void
  ) {
    let maximum: CGFloat = 2048
    let scale = min(1, maximum / max(image.size.width, image.size.height))
    let size = CGSize(
      width: image.size.width * scale,
      height: image.size.height * scale
    )
    let normalized = UIGraphicsImageRenderer(size: size).image { _ in
      image.draw(in: CGRect(origin: .zero, size: size))
    }
    guard let data = normalized.pngData() else {
      completion(
        FlutterError(
          code: "image",
          message: "Could not normalize the image.",
          details: nil
        )
      )
      return
    }
    do {
      let directory = try FileManager.default.url(
        for: .cachesDirectory,
        in: .userDomainMask,
        appropriateFor: nil,
        create: true
      ).appendingPathComponent("ocr-images", isDirectory: true)
      try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
      )
      let output = directory
        .appendingPathComponent(UUID().uuidString)
        .appendingPathExtension("png")
      try data.write(to: output, options: .atomic)
      completion(output.path)
    } catch {
      completion(
        FlutterError(
          code: "image",
          message: error.localizedDescription,
          details: nil
        )
      )
    }
  }

  private func saveImage(path: String, result: @escaping FlutterResult) {
    guard let image = UIImage(contentsOfFile: path) else {
      result(
        FlutterError(
          code: "save_image",
          message: "Image file is unavailable.",
          details: nil
        )
      )
      return
    }
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "save_image",
              message: "Photo permission denied.",
              details: nil
            )
          )
        }
        return
      }
      PHPhotoLibrary.shared().performChanges {
        PHAssetChangeRequest.creationRequestForAsset(from: image)
      } completionHandler: { success, error in
        DispatchQueue.main.async {
          if success {
            result(nil)
          } else {
            result(
              FlutterError(
                code: "save_image",
                message: error?.localizedDescription
                  ?? "Could not save the image.",
                details: nil
              )
            )
          }
        }
      }
    }
  }

  private func shareImage(path: String, result: @escaping FlutterResult) {
    guard let presenter = topViewController() else {
      result(
        FlutterError(
          code: "share_image",
          message: "No view controller is available.",
          details: nil
        )
      )
      return
    }
    let controller = UIActivityViewController(
      activityItems: [URL(fileURLWithPath: path)],
      applicationActivities: nil
    )
    if let popover = controller.popoverPresentationController {
      popover.sourceView = presenter.view
      popover.sourceRect = CGRect(
        x: presenter.view.bounds.midX,
        y: presenter.view.bounds.midY,
        width: 1,
        height: 1
      )
    }
    presenter.present(controller, animated: true) { result(nil) }
  }

  private func topViewController() -> UIViewController? {
    let scene = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
    var controller = scene?.windows.first { $0.isKeyWindow }?.rootViewController
    while let presented = controller?.presentedViewController {
      controller = presented
    }
    return controller
  }

  private func cgImageOrientation(
    _ orientation: UIImage.Orientation
  ) -> CGImagePropertyOrientation {
    switch orientation {
    case .up: return .up
    case .down: return .down
    case .left: return .left
    case .right: return .right
    case .upMirrored: return .upMirrored
    case .downMirrored: return .downMirrored
    case .leftMirrored: return .leftMirrored
    case .rightMirrored: return .rightMirrored
    @unknown default: return .up
    }
  }

  private func isRightToLeft(_ text: String) -> Bool {
    text.unicodeScalars.contains {
      (0x0590...0x08FF).contains(Int($0.value))
    }
  }

  private func clamped(
    _ value: Double,
    _ minimum: Double,
    _ maximum: Double
  ) -> Double {
    min(maximum, max(minimum, value))
  }
}
