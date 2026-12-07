extends Node
## Flow-test fixture for a motion sports match (from Tennis Brothers tests/match_test_base.gd).
## Drives the REAL match scene with a fake clock: no _process, no real time, seeded RNG,
## deterministic bots, every gameplay signal logged. Extend it from test files:
##   extends "res://cartridges/<id>/tests/flow_test_base.gd"
## Works with a runner that injects `t` (asserter) and adds Node tests to the tree.
##
## The game must provide:
##   _tick(now_ms: int, delta: float)          whole frame; _process only forwards to it
##   _rng: RandomNumberGenerator               seeded here
##   bot_level / bot_fault_chance / bot_error_chance   knobs set here
##   _pd_start(players), _pd_swing(event)      SDK hooks
##   debug_pending_sweet_ms() -> int           human sweet spot (or toss apex) in ms, -1 if none
##   debug_receiver_id() -> int                phone id expected to swing next, 0 if none
##   _plan (Dictionary, empty when no hit is planned), flow, rally, is_game_over()
##   signals: match_ended, call_made, haptic_requested, point_ended, ball_hit, …
##
## SDK dependency (PolyDock's platform SDK, global classes): PDPlayer (new(id, name, color,
## handedness), slot_color(id), Handedness.RIGHT/LEFT) and PDSwingEvent (built in _swing()). Rename
## them to your SDK's types, or swap in your own small classes with the same fields; haptic events
## are logged duck-typed (any object/Dictionary the game emits; PolyDock: PDHapticEvent with
## player_id, pattern, intensity, duration_ms).

const MAIN := "res://cartridges/<id>/main.tscn"     ## ← your match scene
const FRAME_MS := 16
const IN_PLAY := 2                                  ## your Flow.IN_PLAY value
const TOSS := 5                                     ## your Flow.TOSS value

var t                               ## asserter injected by the runner
var cart: Node
var now := 100000                   ## fake wall clock (ms); start well above 0
var hands := {}                     ## player id -> PDPlayer.Handedness
## Signal logs. Lambdas capture locals BY VALUE: always log into members / containers.
var ended: Array = []
var calls: Array = []
var haptics: Array = []
var hits: Array = []


func after_each() -> void:
	if cart:
		cart.queue_free()


func _new_cart() -> void:
	cart = load(MAIN).instantiate()
	add_child(cart)
	cart.set_process(false)                 # time only moves in _step()
	cart._rng.seed = 11
	cart.bot_fault_chance = Vector2.ZERO
	cart.bot_error_chance = 0.0
	cart.bot_level = "wall"                 # never misses: deterministic flows
	cart.match_ended.connect(func(s: Dictionary) -> void: ended.append(s))
	cart.call_made.connect(func(k: String, info: Dictionary) -> void: calls.append([k, info]))
	cart.haptic_requested.connect(func(e) -> void: haptics.append(e))   # duck-typed
	cart.ball_hit.connect(func(slot: int, shot: int, power: float, grade: int, pos: Vector3) -> void:
		hits.append({ "slot": slot, "pos": pos, "now": now, "grade": grade }))


## Starts a mode with a phone for every human slot. Adapt `setup` to your mode table.
func _start(setup: Dictionary) -> void:
	_new_cart()
	cart.set_match_setup(setup)
	var players: Array[PDPlayer] = []
	for id in setup.near + setup.far:
		if not setup.bots.has(id):
			players.append(PDPlayer.new(id, "P%d" % id, PDPlayer.slot_color(id), hands.get(id, PDPlayer.Handedness.RIGHT)))
	cart._pd_start(players)


func _step() -> void:
	now += FRAME_MS
	cart._tick(now, FRAME_MS / 1000.0)


## A swing that PEAKED at peak_ms, delivered now (deliver later than the peak to simulate
## latency). settle: step until a planned hit has launched.
func _swing(id: int, peak_ms: int, yaw: float = 11.0, modifier: bool = false, settle: bool = true) -> void:
	var e := PDSwingEvent.new()
	e.player_id = id
	e.host_time_ms = peak_ms
	e.yaw_rate = yaw
	e.peak_gyro = Vector3(0, 0, yaw)
	e.modifier_held = modifier
	cart._pd_swing(e)
	if settle:
		for i in 60:
			if cart._plan.is_empty():
				break
			_step()


## Until human `id` (any if 0) has a rally ball pending; serves any human toss on its apex.
## Returns the sweet spot ms, -1 on timeout.
func _until_pending(id: int = 0, max_steps: int = 1500) -> int:
	for i in max_steps:
		_step()
		var r: int = cart.debug_receiver_id()
		if r == 0:
			continue
		if cart.flow == TOSS:
			var apex: int = cart.debug_pending_sweet_ms()
			if now >= apex:
				_swing(r, apex, 12.0)
			continue
		if id == 0 or r == id:
			return cart.debug_pending_sweet_ms()
	return -1


func _until_toss(id: int, max_steps: int = 1500) -> int:
	for i in max_steps:
		_step()
		if cart.flow == TOSS and cart.debug_receiver_id() == id:
			return cart.debug_pending_sweet_ms()
	return -1


## Waits for id's ball and swings exactly on the sweet spot.
func _hit(id: int) -> bool:
	var sweet := _until_pending(id)
	if sweet < 0:
		return false
	while now < sweet:
		_step()
	_swing(id, sweet)
	return true


func _serve(id: int, offset_ms: int, yaw: float = 12.0) -> void:
	var apex := _until_toss(id)
	t.ok(apex >= 0, "P%d toss is up" % id)
	while now < apex + maxi(offset_ms, 0):
		_step()
	_swing(id, apex + offset_ms, yaw)


func _steps_until(cond: Callable, max_steps: int = 1500) -> bool:
	for i in max_steps:
		_step()
		if cond.call():
			return true
	return false


# ---------------------------------------------------------------- example acceptance tests
# Copy into a test file that extends this fixture and adapt names.

## Late swing in the window whose event arrives 120 ms after its peak still hits.
func example_late_arriving_swing_still_hits() -> void:
	var sweet := _until_pending(1)
	var peak := sweet + 240 - 40               # inside the late edge
	while now < peak + 120:                    # event arrives 120 ms later
		_step()
	_swing(1, peak)
	t.eq(hits.size() > 0, true, "late-arriving in-window swing hits")


## Statistical: simulated kid (±150 ms, 10 % whiffs) vs the friendly bot wins 30–70 % of points.
func example_friendly_bot_win_share() -> void:
	cart.bot_level = "friendly"
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var won := [0, 0]                           # container: lambdas capture by value
	cart.point_ended.connect(func(side: int, _r: String, _res: Dictionary) -> void: won[side] += 1)
	var off := 0
	var armed := -1
	for i in 60000:
		_step()
		if cart.debug_receiver_id() == 1:
			var sw: int = cart.debug_pending_sweet_ms()
			if armed != cart.rally * 10 + cart.flow:   # new ball: draw this swing's error once
				armed = cart.rally * 10 + cart.flow
				off = 450 if rng.randf() < 0.1 else rng.randi_range(-150, 150)
			if now >= sw + off:
				_swing(1, sw + off, rng.randf_range(8.0, 13.0), false, false)
		if won[0] + won[1] >= 40:
			break
	var share := float(won[0]) / maxf(won[0] + won[1], 1)
	t.ok(share >= 0.3 and share <= 0.7, "kid wins %.0f %% of points" % (share * 100.0))
