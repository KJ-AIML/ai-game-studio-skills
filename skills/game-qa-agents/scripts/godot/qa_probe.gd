extends Node
## Gameplay QA probe (Godot 4.x). Generalised from PolyDock app/debug/qa/qa_probe.gd.
## Instantiates the REAL game scene, autoplays it like a scripted player, and logs JSON Lines in the
## schema read by ../analyze_probe.py: per-frame actor state, contact-frame tool<->ball distance,
## every gameplay signal, sound and haptic request. Debug-only: lives under res://debug/qa/.
##
##   godot --headless --path <proj> res://debug/qa/qa_probe.tscn -- --scene=res://game/main.tscn \
##       --dur=60 --seed=3 --log=/tmp/qa/run.jsonl [--offset=0|--spread=150] [--miss=0.1] [--latency=130]
##   windowed captures (needs a window, not --headless):
##       godot --path <proj> --resolution 1280x720 res://debug/qa/qa_probe.tscn -- ... \
##       --cap-dir=/abs/dir --cap-from=1.5 --cap-to=7.5 --cap-every=2
##
## Adapt the four ADAPTER functions to your game; keep everything else. Rules:
##  - Measure what the PLAYER SEES (drawn ball, skinned bones), not only the simulation state.
##    PolyDock's re-test had to switch to ball_view.ball_position() once the drawn ball diverged.
##  - Seed every random choice (--seed) so a bug report repro is exact.
##  - Read private state via get("_name") only in debug code; never edit game code from QA.

const SIGNALS := ["ball_hit", "ball_bounced", "point_ended", "match_ended", "serve_toss", "call_made"]

var game: Node
var _a := {}                 ## parsed --key=value args
var _rng := RandomNumberGenerator.new()
var _f: FileAccess
var _t0 := 0
var _frame := 0
var _pending: Array = []     ## [deliver_ms, payload] simulated input latency queue
var _armed_for := ""
var _fire_at := 1 << 30
var _tool_off := {}          ## actor id -> tool-head offset in socket space (cached AABB)


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		_a[kv[0]] = kv[1] if kv.size() > 1 else ""
	_rng.seed = int(_a.get("seed", "3"))
	Engine.max_fps = 60                         # deterministic-ish frame pacing on fast desktops
	if _a.has("log"):
		_f = FileAccess.open(String(_a["log"]), FileAccess.WRITE)
	game = load(String(_a.get("scene", "res://main.tscn"))).instantiate()
	add_child(game)
	for sig in SIGNALS:
		if game.has_signal(sig):
			# bind the name; varargs-style handler below copes with any arity up to 4
			game.connect(sig, _on_sig.bind(sig))
	_setup_match()
	_t0 = Time.get_ticks_msec()
	_ev("setup", {"humans": _human_ids(), "teams": _teams(), "args": _a})


# ------------------------------------------------------------------ ADAPTER (edit per game)

## Configure the match (mode, characters, handedness, which slots are bots) via the game's API.
func _setup_match() -> void:
	if game.has_method("debug_start"):
		game.debug_start(String(_a.get("mode", "1vbot")), int(_a.get("seed", "3")))


## id -> Node3D for every character on the field (humans and bots).
func _actors() -> Dictionary:
	var out := {}
	for n in get_tree().get_nodes_in_group("qa_actor"):   # or read game.slots, etc.
		out[str(n.get("actor_id"))] = n
	return out


## The ball as drawn on screen (prefer the visual node over the physics state).
func _ball_pos() -> Vector3:
	var b: Node3D = get_tree().get_first_node_in_group("qa_ball") as Node3D
	return b.global_position if b else Vector3.INF


## Who should swing next and when the ideal hit time is (ms, engine ticks). Return {} if nobody.
func _next_hit() -> Dictionary:
	if game.has_method("debug_receiver_id") and game.has_method("debug_pending_sweet_ms"):
		return {"id": game.debug_receiver_id(), "sweet_ms": game.debug_pending_sweet_ms(), "key": str(game.get("rally"))}
	return {}


## Deliver one player input to the game (here: a swing at a given peak time).
func _send_input(id: int, peak_ms: int, strength: float) -> void:
	if game.has_method("debug_swing"):
		game.debug_swing(id, peak_ms, strength)


func _human_ids() -> Array:
	return [1]


func _teams() -> Dictionary:
	return {}


# ------------------------------------------------------------------ logging core

func _ev(kind: String, d: Dictionary) -> void:
	d["ev"] = kind
	d["t"] = (Time.get_ticks_msec() - _t0) / 1000.0
	d["f"] = _frame
	var line := JSON.stringify(d)
	if _f:
		_f.store_line(line)
	if kind != "frame" and kind != "sfx":
		print("[qa] ", line.left(300))   # human-readable trace on stdout, full data in the file


func _on_sig(a0: Variant = null, a1: Variant = null, a2: Variant = null, a3: Variant = null, sig := "") -> void:
	# bind() appends the name after the real args, so it lands in the first unused slot
	var args := [a0, a1, a2, a3]
	var name := sig
	if name == "":
		for i in range(args.size() - 1, -1, -1):
			if args[i] is String and SIGNALS.has(args[i]):
				name = args[i]
				args.resize(i)
				break
	var d := {"name": name, "args": str(args).left(300)}
	if name == "ball_hit" and args[0] != null:
		d["actor"] = str(args[0])
	_ev("event", d)
	if name == "point_ended" and args[0] != null:
		_ev("point", {"winner_team": args[0], "reason": str(args[1]) if args.size() > 1 else ""})


## Call from your sound bank subclass / bus hook (see sfx_logger.gd) for every play request.
func log_sfx(id: String, played: bool) -> void:
	_ev("sfx", {"id": id, "played": played})


## Call from the haptic routing hook for every haptic request.
func log_haptic(pid: int, pattern: String) -> void:
	_ev("haptic", {"pid": pid, "pattern": pattern})


func _process(_delta: float) -> void:
	_frame += 1
	var now := Time.get_ticks_msec()
	var t := (now - _t0) / 1000.0
	_autoplay(now)
	if not _a.has("nolog-frames"):
		_log_frame()
	_capture(t)
	if t >= float(_a.get("dur", "20")):
		_ev("end", {})
		if _f:
			_f.close()
		get_tree().quit()


## Scripted player: hits at sweet spot + offset (fixed --offset or random ±--spread), misses with
## probability --miss, and delivers the input --latency ms late (real phones: ~100-150 ms).
func _autoplay(now: int) -> void:
	for i in range(_pending.size() - 1, -1, -1):
		if now >= _pending[i][0]:
			var p: Array = _pending[i][1]
			_pending.remove_at(i)
			_send_input(p[0], p[1], p[2])
	var nh := _next_hit()
	if nh.is_empty() or int(nh.get("id", 0)) == 0 or int(nh.get("sweet_ms", -1)) < 0:
		return
	var key := "%s-%s" % [nh.id, nh.get("key", "")]
	if key != _armed_for:
		_armed_for = key
		var sp := int(_a.get("spread", "150"))
		var off := int(_a["offset"]) if _a.has("offset") else _rng.randi_range(-sp, sp)
		if _rng.randf() < float(_a.get("miss", "0.0")):
			off = 600                                   # far outside any timing window
		_fire_at = int(nh.sweet_ms) + off
	if now >= _fire_at:
		var strength := _rng.randf_range(8.0, 15.0)
		_pending.append([_fire_at + int(_a.get("latency", "0")), [int(nh.id), _fire_at, strength]])
		_fire_at = 1 << 30


func _log_frame() -> void:
	var acts := {}
	for id in _actors():
		var n: Node3D = _actors()[id]
		var d := {"p": _v(n.global_position)}
		if "velocity" in n:
			d["v"] = _v(n.velocity)
		if n.has_method("is_stepping"):
			d["stepping"] = n.is_stepping()           # locomotion clip actually stepping?
		var anim := n.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if anim:
			d["anim"] = String(anim.current_animation)
		var sk := n.find_child("Skeleton3D", true, false) as Skeleton3D
		if sk:
			d["foot_l"] = _v(_bone(sk, "Foot_L"))       # rename to your rig's foot bones
			d["foot_r"] = _v(_bone(sk, "Foot_R"))
			d["tool"] = _v(_tool_head(id, n))
		acts[id] = d
	_ev("frame", {"actors": acts, "ball": _v(_ball_pos())})


## Call at the ANIMATION's contact frame (clip time reaches its contact time), not at the gameplay
## hit event: the gap between the two is exactly the bug class "remote hit" (PolyDock QA1-01/02).
func log_contact(id: String, is_bot: bool) -> void:
	var n: Node3D = _actors().get(id)
	if n == null:
		return
	var anim := n.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_ev("contact", {"actor": id, "bot": is_bot, "tool": _v(_tool_head(id, n)), "ball": _v(_ball_pos()),
		"anim": String(anim.current_animation) if anim else ""})


func _bone(sk: Skeleton3D, bone: String) -> Vector3:
	var i := sk.find_bone(bone)
	return sk.global_transform * sk.get_bone_global_pose(i).origin if i >= 0 else Vector3.INF


## Tool head centre from the merged AABB of meshes under a socket node (cached in socket space).
## For a racket: the shaft points +Y from the grip, the hoop centre = top minus half its width.
func _tool_head(id: String, n: Node3D) -> Vector3:
	var sock := n.find_child("RacketSocket", true, false) as Node3D
	if sock == null:
		return Vector3.INF
	if not _tool_off.has(id):
		var box := AABB()
		var first := true
		for mi in sock.find_children("*", "MeshInstance3D", true, false):
			var x: Transform3D = sock.global_transform.affine_inverse() * (mi as MeshInstance3D).global_transform
			var b: AABB = x * (mi as MeshInstance3D).get_aabb()
			box = b if first else box.merge(b)
			first = false
		var w := maxf(box.size.x, box.size.z)
		_tool_off[id] = Vector3(box.get_center().x, box.end.y - w * 0.5, box.get_center().z)
	return sock.global_transform * _tool_off[id]


func _v(p: Vector3) -> Array:
	return [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)]


## Frame captures for evidence. No-op headless (there is no framebuffer).
func _capture(t: float) -> void:
	if not _a.has("cap-dir") or DisplayServer.get_name() == "headless":
		return
	if t < float(_a.get("cap-from", "0")) or t > float(_a.get("cap-to", "0")):
		return
	if _frame % int(_a.get("cap-every", "3")) != 0:
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var w := int(_a.get("cap-w", "960"))
	img.resize(w, int(w * img.get_height() / float(img.get_width())), Image.INTERPOLATE_BILINEAR)
	img.save_jpg("%s/f%04d_t%05.2f.jpg" % [String(_a["cap-dir"]), _frame, t], 0.8)
