# Kotlin Godot Android plugin v2: code walkthrough

Worked example: PolyDock `android-plugin/plugin/src/main/java/dev/polydock/android/`
(`PolyDockPlugin.kt` 135 lines, `SensorStream.kt` 147, `Haptics.kt` 77) and the GDScript side
`app/core/device/core_device.gd`. A trimmed, renamed copy is in
[`../scripts/android-plugin/`](../scripts/android-plugin/).

## Why a plugin at all

| Need | Godot built-in | Plugin |
| --- | --- | --- |
| Fused orientation without compass | none (`Input` has accel, gravity, gyro, magnetometer) | `TYPE_GAME_ROTATION_VECTOR` |
| Rate | sampled once per frame | 100 Hz (HONOR: rotation vector up to 500 Hz, gyro 200 Hz) |
| Gravity-free acceleration | compute yourself | `TYPE_LINEAR_ACCELERATION` |
| Vibration patterns | `Input.vibrate_handheld(ms, amplitude)` only | `VibrationEffect` waveforms + primitives |
| Receive UDP broadcast | dropped on many phones | `WifiManager.MulticastLock` |
| Keep screen on reliably | `DisplayServer.screen_set_keep_on` | + `FLAG_KEEP_SCREEN_ON` |

## Project layout

```text
android-plugin/
├── settings.gradle.kts        include(":plugin"), google() + mavenCentral()
├── build.gradle.kts           AGP + Kotlin versions = Godot template's config.gradle
├── gradle/wrapper/…           Gradle version = template's
└── plugin/
    ├── build.gradle.kts       com.android.library, compileSdk 36, minSdk 24, JDK 17,
    │                          compileOnly("org.godotengine:godot:<ver>.stable"),
    │                          Copy task: outputs/aar/*.aar → app/addons/<name>/bin/
    └── src/main/
        ├── AndroidManifest.xml   permissions + <meta-data android:name="org.godotengine.plugin.v2.<Name>"
        │                                                android:value="<fq.class.Name>"/>
        └── java/<pkg>/{Plugin,SensorStream,Haptics}.kt
app/addons/<name>/
├── plugin.cfg                 [plugin] name/description/version/script="export_plugin.gd"
├── export_plugin.gd           EditorExportPlugin: _get_android_libraries() → bin/<name>-{debug|release}.aar
└── bin/                       built AARs (commit them, or build in CI)
```

The `meta-data` name suffix **must equal** `getPluginName()`; GDScript gets the object with
`Engine.get_singleton("<Name>")`. Enable the editor plugin in `project.godot` (`[editor_plugins]`)
or the AAR is never packed. `_supports_platform()` returns `platform is EditorExportPlatformAndroid`.

## Plugin class

```kotlin
class MotionPlugin(godot: Godot) : GodotPlugin(godot) {
    override fun getPluginName() = "MotionPlugin"
    @UsedByGodot fun startSensors(periodUs: Int): Boolean   // remembered for resume
    @UsedByGodot fun stopSensors()
    @UsedByGodot fun sensorsRunning(): Boolean
    @UsedByGodot fun drainSamples(): ByteArray               // → PackedByteArray
    @UsedByGodot fun sampleBytes(): Int                      // 44, lets GDScript assert the layout
    @UsedByGodot fun droppedSamples(): Long
    @UsedByGodot fun sensorAvailability(): Dictionary        // org.godotengine.godot.Dictionary
    @UsedByGodot fun vibrate(pattern: Int, intensity: Float, durationMs: Int)
    @UsedByGodot fun acquireMulticastLock(): Boolean
    @UsedByGodot fun releaseMulticastLock()
    @UsedByGodot fun setKeepScreenOn(on: Boolean)            // runOnUiThread
    override fun onMainPause() / onMainResume() / onMainDestroy()
}
```

- Only `@UsedByGodot` methods are callable; parameter/return types must be Godot-convertible
  (`Int`, `Long`, `Float`, `Boolean`, `String`, `ByteArray`, `Dictionary`, arrays).
- `activity` may be null early; use `requireNotNull(activity).applicationContext` lazily.
- GDScript calls arrive on the **Godot render/main thread**; `onMain*` lifecycle callbacks on the
  **Android UI thread**. Anything both touch goes under one lock.

## SensorStream: threading and the packed buffer

```kotlin
@Synchronized fun start(periodUs: Int): Boolean {
    if (running) return true
    val rv = sm.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR) ?: return false
    val gen = synchronized(lock) { generation++; buffer.clear(); buffered = 0; generation }
    val t = HandlerThread("MotionSensors").also { it.start() }
    val l = Listener(gen)                         // fresh listener, own scratch arrays
    sm.registerListener(l, rv, periodUs, Handler(t.looper))
    sm.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)?.let { sm.registerListener(l, it, periodUs, Handler(t.looper)) }
    sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE)?.let { sm.registerListener(l, it, periodUs, Handler(t.looper)) }
    …; running = true; return true
}
```

- One sample per **rotation vector** event (the primary clock) carrying the latest accel/gyro.
  `SensorManager.getQuaternionFromVector(q, values)` returns **w, x, y, z**: reorder to x, y, z, w.
- `event.timestamp` is `elapsedRealtimeNanos` on modern devices: `/ 1_000_000` → ms, stored as u32
  (wraps every ~49.7 days; the host unwraps). Expose `sensorClockMs()` = `SystemClock.elapsedRealtime()`
  for diagnostics.
- Record: `u32 t_ms, f32 qx qy qz qw, f32 ax ay az (m/s², gravity removed, device frame),
  f32 gx gy gz (rad/s, device frame)` = 44 bytes little-endian (`ByteOrder.LITTLE_ENDIAN`).
- Ring of 256 records. Overflow = reader stalled (app paused, long frame): clear, count `dropped`,
  keep streaming fresh data. Never block the sensor thread on the reader.
- `drain()` copies `buffered * 44` bytes out and resets, under the lock.
- **Generation guard**: `append(gen, …)` returns if `gen != generation`. `stop()` bumps the
  generation, unregisters the listener, `quitSafely()`s the thread. Late events already queued on
  the old looper can no longer leak a stale sample into a new stream.

GDScript decode (one call per frame, reject garbage):

```gdscript
static func decode_samples(bytes: PackedByteArray) -> Array[Sample]:
    var out: Array[Sample] = []
    for i in bytes.size() / SAMPLE_BYTES:
        var o := i * SAMPLE_BYTES
        var q := Quaternion(bytes.decode_float(o + 4), bytes.decode_float(o + 8), bytes.decode_float(o + 12), bytes.decode_float(o + 16))
        if not q.is_finite() or q.length_squared() <= 0.5:
            continue                      # zero quaternion: sensor not warmed up
        …
```

## Lifecycle: the QA2-01 bug and its fix

Original code stopped sensors in `onMainPause()` and had no `onMainResume()`; GDScript called
`start_sensors()` once in `_ready()`. After screen-off / HOME / a call the phone streamed nothing
until the app was killed (buttons still worked, so it looked like "swings don't register").

Fix in three layers (each alone is enough; together they survive OEM quirks):

1. **Plugin remembers intent**: `sensorsWanted` + `sensorPeriodUs` set in `startSensors()`,
   cleared in `stopSensors()`/`onMainDestroy()`. `onMainPause()` stops the stream (battery) but keeps
   `sensorsWanted`; `onMainResume()` restarts if wanted. All four under `synchronized(sensorLock)`.
2. **GDScript re-applies on resume**: the controller node handles
   `NOTIFICATION_APPLICATION_RESUMED` and `NOTIFICATION_APPLICATION_FOCUS_IN` →
   `device.on_app_resumed()` → restart sensors if wanted and not running, re-set keep-screen-on,
   re-acquire the multicast lock.
3. **Stall watchdog** in `drain_samples(now_ms)`: sensors wanted but no samples for
   `SENSOR_STALL_MS = 1500` → stop + start, then double the wait up to `30000` ms; first sample
   resets it. Count restarts (`sensor_restarts`) and show them in the controller's debug line.

Also on resume after ≥ 1 s away: `client.reconnect_now()` (see protocol reference), because the
host has probably timed the phone out by then.

## Haptics

```kotlin
val amp = (intensity.coerceIn(0f, 1f) * 255).toInt().coerceIn(1, 255)
when (pattern) {
    HIT    -> createWaveform(longArrayOf(0, head, dur - head), intArrayOf(0, amp, amp / 3), -1)  // head = dur/3
    HEAVY  -> if (primitives) startComposition().addPrimitive(PRIMITIVE_THUD, a).addPrimitive(PRIMITIVE_CLICK, a, 40).compose()
              else createOneShot(dur, 255)
    CHARGE -> createWaveform(longArrayOf(0, s, s, s, s), intArrayOf(0, amp/4, amp/2, amp*3/4, amp), -1)
    else   -> createOneShot(dur, amp)                                                         // TAP
}
vibrator.cancel(); vibrator.vibrate(effect)
```

- Pattern ids are shared with the SDK enum (`TAP=0, HIT=1, HEAVY=2, CHARGE=3`): document that in
  both files.
- Clamp duration (1–2000 ms) on both sides. Report `has_vibrator`, `amplitude_control`,
  `primitives` for the debug screen; cheap phones fall back to one-shot.
- Route by **phone player id**, not by game slot (a phone may play slot 3). Rate-limit on the host
  (30 ms per player, HEAVY exempt).

## GDScript wrapper (`CoreDevice`)

- `create()`: `Engine.has_singleton(NAME)` → plugin, else a **desktop simulator** that produces the
  same packets (keyboard tilt, Space/B = bell-shaped 150 ms swing at 12 rad/s). Whole pipeline runs on
  a Mac; tests use the simulator with explicit `now_ms`.
- API: `start_sensors(rate_hz)`, `stop_sensors()`, `drain_samples(now_ms)`, `on_app_resumed()`,
  `vibrate(event)`, `acquire/release_multicast_lock()`, `keep_screen_on(on)`, `device_id()`,
  `sensor_availability()`, `haptic_info()`, `is_simulated()`.
- `device_id()`: `OS.get_unique_id()`; empty on desktop → `"sim-%s-%d" % [OS.get_name(), OS.get_process_id()]`.
- Axes: Android world is z-up, device z out of the screen; Godot is y-up, -z forward. Map vectors
  `(x, y, z) → (x, z, -y)` and quaternions by their vector part `Quaternion(q.x, q.z, -q.y, q.w)`; it is
  a proper rotation (test it: mapped rotations of mapped vectors agree).

Skeleton: [`../scripts/godot/device_bridge.gd`](../scripts/godot/device_bridge.gd).

## Verify on the device

```sh
adb shell dumpsys sensorservice | grep -iE 'game_rotation_vector|gyroscope\(|linear_acceleration'   # all three present
adb logcat | grep -iE 'godot|MotionPlugin'
```

Controller debug line (PolyDock): `P1 · sending 100 Hz · RTT 6 ms · RIGHT · sensor restarts 0`.
Host per-player stats: `rate_hz`, cumulative `loss`, `recent_loss` (1 s window: cumulative loss
hides recovery), `rtt_ms`, `received`.
