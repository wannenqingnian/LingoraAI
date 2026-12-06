package app.lingora.lingora_ai

import android.content.Context
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.AutomaticGainControl
import android.media.audiofx.NoiseSuppressor
import android.os.Build
import android.os.Handler
import android.os.Looper

/**
 * Manages §9.3 audio preprocessing and Bluetooth headset routing:
 * - Hardware/WebRTC AcousticEchoCanceler (AEC), NoiseSuppressor (NS), AGC
 * - Bluetooth SCO / BLE headset communication routing (API 23..35)
 * - Live headset connect/disconnect monitoring without stalling capture
 */
internal class AudioRouteController(context: Context) {
    private val audioManager =
        context.applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    @Volatile
    var aecEnabled: Boolean = true

    @Volatile
    var preferBluetooth: Boolean = true

    @Volatile
    private var routingActive: Boolean = false

    @Volatile
    private var bluetoothDevice: AudioDeviceInfo? = null

    private var aec: AcousticEchoCanceler? = null
    private var ns: NoiseSuppressor? = null
    private var agc: AutomaticGainControl? = null

    private val deviceCallback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>) {
            refreshBluetoothDevice()
            if (routingActive && preferBluetooth) {
                activateRoute()
            }
        }

        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>) {
            refreshBluetoothDevice()
            if (routingActive && bluetoothDevice == null) {
                deactivateBluetoothOnly()
            }
        }
    }

    init {
        refreshBluetoothDevice()
        runCatching {
            audioManager.registerAudioDeviceCallback(
                deviceCallback,
                Handler(Looper.getMainLooper()),
            )
        }
    }

    fun preferredAudioSource(): Int =
        if (aecEnabled) {
            MediaRecorder.AudioSource.VOICE_COMMUNICATION
        } else {
            MediaRecorder.AudioSource.VOICE_RECOGNITION
        }

    fun configure(aec: Boolean, bluetooth: Boolean): Map<String, Any> {
        aecEnabled = aec
        preferBluetooth = bluetooth
        refreshBluetoothDevice()
        if (routingActive) {
            if (preferBluetooth && bluetoothDevice != null) {
                activateRoute()
            } else {
                deactivateBluetoothOnly()
            }
        }
        return routeStatus()
    }

    fun activateRoute() {
        routingActive = true
        refreshBluetoothDevice()
        val bt = bluetoothDevice
        if (!preferBluetooth || bt == null) return
        runCatching {
            audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val target = audioManager.availableCommunicationDevices.firstOrNull { device ->
                    device.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                        device.type == AudioDeviceInfo.TYPE_BLE_HEADSET
                }
                if (target != null) {
                    audioManager.setCommunicationDevice(target)
                }
            } else {
                @Suppress("DEPRECATION")
                audioManager.startBluetoothSco()
                @Suppress("DEPRECATION")
                audioManager.isBluetoothScoOn = true
            }
        }
    }

    fun deactivateRoute() {
        routingActive = false
        deactivateBluetoothOnly()
        runCatching {
            if (audioManager.mode == AudioManager.MODE_IN_COMMUNICATION) {
                audioManager.mode = AudioManager.MODE_NORMAL
            }
        }
    }

    private fun deactivateBluetoothOnly() {
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                audioManager.clearCommunicationDevice()
            } else {
                @Suppress("DEPRECATION")
                if (audioManager.isBluetoothScoOn) {
                    audioManager.isBluetoothScoOn = false
                    audioManager.stopBluetoothSco()
                }
            }
        }
    }

    fun attachEffects(audioSessionId: Int) {
        releaseEffects()
        if (audioSessionId <= 0) return
        if (aecEnabled && AcousticEchoCanceler.isAvailable()) {
            runCatching {
                aec = AcousticEchoCanceler.create(audioSessionId)?.apply {
                    enabled = true
                }
            }
        }
        if (NoiseSuppressor.isAvailable()) {
            runCatching {
                ns = NoiseSuppressor.create(audioSessionId)?.apply {
                    enabled = true
                }
            }
        }
        if (AutomaticGainControl.isAvailable()) {
            runCatching {
                agc = AutomaticGainControl.create(audioSessionId)?.apply {
                    enabled = true
                }
            }
        }
    }

    fun releaseEffects() {
        runCatching { aec?.release() }
        runCatching { ns?.release() }
        runCatching { agc?.release() }
        aec = null
        ns = null
        agc = null
    }

    fun routeStatus(): Map<String, Any> {
        refreshBluetoothDevice()
        val bt = bluetoothDevice
        val btConnected = bt != null
        val activeRoute = when {
            btConnected && preferBluetooth -> "bluetooth"
            else -> "builtin"
        }
        val deviceName = runCatching { bt?.productName?.toString() ?: "" }
            .getOrDefault("")
        return mapOf(
            "bluetoothConnected" to btConnected,
            "bluetoothDeviceName" to deviceName,
            "activeRoute" to activeRoute,
            "aecAvailable" to AcousticEchoCanceler.isAvailable(),
            "nsAvailable" to NoiseSuppressor.isAvailable(),
            "aecEnabled" to aecEnabled,
            "preferBluetooth" to preferBluetooth,
        )
    }

    fun close() {
        releaseEffects()
        deactivateRoute()
        runCatching {
            audioManager.unregisterAudioDeviceCallback(deviceCallback)
        }
    }

    private fun refreshBluetoothDevice() {
        val btTypes = buildSet {
            add(AudioDeviceInfo.TYPE_BLUETOOTH_SCO)
            add(AudioDeviceInfo.TYPE_BLUETOOTH_A2DP)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                add(AudioDeviceInfo.TYPE_BLE_HEADSET)
            }
        }
        bluetoothDevice = runCatching {
            audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS)
                .firstOrNull { it.type in btTypes }
                ?: audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                    .firstOrNull { it.type in btTypes }
        }.getOrNull()
    }
}
