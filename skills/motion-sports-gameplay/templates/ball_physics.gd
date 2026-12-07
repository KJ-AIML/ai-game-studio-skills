extends RefCounted
## Predictable arcade ball (from Tennis Brothers logic/ball_physics.gd): gravity + per-shot
## "spin drop" until the first bounce, then plain gravity; no drag, so every flight is closed
## form and the game can predict the bounce and the contact (sweet spot) exactly: landing-ring
## telegraph, auto-move, bot reach checks and contact planning all depend on it.
## Axes: x across, y up, z along the court, net plane z = 0.

enum Shot { FLAT, TOPSPIN, SLICE, LOB }

const GRAVITY := 9.81
const BALL_RADIUS := 0.033
const HALF_LENGTH := 11.885                 ## baseline |z|
const DOUBLES_HALF_WIDTH := 5.485
const NET_HEIGHT_CENTER := 0.914
const NET_HEIGHT_POST := 1.07
const SPIN_DROP := { Shot.FLAT: 0.0, Shot.TOPSPIN: 5.0, Shot.SLICE: -2.5, Shot.LOB: 0.0 }
const BOUNCE_RESTITUTION := { Shot.FLAT: 0.72, Shot.TOPSPIN: 0.80, Shot.SLICE: 0.55, Shot.LOB: 0.70 }
const BOUNCE_FRICTION := { Shot.FLAT: 0.80, Shot.TOPSPIN: 0.90, Shot.SLICE: 0.65, Shot.LOB: 0.75 }
const NET_CLEARANCE := { Shot.FLAT: 0.25, Shot.TOPSPIN: 0.55, Shot.SLICE: 0.20, Shot.LOB: 2.5 }
## Sweet spot rules.
const CONTACT_MAX_HEIGHT := 1.35            ## default racket height when the receiver's is unknown
const CONTACT_MAX_DELAY := 0.65             ## never later than this after the bounce …
const CONTACT_MIN_DELAY := 0.12
const CONTACT_MAX_BEHIND := 1.5             ## … nor this far behind the baseline: take it on the rise

var pos := Vector3.ZERO
var vel := Vector3.ZERO
var shot: Shot = Shot.FLAT
var bounces := 0
var time := 0.0                             ## seconds since launch (ball time; may be warped)


static func flight_gravity(p_shot: Shot) -> float:
	return GRAVITY + float(SPIN_DROP[p_shot])


static func net_height_at(x: float) -> float:
	var k := clampf(absf(x) / (DOUBLES_HALF_WIDTH + 0.914), 0.0, 1.0)
	return lerpf(NET_HEIGHT_CENTER, NET_HEIGHT_POST, k)


## Launch velocity landing on `target` after `flight_time`, lengthening the flight 6 % per try
## until the ball's bottom clears the tape by NET_CLEARANCE[shot].
static func solve_launch(from: Vector3, target: Vector3, p_shot: Shot, flight_time: float) -> Vector3:
	var g := flight_gravity(p_shot)
	var need: float = NET_CLEARANCE[p_shot]
	var t := maxf(flight_time, 0.2)
	var v := Vector3.ZERO
	for i in 40:
		v = _ballistic(from, target, g, t)
		var h := height_at_net(from, v, g)
		if is_nan(h) or h - BALL_RADIUS >= net_height_at(_x_at_net(from, v)) + need:
			break
		t *= 1.06
	return v


## No clearance search: e.g. a serve meant to hit the tape.
static func ballistic(from: Vector3, target: Vector3, p_shot: Shot, flight_time: float) -> Vector3:
	return _ballistic(from, target, flight_gravity(p_shot), maxf(flight_time, 0.2))


static func _ballistic(from: Vector3, target: Vector3, g: float, t: float) -> Vector3:
	var v := Vector3((target.x - from.x) / t, 0.0, (target.z - from.z) / t)
	v.y = (BALL_RADIUS - from.y + 0.5 * g * t * t) / t
	return v


static func height_at_net(from: Vector3, v: Vector3, g: float) -> float:
	if is_zero_approx(v.z) or from.z * v.z > 0.0:
		return NAN
	var tn := -from.z / v.z
	return from.y + v.y * tn - 0.5 * g * tn * tn


static func _x_at_net(from: Vector3, v: Vector3) -> float:
	return from.x if is_zero_approx(v.z) else from.x + v.x * (-from.z / v.z)


func launch(from: Vector3, v: Vector3, p_shot: Shot) -> void:
	pos = from
	vel = v
	shot = p_shot
	bounces = 0
	time = 0.0


## Advance by dt (use 120 Hz substeps). Returns true if the ball bounced in this step.
func step(dt: float) -> bool:
	time += dt
	var g := flight_gravity(shot) if bounces == 0 else GRAVITY
	vel.y -= g * dt
	pos += vel * dt
	if pos.y <= BALL_RADIUS and vel.y < 0.0:
		pos.y = BALL_RADIUS
		vel = bounce_velocity(vel, shot if bounces == 0 else Shot.FLAT)
		bounces += 1
		return true
	return false


static func bounce_velocity(v: Vector3, p_shot: Shot) -> Vector3:
	var f: float = BOUNCE_FRICTION[p_shot]
	var e: float = BOUNCE_RESTITUTION[p_shot]
	return Vector3(v.x * f, -v.y * e, v.z * f)


## Closed-form prediction of a fresh flight (call right after launch()).
## contact_height: the RECEIVER'S racket-head height at its clip's contact frame.
func predict(contact_height: float = CONTACT_MAX_HEIGHT) -> Dictionary:
	var g := flight_gravity(shot)
	var tl := _time_to_ground(g)
	var land := pos + Vector3(vel.x, 0.0, vel.z) * tl
	land.y = BALL_RADIUS
	var vb := bounce_velocity(Vector3(vel.x, vel.y - g * tl, vel.z), shot)
	var tc := contact_delay(vb.y, contact_height)
	var limit := HALF_LENGTH + CONTACT_MAX_BEHIND
	if tc > CONTACT_MAX_DELAY or absf(land.z + vb.z * tc) > limit:
		tc = maxf(rise_delay(vb.y, contact_height), CONTACT_MIN_DELAY)
	var z_end := land.z + vb.z * tc
	if absf(z_end) > limit and not is_zero_approx(vb.z):
		tc = clampf((signf(z_end) * limit - land.z) / vb.z, CONTACT_MIN_DELAY, tc)
	var contact := land + Vector3(vb.x, 0.0, vb.z) * tc
	contact.y = BALL_RADIUS + vb.y * tc - 0.5 * GRAVITY * tc * tc
	return {
		"land_time": time + tl, "land_pos": land,
		"contact_time": time + tl + tc, "contact_pos": contact,
		"apex_after_bounce": BALL_RADIUS + vb.y * vb.y / (2.0 * GRAVITY),
	}


## Position `t` s after launch of a fresh flight, through the first bounce (same as step()).
func pos_at(t: float) -> Vector3:
	var g := flight_gravity(shot)
	var tl := _time_to_ground(g)
	if t <= tl:
		return pos + vel * t + Vector3(0.0, -0.5 * g * t * t, 0.0)
	var land := pos + Vector3(vel.x, 0.0, vel.z) * tl
	var vb := bounce_velocity(Vector3(vel.x, vel.y - g * tl, vel.z), shot)
	var u := t - tl
	return Vector3(land.x + vb.x * u, BALL_RADIUS + vb.y * u - 0.5 * GRAVITY * u * u, land.z + vb.z * u)


func _time_to_ground(g: float) -> float:
	var a := 0.5 * g
	var b := -vel.y
	var c := BALL_RADIUS - pos.y
	return (-b + sqrt(maxf(b * b - 4.0 * a * c, 0.0))) / (2.0 * a)


## Seconds after the bounce when a ball rising at vy passes `height` going up (apex if never).
static func rise_delay(vy: float, height: float) -> float:
	var disc := vy * vy - 2.0 * GRAVITY * (height - BALL_RADIUS)
	return vy / GRAVITY if disc <= 0.0 else (vy - sqrt(disc)) / GRAVITY


## Sweet spot after the bounce: the apex, or the descent through `height` if the apex is higher.
static func contact_delay(vy: float, height: float = CONTACT_MAX_HEIGHT) -> float:
	var apex := BALL_RADIUS + vy * vy / (2.0 * GRAVITY)
	if apex <= height:
		return vy / GRAVITY
	var disc := vy * vy - 2.0 * GRAVITY * (height - BALL_RADIUS)
	return (vy + sqrt(maxf(disc, 0.0))) / GRAVITY
