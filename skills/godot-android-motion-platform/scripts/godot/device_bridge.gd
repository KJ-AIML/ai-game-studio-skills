class_name CoreDevice
extends RefCounted
## Hardware access for the running device: motion sensors, vibration, multicast lock, screen.
## Uses the "MotionPlugin" Android singleton when present, a desktop simulator otherwise, so
## the whole pipeline (and the tests) run on a Mac. Skeleton distilled from PolyDock
## app/core/device/core_device.gd. Keep this the ONLY place that touches the plugin.
##
## Usage (controller scene):
##   var device := CoreDevice.create()
##   func _ready(): device.acquire_multicast_lock(); device.start_sensors(100)
##   func _process(_d): for s in device.drain_samples(): client.send_sensor(s)
##   func _notification(what):
##       if what in [NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN]:
##           device.on_app_resumed()

const SINGLETON := "MotionPlugin"
const SAMPLE_BYTES := 44                ## must equal SensorStream.SAMPLE_BYTES (Kotlin)
## Sensors wanted but no sample for this long → restart the stream; each fruitless restart
## doubles the wait up to the cap, and the first sample resets it.
const SENSOR_STALL_MS := 1500
const SENSOR_STALL_MAX_MS := 30000


## One decoded sample (replace with your protocol's packet class).
class Sample:
	var timestamp_ms := 0                ## phone clock, u32
	var quat := Quaternion.IDENTITY      ## Android device→world (z up); convert with to_godot_*()
	var lin_accel := Vector3.ZERO        ## m/s², gravity removed, device frame
	var gyro := Vector3.ZERO             ## rad/s, device frame


var _android: Object = null
var simulator: Simulator = null
var _sensor_rate_hz := 0                ## > 0 while sensors are wanted (survives pause/resume)
var _last_sample_ms := 0
var _stall_ms := SENSOR_STALL_MS
var _keep_screen_on := false
var _multicast_wanted := false
var sensor_restarts := 0                ## diagnostics: show it on the controller screen


static func create() -> CoreDevice:
	var d := CoreDevice.new()
	if Engine.has_singleton(SINGLETON):
		d._android = Engine.get_singleton(SINGLETON)
		assert(int(d._android.sampleBytes()) == SAMPLE_BYTES, "plugin sample layout changed")
	else:
		d.simulator = Simulator.new()
	return d


func is_simulated() -> bool:
	return _android == null


## Stable per phone. Desktop has none: one per process, so two simulated controllers on one
## machine don't take over each other's slot.
func device_id() -> String:
	var id := OS.get_unique_id()
	return id if not id.is_empty() else "sim-%s-%d" % [OS.get_name(), OS.get_process_id()]


func sensor_availability() -> Dictionary:
	if _android:
		return _android.sensorAvailability()
	return { "game_rotation_vector": true, "linear_acceleration": true, "gyroscope": true, "simulated": true }


func start_sensors(rate_hz: int = 100, now_ms: int = Time.get_ticks_msec()) -> bool:
	_sensor_rate_hz = rate_hz
	_last_sample_ms = now_ms
	_stall_ms = SENSOR_STALL_MS
	if _android:
		var ok: bool = _android.startSensors(int(1_000_000 / rate_hz))
		if not ok:
			_sensor_rate_hz = 0          # no game rotation vector: nothing to keep alive
		return ok
	simulator.start(rate_hz, now_ms)
	return true


func stop_sensors() -> void:
	_sensor_rate_hz = 0
	if _android:
		_android.stopSensors()
	else:
		simulator.running = false


## Call on NOTIFICATION_APPLICATION_RESUMED / FOCUS_IN. The plugin restarts sensors in
## onMainResume() too; re-applying from here makes either side alone sufficient.
func on_app_resumed(now_ms: int = Time.get_ticks_msec()) -> void:
	if _sensor_rate_hz > 0:
		_restart_sensors(false, now_ms)
	if _keep_screen_on:
		keep_screen_on(true)
	if _multicast_wanted:
		acquire_multicast_lock()


## Once per frame. Includes the stall watchdog.
func drain_samples(now_ms: int = Time.get_ticks_msec()) -> Array[Sample]:
	var out: Array[Sample] = decode_samples(_android.drainSamples()) if _android else simulator.drain(now_ms)
	if not out.is_empty() or _sensor_rate_hz == 0:
		_last_sample_ms = now_ms
		_stall_ms = SENSOR_STALL_MS
	elif now_ms - _last_sample_ms > _stall_ms:
		_restart_sensors(true, now_ms)
		_stall_ms = mini(_stall_ms * 2, SENSOR_STALL_MAX_MS)
	return out


## force=false: start only if stopped (resume). force=true: stop + start (stall).
func _restart_sensors(force: bool, now_ms: int) -> void:
	_last_sample_ms = now_ms
	if _android:
		var running: bool = _android.sensorsRunning()
		if running and not force:
			return
		if running:
			_android.stopSensors()
		_android.startSensors(int(1_000_000 / _sensor_rate_hz))
	else:
		if simulator.running and not force:
			return
		simulator.start(_sensor_rate_hz, now_ms)
	sensor_restarts += 1


## pattern: 0 TAP, 1 HIT, 2 HEAVY, 3 CHARGE (same ids as Haptics.kt and the SDK enum).
func vibrate(pattern: int, intensity: float, duration_ms: int) -> void:
	if _android:
		_android.vibrate(pattern, clampf(intensity, 0.0, 1.0), clampi(duration_ms, 1, 2000))
	else:
		simulator.last_haptic = [pattern, intensity, duration_ms]


func acquire_multicast_lock() -> bool:
	_multicast_wanted = true
	return _android.acquireMulticastLock() if _android else true


func release_multicast_lock() -> void:
	_multicast_wanted = false
	if _android:
		_android.releaseMulticastLock()


func keep_screen_on(on: bool) -> void:
	_keep_screen_on = on
	DisplayServer.screen_set_keep_on(on)
	if _android:
		_android.setKeepScreenOn(on)


static func decode_samples(bytes: PackedByteArray) -> Array[Sample]:
	var out: Array[Sample] = []
	for i in bytes.size() / SAMPLE_BYTES:
		var o := i * SAMPLE_BYTES
		var s := Sample.new()
		s.timestamp_ms = bytes.decode_u32(o)
		s.quat = Quaternion(bytes.decode_float(o + 4), bytes.decode_float(o + 8), bytes.decode_float(o + 12), bytes.decode_float(o + 16))
		s.lin_accel = Vector3(bytes.decode_float(o + 20), bytes.decode_float(o + 24), bytes.decode_float(o + 28))
		s.gyro = Vector3(bytes.decode_float(o + 32), bytes.decode_float(o + 36), bytes.decode_float(o + 40))
		if s.quat.is_finite() and s.quat.length_squared() > 0.5:   # zero quat = sensor warming up
			out.append(s)
	return out


## Android (x, y, z) z-up → Godot (x, z, -y) y-up. A proper rotation, so quaternions map by
## their vector part.
static func to_godot_vec(v: Vector3) -> Vector3:
	return Vector3(v.x, v.z, -v.y)


static func to_godot_quat(q: Quaternion) -> Quaternion:
	return Quaternion(q.x, q.z, -q.y, q.w)


## Desktop stand-in: 100 Hz samples, keyboard tilt, bell-shaped swings (12 rad/s peak, 150 ms).
class Simulator:
	const SWING_MS := 150
	var rate_hz := 100
	var running := false
	var orientation := Quaternion.IDENTITY
	var last_haptic: Array = []
	var _last_ms := 0
	var _swing_start := -100000
	var _swing_dir := 1.0
	var _swing_strength := 1.0

	func start(p_rate_hz: int, now_ms: int) -> void:
		rate_hz = p_rate_hz
		running = true
		_last_ms = now_ms

	## yaw around Android world z (up), pitch around device x, radians.
	func rotate(yaw: float, pitch: float) -> void:
		orientation = (Quaternion(Vector3(0, 0, 1), yaw) * orientation * Quaternion(Vector3(1, 0, 0), pitch)).normalized()

	## direction +1 forehand / -1 backhand; strength 0..1.5.
	func swing(direction: float = 1.0, strength: float = 1.0, now_ms: int = Time.get_ticks_msec()) -> void:
		_swing_start = now_ms
		_swing_dir = signf(direction)
		_swing_strength = strength

	func drain(now_ms: int) -> Array[Sample]:
		var out: Array[Sample] = []
		if not running:
			return out
		var step := 1000.0 / rate_hz
		var t := float(_last_ms) + step
		while t <= now_ms:
			out.append(_sample(int(t)))
			t += step
		_last_ms = int(t - step)
		return out

	func _sample(t_ms: int) -> Sample:
		var s := Sample.new()
		s.timestamp_ms = t_ms & 0xFFFFFFFF
		s.quat = orientation
		var dt := t_ms - _swing_start
		if dt >= 0 and dt <= SWING_MS:
			var k := sin(float(dt) / SWING_MS * PI) * _swing_strength
			s.gyro = Vector3(0, 0, 12.0 * k * _swing_dir)
			s.lin_accel = Vector3(25.0 * k, 0, 0)
		return s
