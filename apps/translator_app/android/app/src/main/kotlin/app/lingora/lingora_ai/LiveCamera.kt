package app.lingora.lingora_ai

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.SurfaceTexture
import android.graphics.YuvImage
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.view.Surface
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executor
import kotlin.math.abs
import kotlin.math.max

@Suppress("DEPRECATION")
internal class LiveCamera(
    private val activity: Activity,
    private val textures: TextureRegistry,
    private val executor: Executor,
) {
    private class Preview(val texture: TextureRegistry.SurfaceTextureEntry) {
        var device: CameraDevice? = null
        var session: CameraCaptureSession? = null
        var surface: Surface? = null
        var reader: ImageReader? = null
        var lastRequest: MethodChannel.Result? = null
    }

    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("Lingora Camera").apply { start() }
    private val worker = Handler(thread.looper)
    @Volatile private var preview: Preview? = null
    @Volatile private var pending: MethodChannel.Result? = null
    private var opening: MethodChannel.Result? = null

    fun start(result: MethodChannel.Result) {
        stop()
        val current = Preview(textures.createSurfaceTexture())
        preview = current
        opening = result
        val rotation = when (activity.windowManager.defaultDisplay.rotation) {
            Surface.ROTATION_90 -> 90
            Surface.ROTATION_180 -> 180
            Surface.ROTATION_270 -> 270
            else -> 0
        }
        worker.post {
            runCatching { open(current, rotation, result) }.onFailure {
                fail(current, it.message ?: "无法打开相机。")
            }
        }
        main.postDelayed({
            if (opening === result) fail(current, "打开相机超时。")
        }, 6000)
    }

    @SuppressLint("MissingPermission")
    private fun open(current: Preview, rotation: Int, result: MethodChannel.Result) {
        if (preview !== current) return
        val manager = activity.getSystemService(CameraManager::class.java)
        val id = manager.cameraIdList.firstOrNull {
            manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) ==
                CameraCharacteristics.LENS_FACING_BACK
        } ?: error("没有可用的后置相机。")
        val capabilities = manager.getCameraCharacteristics(id)
        val angle = ((capabilities.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0) - rotation + 360) % 360
        val sizes = capabilities.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            ?: error("相机没有可用的预览尺寸。")
        val analysisSizes = sizes.getOutputSizes(ImageFormat.YUV_420_888).toSet()
        val size = sizes.getOutputSizes(SurfaceTexture::class.java)
            .filter { it in analysisSizes }
            .minByOrNull { abs(it.width.toLong() * it.height - 921600) }
            ?: error("相机不支持同时取景和识别。")
        current.texture.surfaceTexture().setDefaultBufferSize(size.width, size.height)
        val surface = Surface(current.texture.surfaceTexture())
        current.surface = surface
        val reader = ImageReader.newInstance(size.width, size.height, ImageFormat.YUV_420_888, 3)
        current.reader = reader
        reader.setOnImageAvailableListener({ receiveFrame(current, it, angle) }, worker)
        manager.openCamera(id, object : CameraDevice.StateCallback() {
            override fun onOpened(device: CameraDevice) {
                if (preview !== current) {
                    device.close()
                    return
                }
                current.device = device
                runCatching {
                    device.createCaptureSession(listOf(surface, reader.surface), object : CameraCaptureSession.StateCallback() {
                        override fun onConfigured(session: CameraCaptureSession) {
                            if (preview !== current) {
                                session.close()
                                return
                            }
                            current.session = session
                            runCatching {
                                val request = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
                                request.addTarget(surface)
                                request.addTarget(reader.surface)
                                session.setRepeatingRequest(request.build(), null, worker)
                                main.post {
                                    if (opening === result) {
                                        opening = null
                                        result.success(mapOf(
                                            "textureId" to current.texture.id(),
                                            "width" to if (angle % 180 == 0) size.width else size.height,
                                            "height" to if (angle % 180 == 0) size.height else size.width,
                                            // SurfaceTexture already applies the camera sensor rotation.
                                            "quarterTurns" to (360 - rotation) % 360 / 90,
                                        ))
                                    }
                                }
                            }.onFailure { fail(current, it.message ?: "无法开始相机预览。") }
                        }

                        override fun onConfigureFailed(session: CameraCaptureSession) {
                            session.close()
                            fail(current, "相机无法配置预览和识别。")
                        }
                    }, worker)
                }.onFailure { fail(current, it.message ?: "无法配置相机。") }
            }

            override fun onDisconnected(device: CameraDevice) {
                device.close()
                fail(current, "相机已断开。")
            }

            override fun onError(device: CameraDevice, reason: Int) {
                device.close()
                fail(current, "相机错误 $reason。")
            }
        }, worker)
    }

    fun snapshot(result: MethodChannel.Result) {
        if (preview == null || pending != null) {
            result.error("camera", "相机取景尚未准备好。", null)
            return
        }
        pending = result
        main.postDelayed({
            if (pending === result) {
                pending = null
                result.error("camera", "等待相机画面超时。", null)
            }
        }, 5000)
    }

    private fun receiveFrame(current: Preview, reader: ImageReader, angle: Int) {
        if (preview !== current) return
        val request = pending
        reader.acquireLatestImage()?.use { image ->
            if (request == null || current.lastRequest === request) return
            current.lastRequest = request
            val width = image.width
            val height = image.height
            val bytes = runCatching { toNv21(image) }
            val signature = bytes
                .mapCatching { frameSignature(it, width, height) }
                .getOrDefault(emptyList())
            executor.execute {
                val encoded = bytes.mapCatching { encode(it, width, height, angle) }
                main.post {
                    if (pending === request && preview === current) {
                        pending = null
                        encoded.fold(
                            {
                                request.success(mapOf(
                                    "image" to it,
                                    "signature" to signature,
                                ))
                            },
                            { request.error("camera", it.message, null) },
                        )
                    }
                }
            }
        }
    }

    private fun fail(current: Preview, message: String) {
        main.post {
            if (preview === current) close(message)
        }
    }

    fun stop() = close("相机取景已停止。")

    private fun close(message: String) {
        val current = preview
        preview = null
        opening?.error("camera", message, null)
        opening = null
        pending?.error("camera", message, null)
        pending = null
        if (current != null) worker.post {
            current.session?.close()
            current.device?.close()
            current.reader?.close()
            current.surface?.release()
            main.post { current.texture.release() }
        }
    }

    fun dispose() {
        stop()
        thread.quitSafely()
    }

    private fun toNv21(image: Image): ByteArray {
        val width = image.width
        val height = image.height
        val bytes = ByteArray(width * height * 3 / 2)
        val yPlane = image.planes[0]
        for (row in 0 until height) {
            yPlane.buffer.position(row * yPlane.rowStride)
            yPlane.buffer.get(bytes, row * width, width)
        }
        val u = image.planes[1]
        val v = image.planes[2]
        var index = width * height
        for (row in 0 until height / 2) {
            for (column in 0 until width / 2) {
                bytes[index++] = v.buffer.get(row * v.rowStride + column * v.pixelStride)
                bytes[index++] = u.buffer.get(row * u.rowStride + column * u.pixelStride)
            }
        }
        return bytes
    }

    private fun frameSignature(bytes: ByteArray, width: Int, height: Int): List<Int> {
        val signature = ArrayList<Int>(64)
        val cellWidth = max(1, width / 8)
        val cellHeight = max(1, height / 8)
        for (cellY in 0 until 8) {
            for (cellX in 0 until 8) {
                val startX = cellX * width / 8
                val endY = (cellY + 1) * height / 8
                val startY = cellY * height / 8
                val endX = (cellX + 1) * width / 8
                val stepX = max(1, cellWidth / 4)
                val stepY = max(1, cellHeight / 4)
                var total = 0
                var count = 0
                var y = startY
                while (y < endY) {
                    var x = startX
                    while (x < endX) {
                        total += bytes[y * width + x].toInt() and 0xff
                        count++
                        x += stepX
                    }
                    y += stepY
                }
                signature.add(if (count == 0) 0 else total / count)
            }
        }
        return signature
    }

    private fun encode(bytes: ByteArray, width: Int, height: Int, angle: Int): ByteArray {
        val jpeg = ByteArrayOutputStream()
        check(YuvImage(bytes, ImageFormat.NV21, width, height, null)
            .compressToJpeg(Rect(0, 0, width, height), 85, jpeg))
        val raw = jpeg.toByteArray()
        if (angle == 0) return raw
        val bitmap = BitmapFactory.decodeByteArray(raw, 0, raw.size)
            ?: error("相机画面解码失败。")
        try {
            val transform = Matrix().apply { postRotate(angle.toFloat()) }
            val upright = Bitmap.createBitmap(bitmap, 0, 0, width, height, transform, true)
            try {
                jpeg.reset()
                check(upright.compress(Bitmap.CompressFormat.JPEG, 85, jpeg))
                return jpeg.toByteArray()
            } finally {
                if (upright !== bitmap) upright.recycle()
            }
        } finally {
            bitmap.recycle()
        }
    }
}
