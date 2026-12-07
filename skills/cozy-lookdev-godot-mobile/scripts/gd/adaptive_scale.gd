extends Node
## Adaptive 3D render scale for mobile tiers. Generic version of the logic in PolyDock
## app/cartridges/tennis_brothers/scenes/court.gd (v0.5.2+).
## Steps DOWN once (0.67 -> 0.5) when average GPU > 13 ms or frame > 18.5 ms over 3 s,
## steps back UP once after 20 s under 8 ms GPU and 17.5 ms frame. Only the scale changes:
## MSAA / shadow / glow changes would create new pipelines mid-play (compile hitch).
## Add as a child of the 3D scene on tablet tiers; `-- --no-adapt` disables.

signal scale_changed(scale_3d: float)

const DOWN_GPU_MS := 13.0
const DOWN_FRAME_MS := 18.5 ## ~54 FPS; a 60 Hz vsync frame is 16.7 ms, so not 15
const DOWN_S := 3.0
const UP_GPU_MS := 8.0
const UP_FRAME_MS := 17.5
const UP_S := 20.0
const LOW_SCALE := 0.5

var stepped_down := false
var _went_up := false
var _base_scale := 1.0
var _vp_rid: RID
var _acc := 0.0
var _gpu_sum := 0.0
var _frame_sum := 0.0
var _frames := 0


func _ready() -> void:
	if OS.get_cmdline_user_args().has("--no-adapt"):
		set_process(false)
		return
	_base_scale = get_viewport().scaling_3d_scale
	_vp_rid = get_viewport().get_viewport_rid()
	# Never switch measuring off again: a perf probe may be reading the same viewport.
	RenderingServer.viewport_set_measure_render_time(_vp_rid, true)
	_reset()


func _process(delta: float) -> void:
	_acc += delta
	_frames += 1
	_frame_sum += delta * 1000.0
	_gpu_sum += RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid)
	var gpu := _gpu_sum / _frames
	var frame := _frame_sum / _frames
	if not stepped_down and _acc >= DOWN_S:
		if _base_scale > LOW_SCALE and (gpu > DOWN_GPU_MS or frame > DOWN_FRAME_MS):
			_set_scale(LOW_SCALE, true, gpu, frame)
		else:
			_reset()
	elif stepped_down and not _went_up and _acc >= UP_S:
		if gpu < UP_GPU_MS and frame < UP_FRAME_MS:
			_went_up = true
			_set_scale(_base_scale, false, gpu, frame)
		else:
			_reset()


func _set_scale(s: float, down: bool, gpu: float, frame: float) -> void:
	get_viewport().scaling_3d_scale = s
	stepped_down = down
	print("[adaptive] 3D scale -> %.2f (gpu %.1f ms, frame %.1f ms)" % [s, gpu, frame])
	scale_changed.emit(s)
	_reset()


func _reset() -> void:
	_acc = 0.0
	_gpu_sum = 0.0
	_frame_sum = 0.0
	_frames = 0
