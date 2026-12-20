package me.mitlist

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * me.mitlist/haptics (plan 072, law 5): haptics that follow a motion
 * instead of a tap. Android 11+ composes them from primitives; on older
 * phones, or where the motor has no primitives, every call answers false and
 * the app plays its plain haptic (lib/utils/haptics.dart).
 *
 * - penStroke {durationMs, intensity}: a soft grain of low ticks for the
 *   stroke's length, ending in a tick as the pen lifts.
 * - success: a light tick and a firmer click 70 ms later.
 */
object HapticsChannel {
    private const val CHANNEL = "me.mitlist/haptics"

    fun register(messenger: BinaryMessenger, context: Context) {
        val vibrator = vibratorOf(context.applicationContext)
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "penStroke" -> {
                    val duration = (call.argument<Int>("durationMs") ?: 300).coerceIn(60, 1200)
                    val intensity = (call.argument<Double>("intensity") ?: 1.0).toFloat().coerceIn(0.2f, 1f)
                    result.success(penStroke(vibrator, duration, intensity))
                }
                "success" -> result.success(success(vibrator))
                else -> result.notImplemented()
            }
        }
    }

    private fun vibratorOf(context: Context): Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

    private fun supports(vibrator: Vibrator?, vararg primitives: Int): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        if (vibrator == null || !vibrator.hasVibrator()) return false
        return vibrator.areAllPrimitivesSupported(*primitives)
    }

    private fun penStroke(vibrator: Vibrator?, durationMs: Int, intensity: Float): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        val low = VibrationEffect.Composition.PRIMITIVE_LOW_TICK
        val tick = VibrationEffect.Composition.PRIMITIVE_TICK
        if (!supports(vibrator, low, tick)) return false
        // The grain: one low tick every ~45 ms along the stroke, faint, a
        // little stronger at the turn (the middle), then the lift's tick.
        val grains = (durationMs / 45).coerceIn(2, 20)
        val gap = durationMs / (grains + 1)
        val composition = VibrationEffect.startComposition()
        for (i in 0 until grains) {
            val t = i.toFloat() / grains
            val swell = 0.25f + 0.2f * (1f - kotlin.math.abs(t - 0.4f) * 2f).coerceAtLeast(0f)
            composition.addPrimitive(low, (swell * intensity).coerceIn(0.05f, 1f), if (i == 0) 0 else gap)
        }
        composition.addPrimitive(tick, (0.7f * intensity).coerceIn(0.1f, 1f), gap)
        vibrator!!.vibrate(composition.compose())
        return true
    }

    private fun success(vibrator: Vibrator?): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        val tick = VibrationEffect.Composition.PRIMITIVE_TICK
        val click = VibrationEffect.Composition.PRIMITIVE_CLICK
        if (!supports(vibrator, tick, click)) return false
        vibrator!!.vibrate(
            VibrationEffect.startComposition()
                .addPrimitive(tick, 0.5f)
                .addPrimitive(click, 0.8f, 70)
                .compose(),
        )
        return true
    }
}
