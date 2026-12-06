package app.lingora.lingora_ai

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import java.io.File
import java.util.concurrent.Executors

internal class StreamingSpeechCapture(
    private val context: Context,
    private val segmentedRecordingActive: () -> Boolean,
    private val audioRouteController: AudioRouteController? = null,
) : EventChannel.StreamHandler {
    private external fun nativeCreate(
        encoder: String,
        decoder: String,
        joiner: String,
        tokens: String,
    ): Long

    private external fun nativeAccept(handle: Long, audio: ShortArray, count: Int): ByteArray?
    private external fun nativeFinish(handle: Long): ByteArray?
    private external fun nativeDestroy(handle: Long)

    private class Session(val sink: EventChannel.EventSink) {
        @Volatile var stopping = false
        @Volatile var cancelled = false
    }

    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var session: Session? = null
    val active: Boolean get() = session != null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        if (active || segmentedRecordingActive()) {
            events.error("streaming_asr", "麦克风正在使用。", null)
            events.endOfStream()
            return
        }
        if (context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            events.error("microphone_permission", "需要麦克风权限。", null)
            events.endOfStream()
            return
        }
        val current = Session(events)
        session = current
        worker.execute { record(current, arguments) }
    }

    override fun onCancel(arguments: Any?) {
        session?.let {
            it.cancelled = true
            it.stopping = true
        }
    }

    fun stop() {
        session?.stopping = true
    }

    fun close() {
        onCancel(null)
        worker.shutdown()
    }

    private fun record(current: Session, arguments: Any?) {
        var input: AudioRecord? = null
        var handle = 0L
        var failure: String? = null
        try {
            val model = arguments as? Map<*, *> ?: error("缺少流式识别模型。")
            val storage = File(context.filesDir, "speech").canonicalFile
            fun modelPath(key: String): String {
                val file = File(model[key] as? String ?: error("缺少流式识别模型文件。"))
                    .canonicalFile
                check(file.path.startsWith(storage.path + File.separator) &&
                    file.isFile && file.length() > 0
                ) { "流式识别模型文件不可用。" }
                return file.path
            }
            handle = nativeCreate(
                modelPath("encoder"),
                modelPath("decoder"),
                modelPath("joiner"),
                modelPath("tokens"),
            )
            if (current.stopping) return

            val sampleRate = 16000
            val chunk = ShortArray(sampleRate / 5)
            val minimum = AudioRecord.getMinBufferSize(
                sampleRate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
            )
            check(minimum > 0) { "设备不支持 16 kHz 单声道录音。" }
            val microphone = AudioRecord(
                audioRouteController?.preferredAudioSource()
                    ?: MediaRecorder.AudioSource.VOICE_RECOGNITION,
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                maxOf(minimum * 2, chunk.size * Short.SIZE_BYTES * 2),
            )
            input = microphone
            check(microphone.state == AudioRecord.STATE_INITIALIZED) { "无法初始化麦克风。" }
            audioRouteController?.activateRoute()
            audioRouteController?.attachEffects(microphone.audioSessionId)
            if (current.stopping) return
            microphone.startRecording()
            publish(current, mapOf("type" to "started"))

            while (!current.stopping) {
                val count = microphone.read(chunk, 0, chunk.size, AudioRecord.READ_BLOCKING)
                check(count >= 0) { "读取麦克风失败 ($count)。" }
                if (count > 0 && !current.cancelled) {
                    publishTranscript(current, nativeAccept(handle, chunk, count))
                }
            }
            if (!current.cancelled) publishTranscript(current, nativeFinish(handle))
        } catch (error: Exception) {
            failure = error.message ?: "流式识别失败。"
        } finally {
            input?.let {
                try {
                    if (it.recordingState == AudioRecord.RECORDSTATE_RECORDING) it.stop()
                } catch (_: IllegalStateException) {
                } finally {
                    it.release()
                }
            }
            audioRouteController?.releaseEffects()
            audioRouteController?.deactivateRoute()
            if (handle != 0L) nativeDestroy(handle)
            main.post {
                if (session !== current) return@post
                session = null
                if (!current.cancelled) {
                    failure?.let { current.sink.error("streaming_asr", it, null) }
                    current.sink.endOfStream()
                }
            }
        }
    }

    private fun publishTranscript(current: Session, update: ByteArray?) {
        if (update == null) return
        publish(
            current,
            mapOf(
                "type" to if (update[0] == 0.toByte()) "partial" else "final",
                "text" to update.decodeToString(startIndex = 1),
            ),
        )
    }

    private fun publish(current: Session, event: Map<String, String>) {
        main.post {
            if (session === current && !current.cancelled) current.sink.success(event)
        }
    }
}
