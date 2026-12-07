extends RefCounted
## Pipeline prewarm under a menu. Pattern from PolyDock app/cartridges/tennis_brothers/env/warmup.gd.
## Draws every material variant the game scene uses for a few frames in the MAIN viewport,
## with the SAME graphics tier (MSAA, FXAA, shadow filter + atlas), underneath an opaque menu,
## so Godot compiles exactly those device pipelines while the menu shows instead of on the
## first rally (~40 ms hitch on an Adreno 732 without it).
## Measured: a hidden SubViewport does NOT work - its pipelines differ from the main viewport's.
## Pairs with the export shader baker (export_presets.cfg `shader_baker/enabled=true`, needs a
## windowed export, not --headless), which ships shader code precompiled; this step compiles
## the pipeline variants on the device.
## Verify with Performance.PIPELINE_COMPILATIONS_SURFACE / _SPECIALIZATION / _DRAW: the count
## inside the measured gameplay window must be 0.
##
## Usage (fire and forget from the menu):  Warmup.run(get_tree(), build_scene_callable)
## `build_scene: Callable(world: Node3D) -> Dictionary` builds the env + one instance of every
## character/prop/VFX/HUD material variant and returns {"sun": DirectionalLight3D, "env": Environment,
## "camera_xform": Transform3D, "fov": float, "tick": Callable(i: int) (optional, e.g. move the ball
## so trails draw)}.

const Quality := preload("quality_tiers.gd")
const FRAMES := 6

static var _state := 0 ## 0 not run, 1 running, 2 done
static var scene_active := 0 ## the real game scene increments this; warmup then keeps its settings


static func is_done() -> bool:
	return _state == 2


static func run(tree: SceneTree, build_scene: Callable) -> void:
	if _state != 0 or tree == null:
		return
	if DisplayServer.get_name() == "headless":
		_state = 2
		return
	_state = 1
	var vp: Viewport = tree.root
	var world := Node3D.new()
	world.name = "PipelineWarmup"
	vp.add_child(world)
	var info: Dictionary = build_scene.call(world)
	var prev := Quality.apply(vp, info["env"], info["sun"], Quality.resolve())
	var cam := Camera3D.new()
	cam.fov = info.get("fov", 40.0)
	world.add_child(cam)
	cam.global_transform = info.get("camera_xform", Transform3D.IDENTITY)
	cam.current = true
	for i in FRAMES:
		if info.has("tick"):
			(info["tick"] as Callable).call(i)
		await tree.process_frame
	if scene_active == 0:
		Quality.restore(vp, prev)
	cam.current = false
	world.queue_free()
	_state = 2
