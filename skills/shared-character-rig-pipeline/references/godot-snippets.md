# Generic Godot 4 snippets (drop-in starting points)

`scripts/godot/avatar_reference.gd` is PolyDock's whole avatar (961 lines, tennis-specific
preloads): read it, don't copy it. These are the parts that transfer to any game on the shared
rig, trimmed to the idea. Names (`CHAR_DIR`, clip and bone names) are yours to change.

## Load a character by id, with a fallback

```gdscript
const CHAR_DIR := "res://game/art/characters/"
const DEFAULT_ID := "hero_a"
const LOOPS := [&"Idle", &"Run_Forward"]

var _model: Node3D
var _skel: Skeleton3D
var _anim: AnimationPlayer

func load_character(id: String) -> void:
	if id.is_empty():
		id = DEFAULT_ID
	var path := CHAR_DIR + id + ".glb"
	if ResourceLoader.exists(path):
		var root := (load(path) as PackedScene).instantiate() as Node3D
		_skel = root.find_child("Skeleton3D", true, false) as Skeleton3D
		_anim = root.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if root.find_child("Body", true, false) and _skel and _anim:
			_model = root
			add_child(root)
			_anim.deterministic = true
			_anim.playback_default_blend_time = 0.12
			for clip in LOOPS:                      # loop modes in code, no import slices
				if _anim.has_animation(clip):
					_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			return
		push_warning("character %s incomplete (Body/Skeleton3D/AnimationPlayer)" % id)
		root.free()
	else:
		push_warning("no character GLB for id %s" % id)
	_model = _build_capsule()   # never crash on an unknown id
	add_child(_model)
```

## Run playback rate from ground speed (no foot slide at any scale)

```gdscript
var _stride := 1.0   # planted-foot speed of the run clip, skeleton units / s at rate 1

func run_rate(ground_speed: float) -> float:
	var sc := absf(_skel.global_transform.basis.get_scale().y)   # display × mirror × import scale
	return clampf(ground_speed / maxf(_stride * sc, 0.05), 0.5, 4.4)
```

Measure `_stride` once per character id by forward kinematics over the run clip (no
AnimationMixer, works headless): sample ~72 steps, the lower foot within 4 mm of its minimum height
is planted, take the median of its horizontal speed. Use the skeleton's **world** scale: PolyDock's
first version used the import scale only and slid 40–60 % at display scale 1.2/1.5.

## Layered legs (run under an upper-body action)

```gdscript
class LegLayer extends SkeletonModifier3D:
	const BONES := ["Thigh_L", "Shin_L", "Foot_L", "Thigh_R", "Shin_R", "Foot_R"]
	var anim: Animation          # the run clip
	var time := 0.0              # own clock: time += delta * run_rate(speed)
	var leg_yaw := 0.0           # turn legs to the motion line; spine counter-rotates
	var own_pelvis := true       # actions that define a prop path keep their own pelvis
	# _process_modification_with_delta(): for each leg bone track, write
	# anim.rotation_track_interpolate(track, time) blended by `influence`.
```

Ramp `influence` toward 1 while moving during an action, toward 0 otherwise (~30/s). When the
action ends while still running, hand the layer's `time` back to the AnimationPlayer so the cycle
phase doesn't jump.

## Contact API (what gameplay asks the character)

```gdscript
func contact_offset(side: int, special := false) -> Vector3    # prop tip at the clip's contact frame, world offset from the root
func stand_point_for(contact: Vector3, side: int) -> Vector3   # contact - contact_offset(): where to stand
func contact_delay(power := 0.5, special := false) -> float    # seconds from play_action() to contact
func prop_tip_world_pos() -> Vector3                           # launch projectiles from the real tip
func expect_contact(side: int, eta_s: float, contact: Vector3) -> void  # start the windup, hold the loaded frame
func is_stepping() -> bool                                     # legs moving (QA gliding checks)
```

Keep the contact/loaded times (`CONTACT_S`, `LOADED_S`) equal to the frames the clip author wrote
(`actions.py`) and assert it in a test.
