extends RefCounted
## Event-driven swing detector (never integrates acceleration). From PolyDock
## app/core/motion/core_swing_detector.gd. Platform-side: add `class_name CoreSwingDetector`
## in core, or preload() it. Feed one sample per sensor packet, in HOST time.
##
##   IDLE ──(|ω| > start_gyro or |a| > start_accel)──▶ ACTIVE
##   ACTIVE: track peak |ω| (vector, q_rel, time); fire when |ω| < release_ratio·peak after
##           min_active_ms, or when max_active_ms elapses
##   fire:   weak peak (|ω| < min_peak_gyro and |a| < min_peak_accel) → IDLE, no cooldown
##           else emit SwingEvent and COOLDOWN until peak + cooldown_ms (follow-through)
##
## Feed UNFILTERED lin_accel/gyro (a low-pass flattens 100 ms swings); filter only for display.
## Event latency vs the peak: up to the release (≤ max_active_ms) + network → judge hits by
## event.host_time_ms (the peak), keep targets pending ~150 ms after their window.

enum State { IDLE, ACTIVE, COOLDOWN }


class SwingEvent:
	var player_id := 0
	var host_time_ms := 0                   ## at the peak, host clock
	var duration_ms := 0                    ## start → peak
	var peak_lin_accel := 0.0               ## m/s², magnitude
	var peak_gyro := Vector3.ZERO           ## rad/s at the peak, device frame
	var yaw_rate := 0.0                     ## peak_gyro · yaw_axis; sign = swing direction
	var q_rel_at_peak := Quaternion.IDENTITY
	var modifier_held := false              ## button held at any time during the swing

	## +1 forehand side, -1 backhand side, for a right/left-handed player.
	func swing_side(left_handed: bool) -> int:
		var s := 1 if yaw_rate >= 0.0 else -1
		return -s if left_handed else s


# Tunables: shipped tennis defaults at 100 Hz (tune live in a sandbox, write back here).
var start_gyro := 4.0          ## rad/s
var start_accel := 10.0        ## m/s²
var min_peak_gyro := 6.0       ## rad/s: weaker swings ignored …
var min_peak_accel := 14.0     ## m/s²: … unless acceleration is strong
var release_ratio := 0.7
var min_active_ms := 30
var max_active_ms := 140
var cooldown_ms := 300
## Device axis whose angular velocity means "the swing" for this grip. Racket-handle grip
## (screen up, top towards the screen): device z. Bat/club grips differ: make it per game.
var yaw_axis := Vector3(0, 0, 1)

var player_id := 0
var state: State = State.IDLE

var _start_ms := 0
var _cooldown_until := 0
var _peak_gyro_mag := 0.0
var _peak_accel_mag := 0.0
var _peak_gyro := Vector3.ZERO
var _peak_q := Quaternion.IDENTITY
var _peak_ms := 0
var _modifier_during := false


func _init(p_player_id: int = 0) -> void:
	player_id = p_player_id


## One sample (host-clock ms). Returns a SwingEvent when a swing fires, else null.
func feed(t_ms: int, lin_accel: Vector3, gyro: Vector3, q_rel: Quaternion, modifier: bool = false) -> SwingEvent:
	var g := gyro.length()
	var a := lin_accel.length()
	if state == State.COOLDOWN:
		if t_ms < _cooldown_until:
			return null
		state = State.IDLE
	if state == State.IDLE:
		if g <= start_gyro and a <= start_accel:
			return null
		state = State.ACTIVE
		_start_ms = t_ms
		_peak_gyro_mag = 0.0
		_peak_accel_mag = 0.0
		_modifier_during = false
	_modifier_during = _modifier_during or modifier
	_peak_accel_mag = maxf(_peak_accel_mag, a)
	if g >= _peak_gyro_mag:
		_peak_gyro_mag = g
		_peak_gyro = gyro
		_peak_q = q_rel
		_peak_ms = t_ms
	var elapsed := t_ms - _start_ms
	var released := elapsed >= min_active_ms and g < _peak_gyro_mag * release_ratio
	if not released and elapsed < max_active_ms:
		return null
	return _finish()


func reset() -> void:
	state = State.IDLE


func _finish() -> SwingEvent:
	state = State.COOLDOWN
	_cooldown_until = _peak_ms + cooldown_ms
	if _peak_gyro_mag < min_peak_gyro and _peak_accel_mag < min_peak_accel:
		state = State.IDLE      # a jiggle: no cooldown, so a real swing right after still counts
		return null
	var e := SwingEvent.new()
	e.player_id = player_id
	e.host_time_ms = _peak_ms
	e.duration_ms = _peak_ms - _start_ms
	e.peak_lin_accel = _peak_accel_mag
	e.peak_gyro = _peak_gyro
	e.yaw_rate = _peak_gyro.dot(yaw_axis.normalized())
	e.q_rel_at_peak = _peak_q
	e.modifier_held = _modifier_during
	return e
