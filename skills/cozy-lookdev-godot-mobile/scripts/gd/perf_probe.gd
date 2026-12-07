extends Node
## On-device perf probe + A/B sweep. Generic version of PolyDock app/debug/lookdev/game_perf.gd.
## Loads the real game scene (with bots/autoplay so the frame is representative), settles 3 s,
## measures N s, prints one grep-able line per config. Run it on the TARGET device; desktop
## numbers only rank changes, they do not predict the tablet.
##   godot --path app --rendering-method mobile --rendering-driver vulkan \
##     res://debug/perf_probe.tscn -- --sweep
## (macOS Metal reports gpu_ms = 0: use --rendering-driver vulkan via MoltenVK.)
## On Android there is no command line: a debug boot button sets `extra_args` before loading.
## Read results with: adb logcat -d | grep -E "PERF_PROBE|PERF_SWEEP"

@export_file("*.tscn") var game_scene := "res://debug/autoplay_match.tscn"
const Quality := preload("quality_tiers.gd")

## label -> extra flags understood by quality_tiers.gd / your scene (env categories off etc.).
## PolyDock's sweep: base, outline_all, outline_none, avatar_shadow_off, fxaa_no_msaa,
## scale_0.6, shadows_off, crowd_off, foliage_off.
const SWEEP := [
	["base", []],
	["fxaa_no_msaa", ["--msaa=0", "--fxaa=1"]],
	["scale_0.6", ["--scale3d=0.6"]],
	["shadows_off", ["--shadows=0"]],
	["shadowq_hard", ["--shadowq=0"]],
]

static var extra_args: PackedStringArray = []


func _ready() -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var configs: Array = SWEEP if _has("--sweep") else [["single", []]]
	for cfg in configs:
		var a := PackedStringArray(extra_args)
		a.append("--no-adapt") # adaptive scale would hide the cost being measured
		a.append_array(PackedStringArray(cfg[1]))
		Quality.debug_args = a
		var p0 := _pipelines()
		var h: Node = load(game_scene).instantiate()
		add_child(h)
		await get_tree().create_timer(3.0).timeout
		var p_settle := _pipelines()
		var frames := PackedFloat32Array()
		var gpus := PackedFloat32Array()
		var t0 := Time.get_ticks_usec()
		var last := t0
		while (Time.get_ticks_usec() - t0) / 1e6 < float(_val("--seconds=", "4")):
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			frames.append((now - last) / 1000.0)
			last = now
			gpus.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		print("PERF_SWEEP %-16s gpu avg=%.2f p95=%.2f | frame avg=%.2f p95=%.2f worst=%.2f | draws=%d prims=%d | vmem=%.0fMB | pipelines load=%d in_window=%d" % [
			cfg[0], _avg(gpus), _pct(gpus, 0.95), _avg(frames), _pct(frames, 0.95), _pct(frames, 1.0),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			p_settle - p0, _pipelines() - p_settle])
		h.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	Quality.debug_args = PackedStringArray()
	get_tree().quit()


func _pipelines() -> int:
	return int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE)
		+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION)
		+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW))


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


func _all_args() -> Array:
	return Array(OS.get_cmdline_user_args()) + Array(extra_args)


func _has(flag: String) -> bool:
	return _all_args().has(flag)


func _val(prefix: String, default: String) -> String:
	for a in _all_args():
		if String(a).begins_with(prefix):
			return String(a).substr(prefix.length())
	return default
