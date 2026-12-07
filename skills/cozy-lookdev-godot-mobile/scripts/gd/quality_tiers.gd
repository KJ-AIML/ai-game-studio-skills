extends RefCounted
## Graphics quality tiers with save/restore. Generic version of PolyDock
## app/cartridges/tennis_brothers/env/quality.gd (Godot 4.7, Mobile renderer).
##   "desktop"     : MSAA 2x, glow on, soft shadows LOW, 2048 shadow atlas, full 3D scale.
##   "tablet_high" : mobile default. 3D scale 0.67, MSAA 2x, glow off, soft shadows VERY_LOW,
##                   1024 atlas. Measured ~58-60 FPS, GPU ~12.5 ms on Adreno 732 (Xiaomi Pad 7).
##   "tablet_low"  : 3D scale 0.5, MSAA off + FXAA, hard shadows, glow off.
## "auto" -> tablet_high when OS.has_feature("mobile"), else desktop.
## `-- --gfx=<tier>` overrides on any machine; profiling flags: --msaa=0|2|4 --shadowq=0..3
## --scale3d=0.5..1 --shadows=0 --fxaa=1. Android has no command line: fill `debug_args` from a
## debug boot scene instead.
## FSR1 upscaling exists only on Forward+; on Mobile the scaler is bilinear.

const TIERS := ["desktop", "tablet_high", "tablet_low"]

static var debug_args: PackedStringArray = []


static func args() -> Array:
	return Array(OS.get_cmdline_user_args()) + Array(debug_args)


static func resolve(setting: String = "auto") -> String:
	var wanted := setting
	for a in args():
		if a.begins_with("--gfx="):
			wanted = a.substr(6)
	if wanted == "auto" or not TIERS.has(wanted):
		if wanted != "auto":
			push_warning("unknown graphics tier '%s'; using auto" % wanted)
		return "tablet_high" if OS.has_feature("mobile") else "desktop"
	return wanted


## RenderingServer has no getters for the shadow filter/atlas: read the project baseline so
## restore() can put the engine back when the 3D scene leaves (menus, other games).
static func project_shadow_baseline() -> Dictionary:
	var base := "rendering/lights_and_shadows/directional_shadow/"
	return {
		"soft_q": int(ProjectSettings.get_setting_with_override(base + "soft_shadow_filter_quality")),
		"atlas": int(ProjectSettings.get_setting_with_override(base + "size")),
		"atlas_16": bool(ProjectSettings.get_setting_with_override(base + "16_bits")),
	}


static func apply(vp: Viewport, env: Environment, sun: DirectionalLight3D, tier: String) -> Dictionary:
	var prev := {"scale": vp.scaling_3d_scale, "mode": vp.scaling_3d_mode, "msaa": vp.msaa_3d,
		"ssaa": vp.screen_space_aa, "env": env, "glow": env.glow_enabled}
	prev.merge(project_shadow_baseline())
	var tablet := tier.begins_with("tablet")
	var low := tier == "tablet_low"
	if tablet:
		var fsr_ok := RenderingServer.get_current_rendering_method() == "forward_plus"
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if fsr_ok else Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = 0.5 if low else 0.67
	vp.msaa_3d = Viewport.MSAA_DISABLED if low else Viewport.MSAA_2X # MSAA also feeds alpha-to-coverage
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if low else Viewport.SCREEN_SPACE_AA_DISABLED
	env.glow_enabled = not tablet
	var q := RenderingServer.SHADOW_QUALITY_SOFT_LOW
	if low:
		q = RenderingServer.SHADOW_QUALITY_HARD
	elif tablet:
		q = RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW
	RenderingServer.directional_soft_shadow_filter_set_quality(q)
	RenderingServer.directional_shadow_atlas_set_size(1024 if tablet else 2048, true)
	_debug_overrides(vp, sun)
	return prev


static func _debug_overrides(vp: Viewport, sun: DirectionalLight3D) -> void:
	for a in args():
		var kv := String(a).trim_prefix("--").split("=", true, 1)
		if kv.size() < 2:
			continue
		match kv[0]:
			"msaa":
				vp.msaa_3d = {"0": Viewport.MSAA_DISABLED, "2": Viewport.MSAA_2X, "4": Viewport.MSAA_4X}.get(kv[1], vp.msaa_3d)
			"shadowq":
				RenderingServer.directional_soft_shadow_filter_set_quality(int(kv[1]) as RenderingServer.ShadowQuality)
			"scale3d":
				vp.scaling_3d_scale = float(kv[1])
			"shadows":
				sun.shadow_enabled = kv[1] != "0"
			"fxaa":
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if kv[1] == "1" else Viewport.SCREEN_SPACE_AA_DISABLED


static func restore(vp: Viewport, prev: Dictionary) -> void:
	if prev.is_empty():
		return
	if is_instance_valid(vp):
		vp.scaling_3d_scale = prev["scale"]
		vp.scaling_3d_mode = prev["mode"]
		vp.msaa_3d = prev["msaa"]
		vp.screen_space_aa = prev["ssaa"]
	RenderingServer.directional_soft_shadow_filter_set_quality(prev["soft_q"] as RenderingServer.ShadowQuality)
	RenderingServer.directional_shadow_atlas_set_size(prev["atlas"], prev["atlas_16"])
	if prev["env"] != null:
		(prev["env"] as Environment).glow_enabled = prev["glow"]
