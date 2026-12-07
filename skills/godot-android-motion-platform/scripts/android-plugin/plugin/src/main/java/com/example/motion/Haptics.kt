package com.example.motion

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

/** Pattern ids are shared with the SDK enum: TAP=0, HIT=1, HEAVY=2, CHARGE=3. Keep both in sync. */
class Haptics(context: Context) {

    private val vibrator: Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

    fun info(): Map<String, Boolean> = mapOf(
        "has_vibrator" to (vibrator?.hasVibrator() == true),
        "amplitude_control" to (vibrator?.hasAmplitudeControl() == true),
        "primitives" to primitivesSupported(),
    )

    fun play(pattern: Int, intensity: Float, durationMs: Int) {
        val v = vibrator ?: return
        if (!v.hasVibrator()) return
        val amp = (intensity.coerceIn(0f, 1f) * 255).toInt().coerceIn(1, 255)
        val dur = durationMs.coerceIn(1, 2000).toLong()
        val effect = when (pattern) {
            1 -> hit(amp, dur)
            2 -> heavy(amp, dur)
            3 -> charge(amp, dur)
            else -> VibrationEffect.createOneShot(dur, amp)
        }
        v.cancel()
        v.vibrate(effect)
    }

    fun cancel() = vibrator?.cancel()

    /** Sharp hit: strong short head, softer tail. */
    private fun hit(amp: Int, dur: Long): VibrationEffect {
        val head = (dur / 3).coerceAtLeast(10)
        return VibrationEffect.createWaveform(longArrayOf(0, head, dur - head), intArrayOf(0, amp, amp / 3), -1)
    }

    /** Thud + click where primitives exist, else a full-strength one-shot. */
    private fun heavy(amp: Int, dur: Long): VibrationEffect {
        if (primitivesSupported()) {
            return VibrationEffect.startComposition()
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_THUD, amp / 255f)
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, amp / 255f, 40)
                .compose()
        }
        return VibrationEffect.createOneShot(dur, 255)
    }

    /** Rising 4-step ramp (a meter filling up). */
    private fun charge(amp: Int, dur: Long): VibrationEffect {
        val step = (dur / 4).coerceAtLeast(10)
        return VibrationEffect.createWaveform(
            longArrayOf(0, step, step, step, step),
            intArrayOf(0, amp / 4, amp / 2, amp * 3 / 4, amp),
            -1,
        )
    }

    private fun primitivesSupported(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        val v = vibrator ?: return false
        return v.areAllPrimitivesSupported(
            VibrationEffect.Composition.PRIMITIVE_THUD,
            VibrationEffect.Composition.PRIMITIVE_CLICK,
        )
    }
}
