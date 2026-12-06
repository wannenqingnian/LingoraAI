package app.lingora.lingora_ai

import android.Manifest
import android.app.ActivityManager
import android.media.AudioManager
import android.content.pm.PackageManager
import android.os.Build
import android.content.IntentFilter
import android.os.StatFs
import android.media.AudioFormat
import android.media.AudioAttributes
import android.media.AudioRecord
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.BatteryManager
import android.os.PowerManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.os.Handler
import android.content.Intent
import android.content.ContentValues
import android.content.ComponentName
import android.content.ServiceConnection
import android.os.IBinder
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.Environment
import android.provider.MediaStore
import android.os.Bundle
import androidx.core.content.FileProvider
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private external fun nativeWarmupSenseVoice(
        modelPath: String,
        tokensPath: String,
        language: String,
    ): Boolean

    private external fun nativeReleaseSpeechCache()

    private external fun nativeRecognizeSenseVoice(
        modelPath: String,
        tokensPath: String,
        audioPath: String,
        language: String,
    ): String?

    private external fun nativeSpeechError(): String

    private external fun nativeCreateVad(
        modelPath: String,
        threshold: Float,
        minimumSilenceSeconds: Float,
        minimumSpeechSeconds: Float,
        windowSize: Int,
    ): Long

    private external fun nativeVadAccept(
        handle: Long,
        audio: ShortArray,
        length: Int,
    ): Int

    private external fun nativeDestroyVad(handle: Long)

    private external fun nativeDenoiseGtcrn(
        modelPath: String,
        inputPcmPath: String,
        outputPcmPath: String,
    ): Boolean

    private external fun nativeRestorePunctuation(
        modelPath: String,
        text: String,
    ): String?

    private external fun nativeRecognizePpOcr(
        detectorPath: String,
        recognizerPath: String,
        classifierPath: String,
        imagePath: String,
    ): String?

    private external fun nativeOcrError(): String

    private external fun nativeSynthesizeSherpaTts(
        modelPath: String,
        tokensPath: String,
        lexiconPath: String,
        dataDir: String,
        ruleFsts: String,
        supertonicLanguage: String,
        text: String,
        outputPath: String,
        speakerId: Int,
        speed: Float,
    ): Boolean

    private external fun nativeTtsError(): String

    private external fun nativeHardwareReport(): String

    companion object {
        init {
            System.loadLibrary("lingora_ai")
        }
    }

    private val permissionRequestCode = 4401
    private val cameraPermissionRequestCode = 4402
    private val cameraCaptureRequestCode = 4403
    private val modelPickerRequestCode = 4404
    private var pendingPermission: MethodChannel.Result? = null
    private var pendingCameraPermission: MethodChannel.Result? = null
    private var pendingCameraResult: MethodChannel.Result? = null
    private var pendingCameraFile: File? = null
    private var pendingModelResult: MethodChannel.Result? = null
    private var downloadConnection: ServiceConnection? = null
    private val recorderExecutor = Executors.newSingleThreadExecutor()
    private var liveCamera: LiveCamera? = null
    private var streamingSpeech: StreamingSpeechCapture? = null
    private lateinit var audioRouteController: AudioRouteController
    private var recording = false
    private var recordingPath: String? = null
    private var recordingStartedAt = 0L
    private var recordingAutoStopped = false
    private var recordingSpeechDetected = false
    private var vadHandle = 0L
    @Volatile
    private var recordingLevel = 0.0
    @Volatile
    private var recordingPeakLevel = 0.0
    private var tts: TextToSpeech? = null
    private var ttsInitialization: CompletableFuture<Boolean>? = null
    private var waitingForTts: MethodChannel.Result? = null
    private val ttsHandler by lazy { Handler(mainLooper) }
    private var localTtsPlayer: MediaPlayer? = null
    private var pendingLocalTts: MethodChannel.Result? = null
    private var localTtsFocusHeld = false
    private val localTtsFocusListener =
        AudioManager.OnAudioFocusChangeListener {
            val pending = pendingLocalTts
            pendingLocalTts = null
            localTtsPlayer?.stop()
            localTtsPlayer?.release()
            localTtsPlayer = null
            abandonLocalTtsFocus()
            if (pending != null) {
                pending.error("tts", "语音播放被其他音频中断。", null)
            }
        }
    private val pendingUtterances =
        ConcurrentHashMap<String, MethodChannel.Result>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val preview = LiveCamera(this, flutterEngine.renderer, recorderExecutor)
        liveCamera = preview
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.lingora/live_camera",
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        check(checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
                            "请先允许使用相机。"
                        }
                        preview.start(result)
                    }
                    "snapshot" -> preview.snapshot(result)
                    "stop" -> {
                        preview.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("camera", error.message ?: "相机取景失败。", null)
            }
        }
        val backgroundDownloads = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.lingora/model_download_background",
        )
        backgroundDownloads.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> bindDownloadService(backgroundDownloads, result)
                "stop" -> {
                    releaseDownloadService()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.lingora/network",
        ).setMethodCallHandler { call, result ->
            if (call.method == "usesWifi") {
                val connectivity = getSystemService(ConnectivityManager::class.java)
                val capabilities = connectivity?.getNetworkCapabilities(connectivity.activeNetwork)
                result.success(
                    capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true &&
                        !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR),
                )
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.lingora/model_storage",
        ).setMethodCallHandler { call, result ->
            if (call.method == "availableBytes") {
                result.success(StatFs(filesDir.path).availableBytes)
            } else if (call.method == "pickModelFile") {
                pickModelFile(result)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.lingora/device",
        ).setMethodCallHandler { call, result ->
            if (call.method == "profile") {
                result.success(deviceProfile())
            } else {
                result.notImplemented()
            }
        }
        initializeSystemTts()
        audioRouteController = AudioRouteController(this)
        val speechCapture = StreamingSpeechCapture(
            this,
            { recording || recordingPath != null },
            audioRouteController,
        )
        streamingSpeech = speechCapture
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.lingora/streaming_speech",
        ).setStreamHandler(speechCapture)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.lingora/speech",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> result.success(
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.M,
                )
                "startRecording" -> startRecording(
                    call.argument<String>("vadModelPath"),
                    result,
                )
                "stopRecording" -> stopRecording(result)
                "stopStreamingRecognition" -> {
                    speechCapture.stop()
                    result.success(null)
                }
                "recordedLevel" -> result.success(recordingLevel)
                "recordingActive" -> result.success(recording)
                "warmupSenseVoice" -> warmupSenseVoice(
                    call.argument<String>("modelPath"),
                    call.argument<String>("tokensPath"),
                    call.argument<String>("language"),
                    result,
                )
                "recognizeSenseVoice" -> recognizeSenseVoice(
                    call.argument<String>("modelPath"),
                    call.argument<String>("tokensPath"),
                    call.argument<String>("audioPath"),
                    call.argument<String>("language"),
                    result,
                )
                "offlineTtsAvailable" -> systemTtsReady().thenAccept { ready ->
                    result.success(ready && offlineTtsAvailable(call.argument<String>("language")))
                }
                "speak" -> speak(
                    call.argument<String>("text"),
                    call.argument<String>("language"),
                    call.argument<Double>("rate") ?: 1.0,
                    call.argument<Double>("volume") ?: 1.0,
                    call.argument<String>("ttsModelPath"),
                    call.argument<String>("ttsTokensPath"),
                    call.argument<String>("ttsLexiconPath"),
                    call.argument<String>("ttsDataDir"),
                    call.argument<String>("ttsRuleFsts"),
                    call.argument<Boolean>("ttsSupertonic") == true,
                    call.argument<Int>("ttsSpeakerId") ?: 0,
                    result,
                )
                "stopSpeaking" -> stopSpeaking(result)
                "denoiseAudio" -> {
                    val modelPath = call.argument<String>("modelPath")
                    val inputPcmPath = call.argument<String>("inputPcmPath")
                    val outputPcmPath = call.argument<String>("outputPcmPath")
                    if (modelPath.isNullOrBlank() || inputPcmPath.isNullOrBlank() || outputPcmPath.isNullOrBlank()) {
                        result.error("denoise", "缺少 GTCRN 降噪参数。", null)
                        return@setMethodCallHandler
                    }
                    recorderExecutor.execute {
                        val ok = nativeDenoiseGtcrn(modelPath, inputPcmPath, outputPcmPath)
                        runOnUiThread {
                            if (ok) {
                                result.success(true)
                            } else {
                                result.error(
                                    "denoise",
                                    nativeSpeechError().ifBlank { "GTCRN 音频降噪失败。" },
                                    null,
                                )
                            }
                        }
                    }
                }
                "restorePunctuation" -> {
                    val modelPath = call.argument<String>("modelPath")
                    val text = call.argument<String>("text") ?: ""
                    if (modelPath.isNullOrBlank()) {
                        result.error("punctuation", "缺少标点恢复模型路径。", null)
                        return@setMethodCallHandler
                    }
                    recorderExecutor.execute {
                        val restored = nativeRestorePunctuation(modelPath, text)
                        runOnUiThread {
                            if (restored != null) {
                                result.success(restored)
                            } else {
                                result.error(
                                    "punctuation",
                                    nativeSpeechError().ifBlank { "离线标点恢复失败。" },
                                    null,
                                )
                            }
                        }
                    }
                }
                "audioRouteStatus" -> result.success(audioRouteController.routeStatus())
                "configureAudioPreprocessing" -> {
                    val aec = call.argument<Boolean>("aecEnabled") ?: true
                    val bluetooth = call.argument<Boolean>("preferBluetooth") ?: true
                    result.success(audioRouteController.configure(aec, bluetooth))
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.lingora/permissions",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestMicrophone" -> requestMicrophone(result)
                "requestCamera" -> requestCamera(result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.lingora/media",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "captureImage" -> captureImage(result)
                "normalizeImage" -> normalizeImage(
                    call.argument<String>("path"),
                    result,
                )
                "saveImage" -> saveImage(
                    call.argument<String>("path"),
                    result,
                )
                "shareImage" -> shareImage(
                    call.argument<String>("path"),
                    result,
                )
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.lingora/ocr",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "recognizePpOcr" -> recognizePpOcr(
                    call.argument<String>("detectorPath"),
                    call.argument<String>("recognizerPath"),
                    call.argument<String>("classifierPath") ?: "",
                    call.argument<String>("imagePath"),
                    result,
                )
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.lingora/image_proc",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openCvAvailable" -> result.success(OpenCvImageProcessor.ensureInitialized())
                "inpaintRegions" -> {
                    val imagePath = call.argument<String>("imagePath")
                    val outputPath = call.argument<String>("outputPath")
                    val rawPolygons = call.argument<List<List<List<Number>>>>("polygons")
                    val radius = call.argument<Number>("radius")?.toDouble() ?: 5.0
                    val dilatePx = call.argument<Number>("dilatePx")?.toInt() ?: 8
                    if (imagePath.isNullOrBlank() || outputPath.isNullOrBlank() || rawPolygons == null) {
                        result.error("INVALID_ARGS", "Missing inpainting arguments.", null)
                        return@setMethodCallHandler
                    }
                    val polygons = rawPolygons.map { poly ->
                        poly.mapNotNull { pt ->
                            if (pt.size >= 2) pt[0].toDouble() to pt[1].toDouble() else null
                        }
                    }
                    Thread {
                        try {
                            val written = OpenCvImageProcessor.inpaintTextRegions(
                                imagePath = imagePath,
                                polygons = polygons,
                                outputPath = outputPath,
                                radius = radius,
                                dilatePx = dilatePx,
                            )
                            runOnUiThread { result.success(written) }
                        } catch (error: Throwable) {
                            runOnUiThread {
                                result.error(
                                    "OPENCV_INPAINT_FAILED",
                                    error.message ?: "OpenCV inpainting failed.",
                                    null,
                                )
                            }
                        }
                    }.start()
                }
                "enhanceForOcr" -> {
                    val imagePath = call.argument<String>("imagePath")
                    val outputPath = call.argument<String>("outputPath")
                    val autoEnhance = call.argument<Boolean>("autoEnhance") ?: true
                    val forceIllumination = call.argument<Boolean>("forceIllumination") ?: false
                    val clipLimit = call.argument<Number>("clipLimit")?.toDouble() ?: 2.4
                    if (imagePath.isNullOrBlank() || outputPath.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing OCR enhancement arguments.", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val res = OpenCvImageProcessor.enhanceForOcr(
                                imagePath = imagePath,
                                outputPath = outputPath,
                                autoEnhance = autoEnhance,
                                forceIllumination = forceIllumination,
                                clipLimit = clipLimit,
                            )
                            runOnUiThread {
                                result.success(
                                    mapOf(
                                        "outputPath" to res.outputPath,
                                        "enhanced" to res.enhanced,
                                        "scaleFactor" to res.scaleFactor,
                                        "sharpnessScore" to res.sharpnessScore,
                                        "meanLuma" to res.meanLuma,
                                        "contrastStd" to res.contrastStd,
                                        "isBlurry" to res.isBlurry,
                                        "isSeverelyBlurry" to res.isSeverelyBlurry,
                                        "appliedSteps" to res.appliedSteps,
                                    ),
                                )
                            }
                        } catch (error: Throwable) {
                            runOnUiThread {
                                result.error(
                                    "OPENCV_ENHANCE_FAILED",
                                    error.message ?: "OpenCV OCR enhancement failed.",
                                    null,
                                )
                            }
                        }
                    }.start()
                }
                "correctIllumination" -> {
                    val imagePath = call.argument<String>("imagePath")
                    val outputPath = call.argument<String>("outputPath")
                    val clipLimit = call.argument<Number>("clipLimit")?.toDouble() ?: 2.4
                    if (imagePath.isNullOrBlank() || outputPath.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing illumination arguments.", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val written = OpenCvImageProcessor.correctIllumination(
                                imagePath = imagePath,
                                outputPath = outputPath,
                                clipLimit = clipLimit,
                            )
                            runOnUiThread { result.success(written) }
                        } catch (error: Throwable) {
                            runOnUiThread {
                                result.error(
                                    "OPENCV_ILLUMINATION_FAILED",
                                    error.message ?: "OpenCV illumination correction failed.",
                                    null,
                                )
                            }
                        }
                    }.start()
                }
                "deskewPerspective" -> {
                    val imagePath = call.argument<String>("imagePath")
                    val outputPath = call.argument<String>("outputPath")
                    val rawQuad = call.argument<List<List<Number>>>("quad")
                    if (imagePath.isNullOrBlank() || outputPath.isNullOrBlank() || rawQuad == null) {
                        result.error("INVALID_ARGS", "Missing deskew arguments.", null)
                        return@setMethodCallHandler
                    }
                    val quad = rawQuad.mapNotNull { pt ->
                        if (pt.size >= 2) pt[0].toDouble() to pt[1].toDouble() else null
                    }
                    Thread {
                        try {
                            val written = OpenCvImageProcessor.deskewPerspective(
                                imagePath = imagePath,
                                quad = quad,
                                outputPath = outputPath,
                            )
                            runOnUiThread { result.success(written) }
                        } catch (error: Throwable) {
                            runOnUiThread {
                                result.error(
                                    "OPENCV_DESKEW_FAILED",
                                    error.message ?: "OpenCV perspective deskew failed.",
                                    null,
                                )
                            }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun deviceProfile(): Map<String, Any> {
        val activityManager = getSystemService(ActivityManager::class.java)
        val memory = ActivityManager.MemoryInfo().also {
            activityManager.getMemoryInfo(it)
        }
        val storage = StatFs(filesDir.path)
        val battery = registerReceiver(
            null,
            IntentFilter(Intent.ACTION_BATTERY_CHANGED),
        )
        val batteryLevel = battery?.getIntExtra(
            BatteryManager.EXTRA_LEVEL,
            -1,
        ) ?: -1
        val batteryScale = battery?.getIntExtra(
            BatteryManager.EXTRA_SCALE,
            -1,
        ) ?: -1
        val batteryPercent = if (batteryLevel >= 0 && batteryScale > 0) {
            (batteryLevel * 100 / batteryScale).coerceIn(0, 100)
        } else {
            -1
        }
        val charging = battery?.getIntExtra(
            BatteryManager.EXTRA_STATUS,
            BatteryManager.BATTERY_STATUS_UNKNOWN,
        ) in setOf(
            BatteryManager.BATTERY_STATUS_CHARGING,
            BatteryManager.BATTERY_STATUS_FULL,
        )
        val power = getSystemService(PowerManager::class.java)
        val thermal = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            when (power.currentThermalStatus) {
                PowerManager.THERMAL_STATUS_NONE -> "nominal"
                PowerManager.THERMAL_STATUS_LIGHT -> "light"
                PowerManager.THERMAL_STATUS_MODERATE -> "moderate"
                PowerManager.THERMAL_STATUS_SEVERE -> "severe"
                PowerManager.THERMAL_STATUS_CRITICAL -> "critical"
                PowerManager.THERMAL_STATUS_EMERGENCY -> "emergency"
                PowerManager.THERMAL_STATUS_SHUTDOWN -> "shutdown"
                else -> "unknown"
            }
        } else {
            "unsupported"
        }
        val glVersion =
            activityManager.deviceConfigurationInfo.glEsVersion.orEmpty()
        var hasVulkanGpu = false
        var vulkanGpu = ""
        var hasNnapi = false
        var hasNpuAccelerator = false
        var npuDevice = ""
        try {
            val report = org.json.JSONObject(nativeHardwareReport())
            hasVulkanGpu = report.optBoolean("hasVulkanGpu", false)
            vulkanGpu = report.optString("vulkanGpu", "")
            hasNnapi = report.optBoolean("hasNnapi", false)
            hasNpuAccelerator = report.optBoolean("hasNpuAccelerator", false)
            npuDevice = report.optString("npuDevice", "")
        } catch (_: Exception) {
            // Fall back cleanly if the native probe is unavailable.
        }
        val backends = mutableListOf(
            "cpu",
            "llama.cpp",
            "ggml",
            "onnxruntime",
            "sherpa-onnx",
        )
        if (hasVulkanGpu) backends.add("vulkan")
        if (hasNnapi) backends.add("nnapi")
        if (hasNpuAccelerator) backends.add("npu")
        return hashMapOf(
            "architecture" to (Build.SUPPORTED_ABIS.firstOrNull() ?: "unknown"),
            "cpuCores" to Runtime.getRuntime().availableProcessors(),
            "performanceCores" to detectPerformanceCoreCount(),
            "hasGpu" to (hasVulkanGpu || (glVersion.isNotEmpty() && glVersion != "0.0")),
            "hasNpu" to hasNpuAccelerator,
            "gpuDevice" to vulkanGpu,
            "npuDevice" to npuDevice,
            "totalMemoryBytes" to memory.totalMem,
            "availableMemoryBytes" to memory.availMem,
            "availableStorageBytes" to storage.availableBytes,
            "batteryPercent" to batteryPercent,
            "charging" to charging,
            "thermalStatus" to thermal,
            "osVersion" to "Android ${Build.VERSION.RELEASE}",
            "inferenceBackends" to backends,
        )
    }

    private fun readSysfsLong(path: String, fallback: Long = -1L): Long {
        return try {
            File(path).readText().trim().toLongOrNull() ?: fallback
        } catch (_: Exception) {
            fallback
        }
    }

    private fun detectPerformanceCoreCount(): Int {
        val coreFreqs = mutableListOf<Long>()
        var minFreq = Long.MAX_VALUE
        var maxFreq = -1L
        val cpuCount = Runtime.getRuntime().availableProcessors().coerceIn(1, 64)
        for (cpu in 0 until cpuCount) {
            val base = "/sys/devices/system/cpu/cpu$cpu"
            val online = readSysfsLong("$base/online", if (cpu == 0) 1L else -1L)
            if (online == 0L) continue
            val freq = readSysfsLong("$base/cpufreq/cpuinfo_max_freq", -1L)
            if (freq <= 0L) continue
            coreFreqs.add(freq)
            if (freq < minFreq) minFreq = freq
            if (freq > maxFreq) maxFreq = freq
        }
        if (coreFreqs.isEmpty() || maxFreq <= minFreq) return 0
        return coreFreqs.count { freq ->
            (freq * 100L >= maxFreq * 75L) ||
                (freq > minFreq && freq * 100L >= minFreq * 115L)
        }
    }

    private fun requestMicrophone(result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (pendingPermission != null) {
            result.error("permission", "已有权限请求在进行。", null)
            return
        }
        pendingPermission = result
        requestPermissions(
            arrayOf(Manifest.permission.RECORD_AUDIO),
            permissionRequestCode,
        )
    }

    private fun requestCamera(result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (pendingCameraPermission != null) {
            result.error("permission", "已有相机权限请求在进行。", null)
            return
        }
        pendingCameraPermission = result
        requestPermissions(
            arrayOf(Manifest.permission.CAMERA),
            cameraPermissionRequestCode,
        )
    }

    private fun pickModelFile(result: MethodChannel.Result) {
        if (pendingModelResult != null) {
            result.error("model_picker", "已有模型文件选择正在进行。", null)
            return
        }
        pendingModelResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        startActivityForResult(intent, modelPickerRequestCode)
    }

    private fun captureImage(result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            result.error("camera_permission", "请先允许使用相机。", null)
            return
        }
        if (pendingCameraResult != null) {
            result.error("camera", "相机已在打开。", null)
            return
        }
        try {
            val directory = File(cacheDir, "ocr-photos").apply { mkdirs() }
            val output = File(directory, "${UUID.randomUUID()}.jpg")
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                output,
            )
            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, uri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            pendingCameraResult = result
            pendingCameraFile = output
            startActivityForResult(intent, cameraCaptureRequestCode)
        } catch (error: Exception) {
            pendingCameraResult = null
            pendingCameraFile = null
            result.error("camera", error.message ?: "无法打开相机。", null)
        }
    }

    private fun normalizeImage(path: String?, result: MethodChannel.Result) {
        if (path == null || !File(path).isFile) {
            result.error("image", "图片文件不存在。", null)
            return
        }
        recorderExecutor.execute {
            try {
                val normalized = normalizeImageFile(File(path))
                runOnUiThread { result.success(normalized.path) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("image", error.message ?: "无法读取图片。", null)
                }
            }
        }
    }

    private fun saveImage(path: String?, result: MethodChannel.Result) {
        if (path == null || !File(path).isFile) {
            result.error("image", "图片文件不存在。", null)
            return
        }
        recorderExecutor.execute {
            try {
                val source = File(path)
                val name = "Lingora-${System.currentTimeMillis()}.png"
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, name)
                        put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                        put(
                            MediaStore.Images.Media.RELATIVE_PATH,
                            "Pictures/Lingora AI",
                        )
                    }
                    val uri = contentResolver.insert(
                        MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                        values,
                    ) ?: throw IllegalStateException("无法创建图片记录。")
                    contentResolver.openOutputStream(uri, "w").use { output ->
                        if (output == null) {
                            throw IllegalStateException("无法打开图片输出流。")
                        }
                        source.inputStream().use { it.copyTo(output) }
                    }
                    runOnUiThread { result.success(uri.toString()) }
                } else {
                    if (
                        checkSelfPermission(
                            Manifest.permission.WRITE_EXTERNAL_STORAGE,
                        ) != PackageManager.PERMISSION_GRANTED
                    ) {
                        throw SecurityException("请允许写入照片后再保存。")
                    }
                    val directory = File(
                        Environment.getExternalStoragePublicDirectory(
                            Environment.DIRECTORY_PICTURES,
                        ),
                        "Lingora AI",
                    ).apply { mkdirs() }
                    val target = File(directory, name)
                    source.copyTo(target, overwrite = true)
                    runOnUiThread { result.success(target.path) }
                }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error(
                        "save_image",
                        error.message ?: "无法把图片保存到相册。",
                        null,
                    )
                }
            }
        }
    }

    private fun shareImage(path: String?, result: MethodChannel.Result) {
        if (path == null || !File(path).isFile) {
            result.error("image", "图片文件不存在。", null)
            return
        }
        try {
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                File(path),
            )
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(
                Intent.createChooser(
                    intent,
                    getString(R.string.share_translated_image),
                ),
            )
            result.success(null)
        } catch (error: Exception) {
            result.error("share_image", error.message ?: "无法分享图片。", null)
        }
    }

    private fun normalizeImageFile(source: File): File {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(source.path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            throw IllegalArgumentException("图片格式无法识别。")
        }
        var sample = 1
        while (
            bounds.outWidth / sample > 2048 ||
            bounds.outHeight / sample > 2048
        ) {
            sample *= 2
        }
        val options = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        var bitmap = BitmapFactory.decodeFile(source.path, options)
            ?: throw IllegalArgumentException("图片解码失败。")
        try {
            val exif = ExifInterface(source.path)
            val matrix = Matrix()
            when (
                exif.getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL,
                )
            ) {
                ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
                ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
                ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
                ExifInterface.ORIENTATION_TRANSPOSE -> {
                    matrix.postRotate(90f)
                    matrix.postScale(-1f, 1f)
                }
                ExifInterface.ORIENTATION_TRANSVERSE -> {
                    matrix.postRotate(270f)
                    matrix.postScale(-1f, 1f)
                }
            }
            if (!matrix.isIdentity) {
                val rotated = Bitmap.createBitmap(
                    bitmap,
                    0,
                    0,
                    bitmap.width,
                    bitmap.height,
                    matrix,
                    true,
                )
                if (rotated !== bitmap) {
                    bitmap.recycle()
                    bitmap = rotated
                }
            }
            val directory = File(cacheDir, "ocr-images").apply { mkdirs() }
            val target = File(directory, "${UUID.randomUUID()}.png")
            target.outputStream().use { stream ->
                if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)) {
                    throw IllegalStateException("无法保存标准化图片。")
                }
            }
            return target
        } finally {
            bitmap.recycle()
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == permissionRequestCode) {
            pendingPermission?.success(
                grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED,
            )
            pendingPermission = null
        } else if (requestCode == cameraPermissionRequestCode) {
            pendingCameraPermission?.success(
                grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED,
            )
            pendingCameraPermission = null
        }
    }

    @Deprecated("Handles the system camera activity result.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == modelPickerRequestCode) {
            val callback = pendingModelResult
            pendingModelResult = null
            if (callback == null) return
            if (resultCode != RESULT_OK || data?.data == null) {
                callback.success(null)
                return
            }
            val uri = data.data!!
            recorderExecutor.execute {
                val directory =
                    File(filesDir, "model-staging").apply { mkdirs() }
                val target = File(directory, "${UUID.randomUUID()}.gguf")
                try {
                    contentResolver.openInputStream(uri).use { input ->
                        if (input == null) {
                            throw IllegalStateException("无法读取所选模型文件。")
                        }
                        FileOutputStream(target).use { output ->
                            input.copyTo(output, 1024 * 1024)
                        }
                    }
                    runOnUiThread { callback.success(target.path) }
                } catch (error: Exception) {
                    target.delete()
                    runOnUiThread {
                        callback.error(
                            "model_import",
                            error.message ?: "无法复制所选模型文件。",
                            null,
                        )
                    }
                }
            }
            return
        }
        if (requestCode != cameraCaptureRequestCode) return
        val callback = pendingCameraResult
        val source = pendingCameraFile
        pendingCameraResult = null
        pendingCameraFile = null
        if (callback == null) return
        if (resultCode != RESULT_OK || source == null || !source.isFile) {
            callback.error("camera_cancelled", "已取消拍照。", null)
            return
        }
        recorderExecutor.execute {
            try {
                val normalized = normalizeImageFile(source)
                source.delete()
                runOnUiThread { callback.success(normalized.path) }
            } catch (error: Exception) {
                runOnUiThread {
                    callback.error("camera", error.message ?: "无法处理照片。", null)
                }
            }
        }
    }

    private fun startRecording(
        vadModelPath: String?,
        result: MethodChannel.Result,
    ) {
        if (recording || streamingSpeech?.active == true) {
            result.error("recording", "录音已在进行。", null)
            return
        }
        val sampleRate = 16000
        val minimum = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minimum <= 0) {
            result.error("recording", "设备不支持 16 kHz 单声道录音。", null)
            return
        }
        val input = AudioRecord(
            audioRouteController.preferredAudioSource(),
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            maxOf(minimum * 2, 3200),
        )
        if (input.state != AudioRecord.STATE_INITIALIZED) {
            input.release()
            result.error("recording", "无法初始化麦克风。", null)
            return
        }
        audioRouteController.activateRoute()
        audioRouteController.attachEffects(input.audioSessionId)
        val directory = File(cacheDir, "speech-recordings").apply { mkdirs() }
        val output = File(directory, "${UUID.randomUUID()}.pcm")
        if (!vadModelPath.isNullOrBlank()) {
            if (!File(vadModelPath).isFile) {
                result.error("vad", "Silero VAD 模型文件不存在。", null)
                return
            }
            vadHandle = nativeCreateVad(
                vadModelPath,
                0.5f,
                0.25f,
                0.25f,
                512,
            )
            if (vadHandle == 0L) {
                result.error(
                    "vad",
                    nativeSpeechError().ifBlank { "Silero VAD 初始化失败。" },
                    null,
                )
                return
            }
        }
        recordingPath = output.path
        recordingStartedAt = System.currentTimeMillis()
        recordingAutoStopped = false
        recordingSpeechDetected = false
        recordingPeakLevel = 0.0
        recording = true
        try {
            input.startRecording()
        } catch (error: Exception) {
            recording = false
            input.release()
            if (vadHandle != 0L) {
                nativeDestroyVad(vadHandle)
                vadHandle = 0L
            }
            result.error("recording", error.message ?: "无法开始录音。", null)
            return
        }
        recorderExecutor.execute {
            try {
                FileOutputStream(output).use { writer ->
                    val buffer = ByteArray(maxOf(minimum, 3200))
                    var speechSeen = false
                    while (recording) {
                        val read = input.read(buffer, 0, buffer.size)
                        if (read > 0) {
                            writer.write(buffer, 0, read)
                            var sum = 0.0
                            var samples = 0
                            var index = 0
                            while (index + 1 < read) {
                                val value = (
                                    (buffer[index].toInt() and 0xff) or
                                        (buffer[index + 1].toInt() shl 8)
                                ).toShort().toInt()
                                sum += value.toDouble() * value
                                samples++
                                index += 2
                            }
                            recordingLevel = if (samples == 0) {
                                0.0
                            } else {
                                ((sum / samples).coerceAtLeast(0.0).let(Math::sqrt) / 32768.0)
                                    .coerceIn(0.0, 1.0)
                            }
                            recordingPeakLevel = maxOf(
                                recordingPeakLevel,
                                recordingLevel,
                            )
                            if (vadHandle != 0L) {
                                val pcm = ShortArray(read / 2)
                                for (sample in pcm.indices) {
                                    pcm[sample] = (
                                        (buffer[sample * 2].toInt() and 0xff) or
                                            (buffer[sample * 2 + 1].toInt() shl 8)
                                    ).toShort()
                                }
                                val state = nativeVadAccept(vadHandle, pcm, pcm.size)
                                if (state == 1 || state == 2) {
                                    speechSeen = true
                                    recordingSpeechDetected = true
                                }
                                if (speechSeen && state == 2) {
                                    recording = false
                                    recordingAutoStopped = true
                                }
                            }
                        }
                    }
                }
            } finally {
                try {
                    input.stop()
                } catch (_: Exception) {
                }
                input.release()
                audioRouteController.releaseEffects()
                audioRouteController.deactivateRoute()
                if (vadHandle != 0L) {
                    nativeDestroyVad(vadHandle)
                    vadHandle = 0L
                }
            }
        }
        result.success(null)
    }

    private fun stopRecording(result: MethodChannel.Result) {
        if (!recording && !recordingAutoStopped) {
            result.error("recording", "当前没有录音。", null)
            return
        }
        recording = false
        val duration = System.currentTimeMillis() - recordingStartedAt
        val path = recordingPath
        recordingPath = null
        val automaticallyStopped = recordingAutoStopped
        recordingAutoStopped = false
        val speechDetected = recordingSpeechDetected ||
            recordingPeakLevel >= 0.006
        recorderExecutor.execute {
            val bytes = path?.let { File(it).takeIf(File::exists)?.length() ?: 0L } ?: 0L
            runOnUiThread {
                if (bytes == 0L) {
                    result.error("recording", "没有采集到音频。", null)
                } else {
                    result.success(
                        mapOf(
                            "path" to path,
                            "sampleRate" to 16000,
                            "durationMillis" to duration,
                            "bytes" to bytes,
                            "automaticStop" to automaticallyStopped,
                            "speechDetected" to speechDetected,
                            "peakLevel" to recordingPeakLevel,
                        ),
                    )
                }
            }
        }
    }

    private fun speak(
        text: String?,
        language: String?,
        rate: Double,
        volume: Double,
        localModelPath: String?,
        localTokensPath: String?,
        localLexiconPath: String?,
        localDataDir: String?,
        localRuleFsts: String?,
        supertonic: Boolean,
        localSpeakerId: Int,
        result: MethodChannel.Result,
    ) {
        if (text.isNullOrBlank()) {
            result.error("tts", "没有可朗读的文本。", null)
            return
        }
        if (!localModelPath.isNullOrBlank() && (supertonic || !localTokensPath.isNullOrBlank())) {
            speakLocal(
                text,
                localModelPath,
                localTokensPath.orEmpty(),
                localLexiconPath,
                localDataDir,
                localRuleFsts,
                if (supertonic) language.orEmpty() else "",
                localSpeakerId,
                rate,
                volume,
                result,
            )
            return
        }
        waitingForTts?.success(null)
        waitingForTts = result
        systemTtsReady().thenAccept { ready ->
            if (waitingForTts !== result) return@thenAccept
            waitingForTts = null
            val engine = tts
            if (ready && engine != null) {
                speakSystem(engine, text, language, rate, volume, result)
            } else {
                result.error("tts_engine_unavailable", null, null)
            }
        }
    }

    private fun speakSystem(
        engine: TextToSpeech,
        text: String,
        language: String?,
        rate: Double,
        volume: Double,
        result: MethodChannel.Result,
    ) {
        val locale = language?.let(::localeFor) ?: Locale.getDefault()
        if (engine.setLanguage(locale) < TextToSpeech.LANG_AVAILABLE) {
            result.error("tts_voice_unavailable", null, null)
            return
        }
        engine.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_ACCESSIBILITY)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build(),
        )
        engine.setSpeechRate(rate.coerceIn(0.5, 2.0).toFloat())
        val parameters = Bundle().apply {
            putFloat(
                TextToSpeech.Engine.KEY_PARAM_VOLUME,
                volume.coerceIn(0.0, 1.0).toFloat(),
            )
        }
        val utteranceId = "lingora-${UUID.randomUUID()}"
        pendingUtterances[utteranceId] = result
        val code = engine.speak(
            text,
            TextToSpeech.QUEUE_FLUSH,
            parameters,
            utteranceId,
        )
        if (code == TextToSpeech.ERROR) {
            pendingUtterances.remove(utteranceId)
            result.error("tts", "系统语音合成失败。", null)
        }
    }

    private fun speakLocal(
        text: String,
        modelPath: String,
        tokensPath: String,
        lexiconPath: String?,
        dataDir: String?,
        ruleFsts: String?,
        supertonicLanguage: String,
        speakerId: Int,
        rate: Double,
        volume: Double,
        result: MethodChannel.Result,
    ) {
        if (!File(modelPath).isFile || (supertonicLanguage.isEmpty() && !File(tokensPath).isFile)) {
            result.error("tts", "本地 TTS 模型或词表不存在。", null)
            return
        }
        val output = File(
            File(cacheDir, "tts").apply { mkdirs() },
            "${ttsCacheKey(text, modelPath, speakerId, rate, supertonicLanguage)}.wav",
        )
        pendingLocalTts = result
        if (output.isFile && output.length() > 44L) {
            playLocalFile(output, volume, result)
            return
        }
        recorderExecutor.execute {
            val staging = File(output.parentFile, "${output.name}.${UUID.randomUUID()}.tmp")
            val synthesized = nativeSynthesizeSherpaTts(
                modelPath,
                tokensPath,
                lexiconPath ?: "",
                dataDir ?: "",
                ruleFsts ?: "",
                supertonicLanguage,
                text,
                staging.path,
                speakerId,
                rate.coerceIn(0.5, 2.0).toFloat(),
            )
            if (!synthesized) Log.w("LingoraTts", nativeTtsError())
            runOnUiThread {
                try {
                    if (pendingLocalTts !== result) return@runOnUiThread
                    if (!synthesized || staging.length() <= 44L || !staging.renameTo(output)) {
                        completeLocalTts(result, "本地 TTS 推理失败。")
                        return@runOnUiThread
                    }
                    playLocalFile(output, volume, result)
                } finally {
                    staging.delete()
                }
            }
        }
    }

    private fun playLocalFile(
        output: File,
        volume: Double,
        result: MethodChannel.Result,
    ) {
        localTtsPlayer?.release()
        localTtsPlayer = null
        val player = MediaPlayer()
        localTtsPlayer = player
        try {
            requestLocalTtsFocus()
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANCE_ACCESSIBILITY)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
            )
            player.setDataSource(output.path)
            player.setVolume(
                volume.coerceIn(0.0, 1.0).toFloat(),
                volume.coerceIn(0.0, 1.0).toFloat(),
            )
            player.setOnCompletionListener {
                if (localTtsPlayer === player) localTtsPlayer = null
                player.release()
                abandonLocalTtsFocus()
                completeLocalTts(result, null)
            }
            player.setOnErrorListener { _, _, _ ->
                if (localTtsPlayer === player) localTtsPlayer = null
                player.release()
                output.delete()
                abandonLocalTtsFocus()
                completeLocalTts(result, "本地 TTS 音频播放失败。")
                true
            }
            player.prepare()
            player.start()
        } catch (error: Throwable) {
            if (localTtsPlayer === player) localTtsPlayer = null
            player.release()
            output.delete()
            abandonLocalTtsFocus()
            completeLocalTts(result, error.message ?: "本地 TTS 音频播放失败。")
        }
    }

    private fun completeLocalTts(result: MethodChannel.Result, error: String?) {
        if (pendingLocalTts !== result) return
        pendingLocalTts = null
        if (error == null) {
            result.success(null)
        } else {
            result.error("tts", error, null)
        }
    }

    private fun stopSpeaking(result: MethodChannel.Result) {
        waitingForTts?.success(null)
        waitingForTts = null
        tts?.stop()
        localTtsPlayer?.stop()
        localTtsPlayer?.release()
        localTtsPlayer = null
        abandonLocalTtsFocus()
        pendingLocalTts?.success(null)
        pendingLocalTts = null
        completePendingUtterances()
        result.success(null)
    }

    private fun ttsCacheKey(
        text: String,
        modelPath: String,
        speakerId: Int,
        rate: Double,
        language: String,
    ): String {
        val model = File(modelPath)
        val material = listOf(
            text,
            language,
            model.absolutePath,
            model.length().toString(),
            model.lastModified().toString(),
            speakerId.toString(),
            rate.coerceIn(0.5, 2.0).toString(),
        ).joinToString("\u0000")
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(material.toByteArray(Charsets.UTF_8))
        return buildString(digest.size * 2) {
            for (byte in digest) append("%02x".format(byte.toInt() and 0xff))
        }
    }

    @Suppress("DEPRECATION")
    private fun requestLocalTtsFocus(): Boolean {
        if (localTtsFocusHeld) return true
        val audioManager = getSystemService(AUDIO_SERVICE) as AudioManager
        val granted = audioManager.requestAudioFocus(
            localTtsFocusListener,
            AudioManager.STREAM_MUSIC,
            AudioManager.AUDIOFOCUS_GAIN_TRANSIENT,
        ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        localTtsFocusHeld = granted
        return granted
    }

    @Suppress("DEPRECATION")
    private fun abandonLocalTtsFocus() {
        if (!localTtsFocusHeld) return
        localTtsFocusHeld = false
        val audioManager = getSystemService(AUDIO_SERVICE) as AudioManager
        audioManager.abandonAudioFocus(localTtsFocusListener)
    }

    private fun offlineTtsAvailable(language: String?): Boolean {
        val engine = tts
        if (engine == null) return false
        val locale = language?.let(::localeFor) ?: Locale.getDefault()
        val voices = engine.voices ?: return false
        return voices.any { voice ->
            !voice.isNetworkConnectionRequired &&
                voice.locale.language.equals(locale.language, ignoreCase = true)
        }
    }

    private val asrExecutor = Executors.newSingleThreadExecutor()

    private fun warmupSenseVoice(
        modelPath: String?,
        tokensPath: String?,
        language: String?,
        result: MethodChannel.Result,
    ) {
        if (modelPath == null || tokensPath == null ||
            !File(modelPath).isFile || !File(tokensPath).isFile
        ) {
            result.success(false)
            return
        }
        asrExecutor.execute {
            val ok = runCatching {
                nativeWarmupSenseVoice(modelPath, tokensPath, language ?: "auto")
            }.getOrDefault(false)
            runOnUiThread { result.success(ok) }
        }
    }

    private fun recognizeSenseVoice(
        modelPath: String?,
        tokensPath: String?,
        audioPath: String?,
        language: String?,
        result: MethodChannel.Result,
    ) {
        if (modelPath == null || tokensPath == null || audioPath == null) {
            result.error("asr", "ASR 模型、词表或音频路径缺失。", null)
            return
        }
        if (!File(modelPath).isFile || !File(tokensPath).isFile || !File(audioPath).isFile) {
            result.error("asr", "ASR 模型、词表或录音文件不存在。", null)
            return
        }
        asrExecutor.execute {
            try {
                val text = nativeRecognizeSenseVoice(
                    modelPath,
                    tokensPath,
                    audioPath,
                    language ?: "auto",
                )
                runOnUiThread {
                    if (text.isNullOrBlank()) {
                        result.error("asr", nativeSpeechError(), null)
                    } else {
                        result.success(mapOf("text" to text))
                    }
                }
            } catch (error: Throwable) {
                runOnUiThread {
                    result.error("asr", error.message ?: "ASR 推理失败。", null)
                }
            }
        }
    }

    private fun recognizePpOcr(
        detectorPath: String?,
        recognizerPath: String?,
        classifierPath: String,
        imagePath: String?,
        result: MethodChannel.Result,
    ) {
        if (
            detectorPath == null ||
            recognizerPath == null ||
            imagePath == null ||
            !File(detectorPath).isFile ||
            !File(recognizerPath).isFile ||
            !File(imagePath).isFile
        ) {
            result.error("ocr", "OCR 模型或图片文件不存在。", null)
            return
        }
        if (classifierPath.isNotEmpty() && !File(classifierPath).isFile) {
            result.error("ocr", "OCR 方向分类模型不存在。", null)
            return
        }
        recorderExecutor.execute {
            try {
                val json = nativeRecognizePpOcr(
                    detectorPath,
                    recognizerPath,
                    classifierPath,
                    imagePath,
                )
                runOnUiThread {
                    if (json.isNullOrBlank()) {
                        result.error(
                            "ocr",
                            nativeOcrError().ifBlank { "OCR 推理失败。" },
                            null,
                        )
                    } else {
                        result.success(json)
                    }
                }
            } catch (error: Throwable) {
                runOnUiThread {
                    result.error("ocr", error.message ?: "OCR 推理失败。", null)
                }
            }
        }
    }

    private fun localeFor(code: String): Locale = when (code) {
        "zh", "zh-TR" -> Locale.SIMPLIFIED_CHINESE
        "en" -> Locale.US
        "ja" -> Locale.JAPAN
        "ko" -> Locale.KOREA
        "fr" -> Locale.FRANCE
        "de" -> Locale.GERMANY
        "es" -> Locale("es", "ES")
        "ru" -> Locale("ru", "RU")
        "ar" -> Locale("ar", "SA")
        "pt" -> Locale("pt", "PT")
        else -> Locale.forLanguageTag(code)
    }

    private fun systemTtsReady(): CompletableFuture<Boolean> =
        ttsInitialization?.takeUnless { it.getNow(true) == false } ?: initializeSystemTts()

    private fun initializeSystemTts(): CompletableFuture<Boolean> {
        tts?.shutdown()
        val initialization = CompletableFuture<Boolean>()
        ttsInitialization = initialization
        val timeout = Runnable { initialization.complete(false) }
        ttsHandler.postDelayed(timeout, 5_000L)
        tts = TextToSpeech(this) { status ->
            ttsHandler.post {
                if (ttsInitialization !== initialization || initialization.isDone) return@post
                ttsHandler.removeCallbacks(timeout)
                val ready = status == TextToSpeech.SUCCESS
                if (ready) listenForUtterances()
                initialization.complete(ready)
            }
        }
        return initialization
    }

    private fun listenForUtterances() {
        tts?.setOnUtteranceProgressListener(
            object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) = Unit

                override fun onDone(utteranceId: String?) {
                    completeUtterance(utteranceId, null)
                }

                @Deprecated("Deprecated by Android")
                override fun onError(utteranceId: String?) {
                    completeUtterance(utteranceId, "系统语音合成失败。")
                }

                override fun onError(utteranceId: String?, errorCode: Int) {
                    completeUtterance(utteranceId, "系统语音合成失败。")
                }

                override fun onStop(utteranceId: String?, interrupted: Boolean) {
                    completeUtterance(utteranceId, null)
                }
            },
        )
    }

    private fun completeUtterance(utteranceId: String?, error: String?) {
        if (utteranceId == null) return
        val callback = pendingUtterances.remove(utteranceId) ?: return
        runOnUiThread {
            if (error == null) {
                callback.success(null)
            } else {
                callback.error("tts", error, null)
            }
        }
    }

    private fun completePendingUtterances() {
        val entries = pendingUtterances.entries.toList()
        pendingUtterances.clear()
        runOnUiThread {
            entries.forEach { it.value.success(null) }
        }
    }

    private fun bindDownloadService(
        channel: MethodChannel,
        result: MethodChannel.Result,
    ) {
        if (downloadConnection != null) {
            result.error(
                "download_service",
                getString(R.string.download_service_running),
                null,
            )
            return
        }
        val connection = object : ServiceConnection {
            private var pending: MethodChannel.Result? = result

            override fun onServiceConnected(name: ComponentName, service: IBinder) {
                if (downloadConnection !== this) return
                val reply = pending ?: return
                pending = null
                try {
                    (service as ModelDownloadService.DownloadBinder).start {
                        releaseDownloadService()
                        channel.invokeMethod("stopped", null)
                    }
                    reply.success(null)
                } catch (error: Exception) {
                    releaseDownloadService()
                    reply.error("download_service", error.message, null)
                }
            }

            override fun onServiceDisconnected(name: ComponentName) = interrupted()
            override fun onBindingDied(name: ComponentName) = interrupted()
            override fun onNullBinding(name: ComponentName) = interrupted()

            private fun interrupted() {
                if (downloadConnection !== this) return
                releaseDownloadService()
                val reply = pending
                pending = null
                if (reply != null) {
                    reply.error(
                        "download_service",
                        getString(R.string.download_service_start_failed),
                        null,
                    )
                } else {
                    channel.invokeMethod("stopped", null)
                }
            }
        }
        downloadConnection = connection
        try {
            if (bindService(Intent(this, ModelDownloadService::class.java), connection, BIND_AUTO_CREATE)) {
                return
            }
        } catch (error: Exception) {
            downloadConnection = null
            result.error("download_service", error.message, null)
            return
        }
        downloadConnection = null
        result.error(
            "download_service",
            getString(R.string.download_service_connect_failed),
            null,
        )
    }

    private fun releaseDownloadService() {
        val connection = downloadConnection ?: return
        downloadConnection = null
        unbindService(connection)
    }

    override fun onPause() {
        liveCamera?.stop()
        streamingSpeech?.stop()
        super.onPause()
    }

    override fun onDestroy() {
        liveCamera?.dispose()
        streamingSpeech?.close()
        if (::audioRouteController.isInitialized) {
            audioRouteController.close()
        }
        releaseDownloadService()
        recording = false
        recorderExecutor.shutdownNow()
        asrExecutor.shutdownNow()
        runCatching { nativeReleaseSpeechCache() }
        waitingForTts?.success(null)
        waitingForTts = null
        ttsHandler.removeCallbacksAndMessages(null)
        ttsInitialization?.complete(false)
        ttsInitialization = null
        completePendingUtterances()
        tts?.stop()
        tts?.shutdown()
        tts = null
        localTtsPlayer?.release()
        localTtsPlayer = null
        abandonLocalTtsFocus()
        pendingLocalTts = null
        super.onDestroy()
    }
}
