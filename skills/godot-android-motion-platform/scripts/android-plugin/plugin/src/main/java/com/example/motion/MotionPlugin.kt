package com.example.motion

import android.content.Context
import android.hardware.SensorManager
import android.net.wifi.WifiManager
import android.view.WindowManager
import org.godotengine.godot.Dictionary
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.UsedByGodot

/**
 * Godot singleton "MotionPlugin" (name must match the manifest meta-data suffix).
 * Wrapped by one GDScript class in core (device_bridge.gd); games never call it directly.
 *
 * Threads: @UsedByGodot methods run on the Godot thread, onMain* callbacks on the Android
 * UI thread. The sensor "wanted" state and the start/stop it implies change together under
 * sensorLock so a pause can never interleave with a start/stop.
 */
class MotionPlugin(godot: Godot) : GodotPlugin(godot) {

    private val appContext: Context by lazy { requireNotNull(activity).applicationContext }
    private val sensors: SensorStream by lazy {
        SensorStream(appContext.getSystemService(Context.SENSOR_SERVICE) as SensorManager)
    }
    private val haptics: Haptics by lazy { Haptics(appContext) }
    private var multicastLock: WifiManager.MulticastLock? = null

    // What GDScript asked for, so the stream survives pause/resume (screen off, HOME, calls).
    private val sensorLock = Any()
    private var sensorsWanted = false
    private var sensorPeriodUs = 10_000

    override fun getPluginName() = "MotionPlugin"

    // --- sensors -------------------------------------------------------------

    @UsedByGodot
    fun sensorAvailability(): Dictionary = Dictionary().apply { putAll(sensors.availability()) }

    /** periodUs 10000 = 100 Hz. False when the phone has no game rotation vector. */
    @UsedByGodot
    fun startSensors(periodUs: Int): Boolean = synchronized(sensorLock) {
        sensorPeriodUs = periodUs
        sensorsWanted = true
        sensors.start(periodUs)
    }

    @UsedByGodot
    fun stopSensors() = synchronized(sensorLock) {
        sensorsWanted = false
        sensors.stop()
    }

    @UsedByGodot
    fun sensorsRunning(): Boolean = sensors.running

    /** All buffered samples since the last call, SensorStream.SAMPLE_BYTES each. Call once per frame. */
    @UsedByGodot
    fun drainSamples(): ByteArray = sensors.drain()

    @UsedByGodot
    fun sampleBytes(): Int = SensorStream.SAMPLE_BYTES

    @UsedByGodot
    fun droppedSamples(): Long = sensors.droppedCount()

    /** Same clock domain as the sample timestamps (elapsedRealtime, ms). */
    @UsedByGodot
    fun sensorClockMs(): Long = sensors.nowMs()

    // --- haptics -------------------------------------------------------------

    @UsedByGodot
    fun hapticInfo(): Dictionary = Dictionary().apply { putAll(haptics.info()) }

    @UsedByGodot
    fun vibrate(pattern: Int, intensity: Float, durationMs: Int) = haptics.play(pattern, intensity, durationMs)

    // --- screen --------------------------------------------------------------

    /** Belt and braces next to DisplayServer.screen_set_keep_on(). */
    @UsedByGodot
    fun setKeepScreenOn(on: Boolean) {
        val act = activity ?: return
        act.runOnUiThread {
            if (on) act.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            else act.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    // --- network -------------------------------------------------------------

    /** Many phones drop incoming UDP broadcast (discovery beacons) without this lock. */
    @UsedByGodot
    fun acquireMulticastLock(): Boolean {
        if (multicastLock?.isHeld == true) return true
        val wifi = appContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager ?: return false
        multicastLock = wifi.createMulticastLock("MotionDiscovery").apply {
            setReferenceCounted(false)
            acquire()
        }
        return true
    }

    @UsedByGodot
    fun releaseMulticastLock() {
        multicastLock?.takeIf { it.isHeld }?.release()
        multicastLock = null
    }

    // --- lifecycle -----------------------------------------------------------

    override fun onMainPause() {
        // Streaming with the screen off wastes battery. sensorsWanted stays set.
        synchronized(sensorLock) { sensors.stop() }
    }

    override fun onMainResume() {
        // Without this the controller never streams again after screen-off (PolyDock QA2-01).
        synchronized(sensorLock) { if (sensorsWanted) sensors.start(sensorPeriodUs) }
    }

    override fun onMainDestroy() {
        synchronized(sensorLock) {
            sensorsWanted = false
            sensors.stop()
        }
        haptics.cancel()
        releaseMulticastLock()
    }
}
