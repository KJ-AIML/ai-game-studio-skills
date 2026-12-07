extends RefCounted
## Swing → shot mapping as pure static functions (from Tennis Brothers logic/shot_logic.gd +
## tuning.gd). Game-side: no class_name in a cartridge, preload() it. Unit-test every function.
## Units: ms, m, rad/s, degrees. World x = across the court, +x = screen right.

enum Shot { FLAT, TOPSPIN, SLICE, LOB }
enum Timing { EARLY, PERFECT, LATE }

# ---- timing window (ms, relative to the sweet spot) ----
const HIT_WINDOW_EARLY_MS := 260
const HIT_WINDOW_LATE_MS := 240
const PERFECT_MS := 70
const ARRIVAL_GRACE_MS := 150          ## keep the target pending this long after the late edge
const FAR_WINDOW_SCALE := 1.25         ## far-side humans (depth harder to judge)
const SPECIAL_WINDOW_SCALE := 0.7      ## receiving a special shot

# ---- power (forgiving) ----
const POWER_MIN_GYRO := 6.0            ## = detector min peak |ω|
const POWER_FULL_GYRO := 15.0
const POWER_FLOOR := 0.35              ## any detected swing returns the ball
const POWER_OFF_SIDE := 0.85           ## swung the "wrong" way for where the ball is

# ---- aim ----
const AIM_LANE_X := 2.9                ## m, lateral target of a non-centre lane
const AIM_JITTER_X := 0.35

# ---- shot type from racket face at the peak ----
const LOB_PITCH_DEG := 35.0
const TOPSPIN_ROLL_DEG := 25.0
const SLICE_ROLL_DEG := -25.0
const MODIFIER_SHOT := Shot.LOB        ## modifier + no strong tilt: accessible lob for small kids

# ---- out-ball model ----
const LAND_IN_ASSIST := 0.55           ## 0 = raw errors, 1 = never out
const LONG_POWER_FREE := 0.8
const LONG_PER_POWER := 9.0            ## m per unit of power above LONG_POWER_FREE
const LONG_LATE_MS := 120
const LONG_PER_MS := 0.025
const WIDE_MS := 170
const WIDE_PER_MS := 0.03


## 0..1 from swing speed, eased out (half speed ≈ 75 %), floored.
static func power_from_swing(peak_gyro: Vector3, yaw_rate: float) -> float:
	var speed := maxf(peak_gyro.length(), absf(yaw_rate))
	var x := clampf(inverse_lerp(POWER_MIN_GYRO, POWER_FULL_GYRO, speed), 0.0, 1.0)
	var eased := 1.0 - (1.0 - x) * (1.0 - x)
	return lerpf(POWER_FLOOR, 1.0, eased)


## dt_ms = swing PEAK host time − sweet spot.
static func timing_grade(dt_ms: int) -> Timing:
	if dt_ms < -PERFECT_MS:
		return Timing.EARLY
	if dt_ms > PERFECT_MS:
		return Timing.LATE
	return Timing.PERFECT


static func in_window(dt_ms: int, scale: float = 1.0) -> bool:
	return dt_ms >= -HIT_WINDOW_EARLY_MS * scale and dt_ms <= HIT_WINDOW_LATE_MS * scale


## True once a pending human target can be called a miss (late edge + grace for late events).
static func miss_due(dt_now_ms: int, scale: float = 1.0) -> bool:
	return dt_now_ms > HIT_WINDOW_LATE_MS * scale + ARRIVAL_GRACE_MS


## Screen-x side of the body the ball is struck on (+1 right). Mirror controls: same formula on
## both court sides (ADR 0009): the player's right is the screen's right.
static func contact_side(swing_side: int, left_handed: bool) -> int:
	return -swing_side if left_handed else swing_side


## Draw the far avatar (facing the camera) mirrored so its racket is on the player's side.
static func avatar_left_handed(player_left_handed: bool, far_side: bool) -> bool:
	return player_left_handed != far_side


## Lane -1/0/+1 in screen x. Early = pulled cross-court (away from the contact side),
## late = pushed down the line (same side), perfect = centre.
static func aim_lane(dt_ms: int, p_contact_side: int) -> int:
	match timing_grade(dt_ms):
		Timing.EARLY:
			return -signi(p_contact_side) if p_contact_side != 0 else -1
		Timing.LATE:
			return signi(p_contact_side) if p_contact_side != 0 else 1
	return 0


## Racket face (roll, pitch) in degrees from the recentered ANDROID-frame quaternion.
static func face_angles(q_rel: Quaternion) -> Vector2:
	var q := Quaternion(q_rel.x, q_rel.z, -q_rel.y, q_rel.w).normalized()   # Android → Godot axes
	var e := q.get_euler()
	return Vector2(rad_to_deg(e.z), rad_to_deg(e.x))


## swing_dir = sign(yaw_rate): the physical swing direction, identical for both hands and
## sides. Roll is mirrored by it (never by forehand/backhand). Validate signs on real phones.
static func shot_type(roll_deg: float, pitch_deg: float, modifier: bool, swing_dir: int) -> Shot:
	var roll := roll_deg * (1.0 if swing_dir >= 0 else -1.0)
	if pitch_deg >= LOB_PITCH_DEG:
		return Shot.LOB
	if roll >= TOPSPIN_ROLL_DEG:
		return Shot.TOPSPIN
	if roll <= SLICE_ROLL_DEG:
		return Shot.SLICE
	if modifier:
		return MODIFIER_SHOT
	return Shot.FLAT


## Vector2(wide, long) metres a human shot carries past its target. Timing is judged relative
## to the player's window scale, so equal relative timing = equal out risk on both sides.
static func shot_error(dt_ms: int, power: float, assist: float = LAND_IN_ASSIST, window_scale: float = 1.0) -> Vector2:
	dt_ms = int(float(dt_ms) / maxf(window_scale, 0.01))
	var long := maxf(0.0, power - LONG_POWER_FREE) * LONG_PER_POWER
	long += maxf(0.0, float(dt_ms - LONG_LATE_MS)) * LONG_PER_MS
	var wide := maxf(0.0, float(absi(dt_ms) - WIDE_MS)) * WIDE_PER_MS
	return Vector2(wide, long) * (1.0 - clampf(assist, 0.0, 1.0))


## Long = further from the net; wide = further out on the target's side (or the lane's side).
static func apply_error(target: Vector3, err: Vector2, lane: int) -> Vector3:
	var out := target
	out.z += signf(target.z) * err.y
	var side := signf(target.x) if absf(target.x) > 0.05 else float(signi(lane) if lane != 0 else 1)
	out.x += side * err.x
	return out


## Bounce target on the opponent's half. depth = metres from the net; toward_far = hit from near.
static func target_point(lane: int, depth: float, half_width: float, toward_far: bool, jitter_x: float = 0.0, ball_radius: float = 0.033) -> Vector3:
	var x := clampf(lane * AIM_LANE_X + jitter_x, -(half_width - 0.35), half_width - 0.35)
	return Vector3(x, ball_radius, -depth if toward_far else depth)
