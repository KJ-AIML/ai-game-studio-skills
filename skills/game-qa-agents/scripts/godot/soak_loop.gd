extends Node
## Flow soak driver (Godot 4.x). Generalised from PolyDock app/debug/qa2/soak_flow.gd.
## Drives the REAL front-end + match through its input API in a loop for --minutes
## (MENU → MODE → SELECT → MATCH (autoplay) → RESULTS → PLAY AGAIN / MENU), cycling every mode,
## optionally dropping/rejoining players. Samples Performance monitors every 5 s and 3 frames after
## each return to the menu (after queue_free settled) into CSV; prints orphans, hitches, STUCK.
##   godot --path <proj> res://debug/qa2/soak_loop.tscn -- --minutes=12 --csv=/tmp/qa2/soak.csv [--drop]
##
## Reading the result (PolyDock QA2, 33 min / 14 matches): static/video memory and resource count
## rise on first load then plateau = OK; anything that grows linearly per cycle = leak (orphan
## TextureRect +2 per match → QA2-05). Hitches > 50 ms at one transition every time = real
## (kick-off 170-285 ms → QA2-06); stalls at random screens may be the host machine (Mac switching
## 60↔145 Hz caused ~1 s stalls, not a game bug). Do not trust RENDER_TEXTURE_MEM_USED on Metal
## (uint64 underflow); use RENDER_VIDEO_MEM_USED.

const FLOW_SCENE := "res://game/flow.tscn"
const MODES := ["1vbot", "1v1", "2vbot", "2v2"]
const STUCK_MS := 360000            # one screen for 6 min = stuck

var flow: Node
var _args := {}
var _rng := RandomNumberGenerator.new()
var _t0 := 0
var _end_ms := 0
var _csv: FileAccess
var _next_sample := 0
var _frames := PackedFloat32Array()
var _last_us := 0
var _hitches := 0
var _worst_ms := 0.0
var _last_screen := ""
var _screen_since := 0
var _action_at := 0
var _cycle := 0
var _matches := 0
var _stuck := 0
var _mode_i := 0
var _quitting := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else ""
	_rng.seed = int(_args.get("seed", "7"))
	_t0 = Time.get_ticks_msec()
	_end_ms = _t0 + int(float(_args.get("minutes", "10")) * 60000.0)
	_csv = FileAccess.open(String(_args.get("csv", "/tmp/qa2/soak.csv")), FileAccess.WRITE)
	_csv.store_line("t_s,tag,screen,cycle,matches,fps,frame_p95_ms,frame_worst_ms,hitches_50ms,static_mb,video_mb,objects,nodes,resources,orphans,draw_calls")
	flow = load(FLOW_SCENE).instantiate()
	add_child(flow)
	_last_us = Time.get_ticks_usec()


# ------------------------------------------------------------------ ADAPTER (edit per game)

func _screen() -> String:
	return str(flow.get("screen"))           # e.g. "MENU", "MODE", "SELECT", "MATCH", "RESULTS"


func _drive(screen: String, now: int) -> void:
	# Press the buttons a player would press on each screen, through the same API the
	# controllers use (never by calling internal state setters).
	match screen:
		"MENU":
			if now >= _end_ms:
				_finish()
				return
			flow.call("debug_press", 1, "A")
		"MODE":
			flow.call("debug_pick_mode", MODES[_mode_i % MODES.size()])
		"SELECT":
			flow.call("debug_press", 1, "A")
		"MATCH":
			pass                              # autoplay inputs here (see qa_probe.gd _autoplay)
		"RESULTS":
			flow.call("debug_press", 1, "A" if _cycle % 2 == 0 else "B")   # PLAY AGAIN / MENU


# ------------------------------------------------------------------ core loop

func _process(_delta: float) -> void:
	if _quitting:
		return
	var now := Time.get_ticks_msec()
	var us := Time.get_ticks_usec()
	var ft := (us - _last_us) / 1000.0
	_last_us = us
	_frames.append(ft)
	if ft > 50.0 and now - _t0 > 3000:
		_hitches += 1
		print("[soak] hitch %.1f ms at t=%.1f screen=%s" % [ft, (now - _t0) / 1000.0, _screen()])
	_worst_ms = maxf(_worst_ms, ft)
	if now >= _next_sample:
		_next_sample = now + 5000
		_sample("tick")
	var sc := _screen()
	if sc != _last_screen:
		print("[soak] t=%.1f screen %s -> %s (cycle %d, matches %d)" % [(now - _t0) / 1000.0, _last_screen, sc, _cycle, _matches])
		_last_screen = sc
		_screen_since = now
		_action_at = now + 1200
		if sc == "MENU":
			_cycle += 1
			_mode_i += 1
			_snap_menu.call_deferred()
		elif sc == "MATCH":
			_matches += 1
	if now - _screen_since > STUCK_MS:
		_stuck += 1
		push_error("[soak] STUCK on screen %s for %d s" % [sc, STUCK_MS / 1000])
		_screen_since = now
	if now >= _action_at:
		_action_at = now + 700
		_drive(sc, now)


func _snap_menu() -> void:
	for i in 3:                                  # let queue_free()d nodes go first
		await get_tree().process_frame
	var d := _sample("menu")
	if d.orphans > 0:
		Node.print_orphan_nodes()                # names the leaking node types


func _sample(tag: String) -> Dictionary:
	var f := _frames.duplicate()
	f.sort()
	var p95: float = f[int(0.95 * (f.size() - 1))] if f.size() > 0 else 0.0
	var worst: float = f[f.size() - 1] if f.size() > 0 else 0.0
	_frames.clear()
	var d := {
		"static_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		"video_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
	}
	_csv.store_line("%.1f,%s,%s,%d,%d,%d,%.2f,%.2f,%d,%.1f,%.1f,%d,%d,%d,%d,%d" % [
		(Time.get_ticks_msec() - _t0) / 1000.0, tag, _screen(), _cycle, _matches,
		Engine.get_frames_per_second(), p95, worst, _hitches, d.static_mb, d.video_mb,
		d.objects, d.nodes, d.resources, d.orphans,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	_csv.flush()
	if tag == "menu":
		print("[soak] MENU cycle %d: static %.1f MB video %.1f MB objects %d resources %d orphans %d" % [
			_cycle, d.static_mb, d.video_mb, d.objects, d.resources, d.orphans])
	return d


func _finish() -> void:
	_quitting = true
	print("[soak] DONE t=%.0fs cycles=%d matches=%d hitches(>50ms)=%d worst=%.1f ms stuck=%d" % [
		(Time.get_ticks_msec() - _t0) / 1000.0, _cycle, _matches, _hitches, _worst_ms, _stuck])
	Node.print_orphan_nodes()
	_csv.close()
	get_tree().quit()
