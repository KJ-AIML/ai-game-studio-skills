extends Node
## On-device soak (Godot 4.x, Android/iOS). Generalised from PolyDock app/debug/qa2/device_soak.gd.
## Warms up shaders/pipelines like the real menus do, runs the real match harness with bots for
## --seconds, and prints one machine-greppable line per --window seconds:
##   SOAK <t_s> <fps> <frame_avg> <frame_p95> <frame_worst> <hitches50> <gpu_avg> <gpu_p95> <scale3d> <static_mb> <video_mb> <objects> <nodes> <orphans> <draws>
## Pair it with scripts/adb_device_soak.sh, which samples thermal/battery/CPU freq/meminfo on the
## host side every 30 s and greps the SOAK lines from logcat.
##
## Android has no command-line args for a normal launch. Two ways in:
##   adb shell am start -n <pkg>/com.godot.game.GodotAppLauncher \
##       --esa command_line_params "res://debug/qa2/device_soak.tscn,--,--seconds=600"
##   or a debug boot screen button that sets DeviceSoak.extra_args (static) before change_scene.

const HARNESS := "res://debug/match_harness.tscn"   # real match with bots + autoplay

static var extra_args: PackedStringArray = []

var _h: Node


func _ready() -> void:
	DisplayServer.screen_set_keep_on(true)            # a sleeping screen ends the soak silently
	var secs := float(_arg("seconds", "600"))
	var win := float(_arg("window", "30"))
	await _warmup()
	_h = load(HARNESS).instantiate()
	add_child(_h)
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var t0 := Time.get_ticks_usec()
	var last := t0
	var wstart := t0
	var frames := PackedFloat32Array()
	var gpus := PackedFloat32Array()
	var total_hitch := 0
	print("SOAK cols: t_s fps frame_avg frame_p95 frame_worst hitches50 gpu_avg gpu_p95 scale3d static_mb video_mb objects nodes orphans draws")
	while (Time.get_ticks_usec() - t0) / 1e6 < secs:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var ft := (now - last) / 1000.0
		last = now
		frames.append(ft)
		if ft > 50.0:
			total_hitch += 1
		gpus.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		_restart_if_over()
		if (now - wstart) / 1e6 >= win:
			var h50 := 0
			for f in frames:
				if f > 50.0:
					h50 += 1
			print("SOAK %.0f %.1f %.2f %.2f %.1f %d %.2f %.2f %.2f %.1f %.1f %d %d %d %d" % [(now - t0) / 1e6,
				frames.size() / ((now - wstart) / 1e6), _avg(frames), _pct(frames, 0.95), _pct(frames, 1.0), h50,
				_avg(gpus), _pct(gpus, 0.95), get_viewport().scaling_3d_scale,
				Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
				Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
				Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
				Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
			frames.clear()
			gpus.clear()
			wstart = now
	print("SOAK DONE hitches50=%d" % total_hitch)
	get_tree().quit()


## ADAPTER: run the same warmup the shipping menus run (pipeline prewarm, shader compile).
func _warmup() -> void:
	await get_tree().process_frame


## ADAPTER: when a match ends, start the next one so the soak keeps rendering gameplay.
func _restart_if_over() -> void:
	pass


func _avg(a: PackedFloat32Array) -> float:
	var s := 0.0
	for v in a:
		s += v
	return s / maxf(1.0, a.size())


func _pct(a: PackedFloat32Array, p: float) -> float:
	if a.is_empty():
		return 0.0
	var b := a.duplicate()
	b.sort()
	return b[clampi(int(round(p * (b.size() - 1))), 0, b.size() - 1)]


func _arg(name: String, default := "") -> String:
	for a in Array(OS.get_cmdline_user_args()) + Array(extra_args):
		if a.begins_with("--" + name + "="):
			return a.substr(name.length() + 3)
	return default
