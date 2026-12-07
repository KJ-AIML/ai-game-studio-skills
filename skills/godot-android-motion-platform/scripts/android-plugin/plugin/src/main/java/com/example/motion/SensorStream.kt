package com.example.motion

import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * GAME_ROTATION_VECTOR + LINEAR_ACCELERATION + GYROSCOPE on a background HandlerThread.
 * One sample per rotation-vector event (the primary clock) carrying the latest accel/gyro.
 *
 * Packed little-endian record, SAMPLE_BYTES each:
 *   u32 t_ms             SystemClock.elapsedRealtime domain, wraps (host unwraps)
 *   f32 qx, qy, qz, qw   device→world, game frame (no magnetometer)
 *   f32 ax, ay, az       m/s², gravity removed, device frame
 *   f32 gx, gy, gz       rad/s, device frame
 */
class SensorStream(private val sensorManager: SensorManager) {

    companion object {
        const val SAMPLE_BYTES = 44
        private const val MAX_BUFFERED = 256
    }

    private val lock = Any()
    private val buffer: ByteBuffer =
        ByteBuffer.allocate(SAMPLE_BYTES * MAX_BUFFERED).order(ByteOrder.LITTLE_ENDIAN)
    private var buffered = 0
    private var dropped = 0L
    // Bumped under `lock` by every start/stop. A listener appends only while its generation is
    // current, so a late event from a stopped stream (still queued on the old looper) is dropped.
    private var generation = 0L
    private var listener: Listener? = null
    private var thread: HandlerThread? = null

    @Volatile var running = false
        private set

    fun availability(): Map<String, Boolean> = mapOf(
        "game_rotation_vector" to (sensorManager.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR) != null),
        "linear_acceleration" to (sensorManager.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION) != null),
        "gyroscope" to (sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE) != null),
    )

    @Synchronized
    fun start(periodUs: Int): Boolean {
        if (running) return true
        val rv = sensorManager.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR) ?: return false
        val gen = synchronized(lock) {
            generation++
            buffer.clear()
            buffered = 0
            generation
        }
        val t = HandlerThread("MotionSensors").also { it.start() }
        val handler = Handler(t.looper)
        thread = t
        val l = Listener(gen) // fresh listener: its scratch arrays live on its own thread only
        listener = l
        sensorManager.registerListener(l, rv, periodUs, handler)
        sensorManager.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)?.let {
            sensorManager.registerListener(l, it, periodUs, handler)
        }
        sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)?.let {
            sensorManager.registerListener(l, it, periodUs, handler)
        }
        running = true
        return true
    }

    @Synchronized
    fun stop() {
        if (!running) return
        listener?.let { sensorManager.unregisterListener(it) }
        listener = null
        thread?.quitSafely()
        thread = null
        running = false
        synchronized(lock) {
            generation++
            buffer.clear()
            buffered = 0
        }
    }

    /** Returns and clears all buffered samples. */
    fun drain(): ByteArray = synchronized(lock) {
        val out = ByteArray(buffered * SAMPLE_BYTES)
        buffer.flip()
        buffer.get(out)
        buffer.clear()
        buffered = 0
        out
    }

    fun droppedCount(): Long = synchronized(lock) { dropped }

    fun nowMs(): Long = SystemClock.elapsedRealtime()

    private inner class Listener(private val gen: Long) : SensorEventListener {
        private val accel = FloatArray(3)
        private val gyro = FloatArray(3)
        private val quat = FloatArray(4)

        override fun onSensorChanged(event: SensorEvent) {
            when (event.sensor.type) {
                Sensor.TYPE_LINEAR_ACCELERATION -> System.arraycopy(event.values, 0, accel, 0, 3)
                Sensor.TYPE_GYROSCOPE -> System.arraycopy(event.values, 0, gyro, 0, 3)
                Sensor.TYPE_GAME_ROTATION_VECTOR -> {
                    SensorManager.getQuaternionFromVector(quat, event.values) // w, x, y, z
                    val tMs = event.timestamp / 1_000_000L                     // elapsedRealtimeNanos
                    append(gen, tMs, quat[1], quat[2], quat[3], quat[0])
                }
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

        private fun append(gen: Long, tMs: Long, qx: Float, qy: Float, qz: Float, qw: Float) =
            synchronized(lock) {
                if (gen != generation) return@synchronized
                if (buffered >= MAX_BUFFERED) {
                    // Reader stalled: drop the backlog, keep streaming fresh data.
                    buffer.clear()
                    dropped += buffered
                    buffered = 0
                }
                buffer.putInt((tMs and 0xFFFFFFFFL).toInt())
                buffer.putFloat(qx); buffer.putFloat(qy); buffer.putFloat(qz); buffer.putFloat(qw)
                buffer.putFloat(accel[0]); buffer.putFloat(accel[1]); buffer.putFloat(accel[2])
                buffer.putFloat(gyro[0]); buffer.putFloat(gyro[1]); buffer.putFloat(gyro[2])
                buffered++
            }
    }
}
