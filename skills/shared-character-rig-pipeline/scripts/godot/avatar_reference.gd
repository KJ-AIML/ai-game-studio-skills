extends Node3D
## READ-ONLY POLYDOCK REFERENCE, NOT A DROP-IN FILE. Copied from PolyDock
## app/cartridges/tennis_brothers/scenes/avatar.gd (v0.7.0). It preloads tennis-specific scripts
## and res://cartridges/tennis_brothers/... paths that will not exist in your project. Read it for
## the patterns; start from ../../references/godot-snippets.md instead.
## Player / CPU character on court: animal model (art/characters/<animal_id>.glb) + auto-move assist.
## `facing` = -1 looks towards -z (near side), +1 towards +z (far side).
##
## Every animal GLB comes out of art-src/tennis_brothers/rig (shared 31-bone skeleton, same clip
## names and contact frames, see docs/games/tennis_brothers/character-spec.md). Animals without a
## GLB yet fall back to the old capsule placeholder. The racket (art/characters/racket.glb, grip at
## the origin) rides on the Racket_Socket_R bone. Left-handed players get a mirrored model.
##
## Driven from game state only (no networking): tick() picks Idle_Court / Ready_Stance /
## Run_Forward from the auto-move, stand_point_for() arms the swing anticipation, play_swing()
## lines the clip's contact frame up with the hit, play_victory() / play_miss() are emotes.

const TB := preload("res://cartridges/tennis_brothers/logic/tuning.gd")
const SOFT_TOON := preload("res://cartridges/tennis_brothers/shaders/soft_toon.gdshader")
const TOON_CUTOUT := preload("res://cartridges/tennis_brothers/shaders/toon_cutout.gdshader")
const MARKER := preload("res://cartridges/tennis_brothers/shaders/player_marker.gdshader")
## The court's inverted-hull outline (env style, warm brown #5a3a2c, width scales with depth).
const OUTLINE := preload("res://cartridges/tennis_brothers/env/shaders/outline.gdshader")
const Quality := preload("res://cartridges/tennis_brothers/env/quality.gd")
## Character-only lift so players read bright on the court like the concept (darkest tones
## ~80 luma): albedo x CHAR_EXPOSURE, plus CHAR_FILL of it added unlit.
const CHAR_EXPOSURE := 1.2
const CHAR_FILL := 0.75
## Ground marker (concept doubles HUD): ring + badge quad; size in metres at marker scale 1.
const MARKER_WIDTH := 2.0
const MARKER_ASPECT := 1.2
const BADGE_TILT_DEG := 60.0          ## far-side badge: degrees up from the court
const CHAR_DIR := "res://cartridges/tennis_brothers/art/characters/"
const RACKET_GLB := CHAR_DIR + "racket.glb"
const DEFAULT_ANIMAL := "red_panda"
## Clips that cycle (set on the imported animations, so the .import needs no per-clip slices).
const LOOPS := [&"Idle_Court", &"Ready_Stance", &"Run_Forward", &"Victory_Cheer"]

## Height the model is shown at on court. Models are authored 1.0-1.2 m (spec); the broadcast
## camera sits ~27 m away, so characters are drawn larger than life (look-dev hero scale).
const DISPLAY_HEIGHT := 1.8
## Clip contact / anticipation times (frames at 30 fps from art-src/tennis_brothers/rig/actions.py).
const CONTACT_S := {&"Swing_Forehand": 6.0 / 30.0, &"Swing_Backhand": 6.0 / 30.0, &"Serve_Jump": 20.0 / 30.0}
const LOADED_S := {&"Swing_Forehand": 3.0 / 30.0, &"Swing_Backhand": 3.0 / 30.0, &"Serve_Jump": 12.0 / 30.0}
## The hit is already decided when play_swing() is called: show the contact frame this soon after.
const SWING_LEAD_S := 1.0 / 30.0
## How long the anticipation pose takes to load (the clip's 3 frames stretched for readability).
const WINDUP_S := 0.28
## Run_Forward playback: rate = ground speed / (the clip's planted-foot speed x the skeleton's
## world scale). The planted-foot speed is measured from each animal's clip at load (art-src
## rig/actions.py builds the stance with IK at one constant speed), so display scale, far-side
## scale and animal proportions never make the feet slide.
const RUN_MIN_SPEED := 0.45
const RUN_MAX_TIMESCALE := 4.4
const MAX_RUN_YAW := deg_to_rad(125.0)     ## side runs turn fully into the move direction
## A smash with no windup (the ball was not expected high) starts from the crouch and is
## played fast so its contact frame still lands this soon after the hit.
const SMASH_CROUCH_S := 6.0 / 30.0
const SMASH_RUSH_S := 0.16
const SMASH_HEIGHT := 1.55          ## contact height (m) from expect_ball() that calls for a smash
## Racket head centre in Racket_Socket_R space (racket.glb: grip at the origin, shaft +Y).
const RACKET_HEAD := Vector3(0.0, 0.28, 0.0)
const STROKES := [&"Swing_Forehand", &"Swing_Backhand", &"Serve_Jump"]

## Per animal (cached): planted-foot speed of Run_Forward in skeleton units/s, and the racket
## head at each stroke's contact frame in model space.
static var _clip_data: Dictionary = {}

enum Face { NEUTRAL, BLINK, HAPPY, DETERMINED, SURPRISED }

var player_id := 0
var facing := -1.0
var run_speed := TB.PLAYER_RUN_SPEED
var home := Vector3.ZERO
var target := Vector3.ZERO
var velocity := Vector3.ZERO
## Which art/characters/<id>.glb to wear (main.gd sets it from the lineup, before or after
## build()). Empty = DEFAULT_ANIMAL; an id without a GLB yet = capsule placeholder.
var animal_id: String = DEFAULT_ANIMAL:
	set(v):
		v = String(v) if String(v) != "" else DEFAULT_ANIMAL
		if v == animal_id:
			return
		animal_id = v
		if _built:
			_build_character()
var left_handed := false:
	set(v):
		left_handed = v
		_apply_mirror()
		_capsule_rest()

var _built := false
var _color := Color.WHITE
var _tag: Label3D
var _marker_root: Node3D            ## world-aligned (cancels the far side's 180 deg turn)
var _marker: MeshInstance3D
var _marker_mat: ShaderMaterial
var _display_scale := 1.0
var _badge_mat: ShaderMaterial       ## far side only (standing badge)

# animal model
var _yaw: Node3D                    ## turns towards the run direction
var _model: Node3D                  ## imported GLB (rotated to face -z, scaled, mirrored)
var _anim: AnimationPlayer
var _face_mat: ShaderMaterial
var _body_mat: ShaderMaterial
var _skel: Skeleton3D
var _legs: LegLayer                  ## run legs under swings / emotes while moving
var _stride := 1.0                   ## planted-foot speed, skeleton units / s at rate 1
var _contacts: Dictionary = {}       ## stroke -> racket head at contact, model space
var _rush_until := -1.0             ## clip time where a rushed smash drops back to normal speed
var _turn_by := -1.0                 ## clip time by which the body faces the net (swing)
## The AnimationPlayer spends the first frame after a seek without advancing: the next tick
## adds that frame back so contact really comes contact_delay() after play_swing().
var _seek_catchup := -1.0
var _after_rush_speed := 1.0
var _model_scale := 1.0
var _clip := &""                    ## clip currently requested
var _oneshot := &""                 ## swing / emote playing (locomotion waits)
var _oneshot_left := 0.0
var _holding := &""                 ## swing clip held at its anticipation pose
var _expect_side := 0               ## world side of the expected ball (from stand_point_for)
var _expect_smash := false
var _windup_at := -1.0              ## expect_ball(): seconds until the windup starts
var _face := Face.NEUTRAL
var _face_hold := 0.0
var _blink_in := 3.0
var _rng := RandomNumberGenerator.new()

# capsule fallback
var _body: MeshInstance3D
var _head: MeshInstance3D
var _pivot: Node3D
var _mat := StandardMaterial3D.new()
var _swing_tween: Tween

static var _ramp: GradientTexture1D
static var _noise: NoiseTexture2D


func build(p_color: Color, p_tag: String, p_facing: float) -> void:
	facing = p_facing
	rotation.y = 0.0 if facing < 0.0 else PI
	_color = p_color
	_rng.randomize()
	_blink_in = _rng.randf_range(1.5, 4.0)
	_build_marker(p_tag)
	_built = true
	_build_character()


## Swap the animal (character select). Same as setting `animal_id`.
func set_animal(id: String) -> void:
	animal_id = id


func has_model() -> bool:
	return _model != null


func set_color(c: Color) -> void:
	_color = c
	_mat.albedo_color = c
	if _marker_mat:
		_marker_mat.set_shader_parameter("slot_color", c)
	if _badge_mat:
		_badge_mat.set_shader_parameter("slot_color", c)
	_apply_tint()
	if _tag:
		_tag.outline_modulate = c.darkened(0.55)


## Where to stand so a ball at `contact` is struck at reach on the body's `world_side`.
## Also arms the anticipation: once the avatar arrives it loads the matching stroke.
func stand_point_for(contact: Vector3, world_side: int) -> Vector3:
	_expect_side = world_side
	_expect_smash = contact.y >= SMASH_HEIGHT
	if _model == null:
		return Vector3(contact.x - world_side * TB.REACH, 0.0, contact.z)
	var off := contact_offset(world_side, _expect_smash)
	return Vector3(contact.x - off.x, 0.0, contact.z - off.z)


## Optional, more precise hook: the ball will be hit in `eta_s` seconds at `contact` on
## `world_side`. Starts the windup so the loaded pose is reached just before contact and picks
## the jump smash for high balls.
func expect_ball(world_side: int, eta_s: float, contact: Vector3) -> void:
	_expect_side = world_side
	_expect_smash = contact.y >= SMASH_HEIGHT
	_windup_at = maxf(0.0, eta_s - WINDUP_S - 0.05)


func tick(delta: float) -> void:
	var to := Vector3(target.x - position.x, 0.0, target.z - position.z)
	var dist := to.length()
	var desired := Vector3.ZERO
	if dist > 0.03:
		# Arrive: slow down inside the last metre so it does not overshoot.
		desired = to / dist * minf(run_speed, dist * 6.0)
	velocity = velocity.move_toward(desired, TB.PLAYER_ACCEL * delta)
	position += velocity * delta
	if _model:
		_tick_model(delta, dist)
	elif _body:
		# Lean into the run a little.
		var lean := clampf(velocity.x / run_speed, -1.0, 1.0) * 0.18 * -facing
		_body.rotation.z = lerpf(_body.rotation.z, lean, minf(1.0, delta * 10.0))


## Swing animation, called at the moment the hit is decided. `world_side` +1 = ball on the
## world-right of the body. The clip starts just before its contact frame so the racket meets
## the ball now (from the held anticipation pose when the avatar was already loaded).
func play_swing(world_side: int, power: float, smash := false) -> void:
	if _model == null:
		_capsule_swing(world_side, power)
		return
	var clip := _stroke_for(world_side)
	# Only a high ball (stand_point_for / expect_ball) or an explicit request jumps: a hard swing
	# at a low ball is still a groundstroke (QA1-05).
	if smash or _expect_smash:
		clip = &"Serve_Jump"
	var contact: float = CONTACT_S[clip]
	var from_hold := _holding == clip
	var start := contact - SWING_LEAD_S
	var speed := 1.0 + 0.3 * clampf(power, 0.0, 1.0)
	var rush := speed
	if clip == &"Serve_Jump":
		# Smash timing never depends on the hold state (gameplay plans with contact_delay):
		# contact always comes SMASH_RUSH_S after the call, from the loaded pose if wound up,
		# else from the crouch.
		start = float(LOADED_S[clip]) if from_hold else SMASH_CROUCH_S
		rush = (contact - start) / SMASH_RUSH_S
	# A windup may still be running as a slowed play_section(): clear the section and the speed,
	# or play() would be swallowed (same clip) and the seek clamped to the section end.
	_anim.reset_section()
	_hand_legs_to_layer(clip)
	_clip = clip
	# blend well inside the time to contact, or the contact frame is still part idle/windup
	_anim.play(clip, minf(0.06, 0.5 * (contact - start) / rush))
	_anim.speed_scale = rush
	_anim.seek(start, true)
	_seek_catchup = start
	_rush_until = contact if rush != speed else -1.0
	_turn_by = contact
	_after_rush_speed = speed
	_oneshot = clip
	_oneshot_left = (contact - start) / rush + (_anim.get_animation(clip).length - contact) / speed
	_holding = &""
	_expect_side = 0
	_expect_smash = false
	_windup_at = -1.0
	_set_face(Face.DETERMINED, 0.5)


## Box-cover jump smash on demand (special shot).
func play_smash(world_side: int = 1, power: float = 1.0) -> void:
	play_swing(world_side, power, true)


## Victory_Cheer (main-menu wave + hops) with the Happy face, for `duration` seconds.
func play_victory(duration := 2.4) -> void:
	_emote(&"Victory_Cheer", duration, Face.HAPPY)


## Miss reaction: surprised, then slumps (Miss_Sad holds its last pose).
func play_miss(duration := 1.4) -> void:
	_emote(&"Miss_Sad", duration, Face.SURPRISED)


## Back to locomotion now (new point).
func clear_emote() -> void:
	_rush_until = -1.0
	_oneshot = &""
	_oneshot_left = 0.0
	_set_face(Face.NEUTRAL, 0.0)


# ------------------------------------------------------------------ model

func _build_character() -> void:
	for n in [_yaw, _body, _head, _pivot]:
		if n != null:
			n.queue_free()
	_yaw = null
	_model = null
	_body = null
	_head = null
	_pivot = null
	_anim = null
	_face_mat = null
	_body_mat = null
	_skel = null
	_legs = null
	_holding = &""
	_oneshot = &""
	var path := CHAR_DIR + animal_id + ".glb"
	if ResourceLoader.exists(path):
		_build_model(load(path) as PackedScene)
	if _model == null:
		_build_capsule()
	_apply_display_scale()


func _build_model(scene: PackedScene) -> void:
	if scene == null:
		return
	_model = scene.instantiate() as Node3D
	_yaw = Node3D.new()
	_yaw.name = "Yaw"
	add_child(_yaw)
	_yaw.add_child(_model)
	var body := _model.find_child("Body", true, false) as MeshInstance3D
	var face := _model.find_child("Face", true, false) as MeshInstance3D
	var skel := _model.find_child("Skeleton3D", true, false) as Skeleton3D
	_anim = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if body == null or skel == null or _anim == null:
		push_warning("avatar: %s.glb is not a Tennis Brothers rig, using the capsule" % animal_id)
		_yaw.queue_free()
		_yaw = null
		_model = null
		return
	var h := body.get_aabb().end.y
	_model_scale = DISPLAY_HEIGHT / maxf(h, 0.1)
	_model.rotation.y = PI          # glTF characters face +z; the avatar's forward is -z
	_apply_mirror()
	_body_mat = _toon(body.mesh.surface_get_material(0), false)
	# slot tint: only meshes that carry the mask (vertex colour R on headband + scarf)
	_body_mat.set_shader_parameter("use_tint_mask", (body.mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_COLOR) != 0)
	# Inverted hull = +1 skinned pass per avatar; on tablet tiers only the near (big) avatars get
	# it, far ones get the in-shader ink rim (perf, env/quality.gd AVATAR_OUTLINE).
	if Quality.avatar_hull_outline(facing < 0.0):
		var outline := ShaderMaterial.new()
		outline.shader = OUTLINE
		outline.set_shader_parameter("width_per_depth", 0.0017)
		_body_mat.next_pass = outline   # +1 draw: body only (face decal and racket stay clean)
	else:
		_body_mat.set_shader_parameter("ink_rim", 0.9)
	body.material_override = _body_mat
	if not Quality.avatar_casts_shadow():
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_apply_tint()
	if face:
		_face_mat = _toon(face.mesh.surface_get_material(0), true)
		face.material_override = _face_mat
		face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ResourceLoader.exists(RACKET_GLB) and skel.find_bone("Racket_Socket_R") >= 0:
		var socket := BoneAttachment3D.new()
		socket.name = "RacketSocket"
		skel.add_child(socket)
		socket.bone_name = "Racket_Socket_R"
		var racket := (load(RACKET_GLB) as PackedScene).instantiate() as Node3D
		socket.add_child(racket)     # grip at the origin, shaft +Y, string face +Z = socket axes
		for mi in racket.find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			m.material_override = _toon(m.mesh.surface_get_material(0), true)
	_anim.playback_default_blend_time = 0.12
	_anim.deterministic = true      # bones a clip does not key fall back to RESET, never leak
	for clip in LOOPS:
		if _anim.has_animation(clip):
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_skel = skel
	_measure_clips()
	_legs = LegLayer.new()
	_legs.name = "LegLayer"
	skel.add_child(_legs)
	_legs.setup(_anim.get_animation(&"Run_Forward"), skel)
	_legs.influence = 0.0
	_clip = &""
	_play(&"Idle_Court", 0.0)
	_anim.seek(_rng.randf() * _anim.current_animation_length, true)   # players do not bob in sync
	_set_face(Face.NEUTRAL, 0.0)


func _apply_mirror() -> void:
	if _model:
		_model.scale = Vector3(-_model_scale if left_handed else _model_scale, _model_scale, _model_scale)


## soft-toon (body) or soft-toon cutout (face sheet, racket strings) from an imported material.
func _toon(src: Material, cutout: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON_CUTOUT if cutout else SOFT_TOON
	var tex: Texture2D = null
	if src is BaseMaterial3D:
		tex = (src as BaseMaterial3D).albedo_texture
	if tex:
		m.set_shader_parameter("albedo_texture", tex)
	m.set_shader_parameter("light_ramp", _character_ramp())
	m.set_shader_parameter("paint_noise", _paint_noise())
	# painted-albedo preset (look-dev character() with lighter shadows, softer rim)
	m.set_shader_parameter("rim_strength", 0.6)
	m.set_shader_parameter("rim_width", 0.3)
	m.set_shader_parameter("shadow_tint", Color(0.95, 0.62, 0.60))
	m.set_shader_parameter("shadow_tint_strength", 0.15)
	m.set_shader_parameter("paint_noise_strength", 0.05)
	if not cutout:
		m.set_shader_parameter("albedo_variation", 0.0)
	m.set_shader_parameter("exposure", CHAR_EXPOSURE)
	m.set_shader_parameter("fill", CHAR_FILL)
	return m


func _tick_model(delta: float, dist: float) -> void:
	_tick_face(delta)
	if _seek_catchup >= 0.0:
		if _anim.is_playing() and absf(_anim.current_animation_position - _seek_catchup) < 1e-5:
			_anim.advance(delta)
		_seek_catchup = -1.0
	var v_local := global_transform.basis.inverse() * velocity
	var speed := Vector2(velocity.x, velocity.z).length()
	# Turn into the run, face the net again when standing.
	var yaw_goal := 0.0
	# Moving away from the net: face the net and back-pedal (run cycle reversed) instead of
	# turning the back to the ball or moonwalking past the yaw clamp.
	var backward := speed > RUN_MIN_SPEED and v_local.z > 0.5 * speed
	var moving := speed > RUN_MIN_SPEED and dist > 0.15
	# Swings steer only after their contact frame (the racket must meet the ball first).
	var steer := _oneshot == &"" or _oneshot not in CONTACT_S \
		or _anim.current_animation_position > float(CONTACT_S[_oneshot]) + 0.05
	var rate := _run_rate(speed) * (-1.0 if backward else 1.0)
	var jumping := _oneshot == &"Serve_Jump" or _holding == &"Serve_Jump"
	_tick_legs(delta, moving and not jumping and (_oneshot != &"" or _holding != &""), rate, backward)
	if speed > RUN_MIN_SPEED and steer:
		if backward:
			yaw_goal = clampf(atan2(v_local.x, v_local.z), -MAX_RUN_YAW, MAX_RUN_YAW)
		else:
			yaw_goal = clampf(atan2(-v_local.x, -v_local.z), -MAX_RUN_YAW, MAX_RUN_YAW)
	var turn_rate := delta * (20.0 if _oneshot != &"" else 12.0)
	if _holding != &"" and _oneshot == &"":
		yaw_goal = 0.0                # winding up: face the net before the swing comes
		turn_rate = delta * 20.0
	if _oneshot in CONTACT_S and _turn_by >= 0.0:
		# a swing was requested: face the net by its contact frame (contact_offset assumes it)
		var left := (_turn_by - _anim.current_animation_position) / maxf(absf(_anim.speed_scale), 0.01)
		if left > 0.0:
			yaw_goal = 0.0
			turn_rate = delta / maxf(left, delta)
		else:
			_turn_by = -1.0
	_yaw.rotation.y = lerp_angle(_yaw.rotation.y, yaw_goal, minf(1.0, turn_rate))
	if _windup_at >= 0.0:
		_windup_at -= delta
	if _rush_until >= 0.0 and _anim.current_animation_position >= _rush_until:
		_anim.speed_scale = _after_rush_speed
		_rush_until = -1.0
	if _oneshot in CONTACT_S and not _anim.is_playing():
		_oneshot_left = 0.0          # stroke clip finished: back to locomotion this frame
	if _oneshot != &"":
		_oneshot_left -= delta
		if _oneshot_left > 0.0:
			return
		_oneshot = &""
		_set_face(Face.NEUTRAL, 0.0)
	var awaiting := _expect_side != 0 and target.distance_to(home) > 0.05
	if target.distance_to(home) <= 0.05:
		_expect_side = 0
		_expect_smash = false
	if speed > RUN_MIN_SPEED and dist > 0.15:
		_holding = &""
		if _legs and _legs.influence > 0.0 and _clip != &"Run_Forward":
			_clip = &"Run_Forward"
			_anim.reset_section()
			_anim.play(&"Run_Forward", 0.0, 1.0)
			_anim.seek(_legs.time, true)
			_legs.influence = 0.0
			_legs.active = false
		_play(&"Run_Forward", 0.12, rate)
	elif awaiting and _windup_at <= 0.0:
		_load_stroke()
	elif awaiting:
		_play(&"Ready_Stance", 0.15)
	else:
		_holding = &""
		_play(&"Idle_Court", 0.2)


func _hand_legs_to_layer(clip: StringName = &"") -> void:
	if _legs == null or _anim.current_animation != &"Run_Forward" or clip == &"Serve_Jump":
		return
	_legs.time = _anim.current_animation_position
	_legs.influence = 1.0
	_legs.active = true


## Run_Forward playback rate for a ground speed (m/s): feet stay planted (QA1-06).
func _run_rate(speed: float) -> float:
	if _skel == null:
		return 1.0
	var sc := absf(_skel.global_transform.basis.get_scale().y)
	return clampf(speed / maxf(_stride * sc, 0.05), 0.5, RUN_MAX_TIMESCALE)


func _tick_legs(delta: float, on: bool, rate: float, backward: bool) -> void:
	if _legs == null:
		return
	# legs along the motion line, measured from the body's current facing (model space)
	var fwd := _model.global_transform.basis.z
	var mv := velocity * (-1.0 if backward else 1.0)
	var a := 0.0
	if Vector2(mv.x, mv.z).length() > 0.05:
		a = atan2(fwd.x * mv.z - fwd.z * mv.x, fwd.x * mv.x + fwd.z * mv.z) * -1.0
		if _model.scale.x < 0.0:
			a = -a
	_legs.leg_yaw = clampf(a, -deg_to_rad(100.0), deg_to_rad(100.0))
	_legs.own_pelvis = _oneshot in CONTACT_S or _holding != &""
	_legs.influence = move_toward(_legs.influence, 1.0 if on else 0.0, delta * 30.0)
	_legs.time = fposmod(_legs.time + delta * rate, _legs.length())
	_legs.active = _legs.influence > 0.001


## Sample this animal's clips once: Run_Forward planted-foot speed and the racket head at each
## stroke's contact frame (cached per animal id).
func _measure_clips() -> void:
	if _clip_data.has(animal_id):
		var d: Dictionary = _clip_data[animal_id]
		_stride = d.stride
		_contacts = d.contacts
		return
	var fl := _skel.find_bone("Foot_L")
	var fr := _skel.find_bone("Foot_R")
	var run := _anim.get_animation(&"Run_Forward")
	var n := 72
	var pts: Array = []
	for i in n + 1:
		var t := run.length * i / n
		pts.append([_fk(run, t, fl).origin, _fk(run, t, fr).origin])
	var lo := INF
	for p in pts:
		lo = minf(lo, minf(p[0].y, p[1].y))
	var v: Array = []
	var dt := run.length / n
	for i in n:
		var k := 0 if pts[i][0].y <= pts[i][1].y else 1
		if pts[i][k].y <= lo + 0.004:
			v.append(absf(pts[i + 1][k].z - pts[i][k].z) / dt)
	v.sort()
	_stride = v[v.size() / 2] if not v.is_empty() else 1.0
	var sock := _skel.find_bone("Racket_Socket_R")
	var to_model := _model.global_transform.affine_inverse() * _skel.global_transform
	_contacts = {}
	for clip in STROKES:
		if sock < 0 or not _anim.has_animation(clip):
			continue
		_contacts[clip] = to_model * (_fk(_anim.get_animation(clip), float(CONTACT_S[clip]), sock) * RACKET_HEAD)
	_clip_data[animal_id] = {"stride": _stride, "contacts": _contacts}


## Skeleton-space transform of `bone` in `anim` at time `t` (forward kinematics from the tracks
## and the rest pose: no AnimationMixer, works before the first frame and in headless tools).
func _fk(anim: Animation, t: float, bone: int) -> Transform3D:
	var chain: Array[int] = []
	var b := bone
	while b >= 0:
		chain.push_front(b)
		b = _skel.get_bone_parent(b)
	var g := Transform3D.IDENTITY
	for bi in chain:
		var rest := _skel.get_bone_rest(bi)
		var pos := rest.origin
		var rot := rest.basis.get_rotation_quaternion()
		var path := NodePath(String(_anim.get_node(_anim.root_node).get_path_to(_skel)) + ":" + _skel.get_bone_name(bi))
		var ti := anim.find_track(path, Animation.TYPE_POSITION_3D)
		if ti >= 0:
			pos = anim.position_track_interpolate(ti, t)
		ti = anim.find_track(path, Animation.TYPE_ROTATION_3D)
		if ti >= 0:
			rot = anim.rotation_track_interpolate(ti, t)
		g = g * Transform3D(Basis(rot).scaled(rest.basis.get_scale()), pos)
	return g


# ------------------------------------------------------------------ contact API (gameplay)

## True when the legs are stepping (run clip, or the run leg layer under a swing/emote): for
## QA gliding checks, which cannot tell from the playing clip name alone.
func is_stepping() -> bool:
	if _anim == null:
		return false
	return _anim.current_animation == &"Run_Forward" or (_legs != null and _legs.influence > 0.5)


## Seconds from play_swing() to the racket meeting the ball (QA1-05: decide smashes early
## enough). `smash` = jump smash; `held` = the avatar was already wound up (stand_point_for).
func contact_delay(power: float = 0.5, smash := false, held := false) -> float:
	if smash:
		return SMASH_RUSH_S          # same with or without the windup (see play_swing)
	return SWING_LEAD_S / (1.0 + 0.3 * clampf(power, 0.0, 1.0))


## Racket head centre in world space now (null model: the capsule racket tip).
func racket_head_world_pos() -> Vector3:
	if _skel and _skel.find_bone("Racket_Socket_R") >= 0:
		var b := _skel.find_bone("Racket_Socket_R")
		return _skel.global_transform * (_skel.get_bone_global_pose(b) * RACKET_HEAD)
	if _pivot:
		return _pivot.global_transform * Vector3(0.9, 0.0, 0.0)
	return global_position + Vector3(0.0, 1.0, 0.0)


## World-space offset from the avatar's position to the racket head at the contact frame of the
## stroke used for a ball on `world_side` (smash = jump smash), at the current size, facing and
## handedness (body facing the net). stand_point_for() uses it so the head meets the ball.
func contact_offset(world_side: int, smash := false) -> Vector3:
	var clip := &"Serve_Jump" if smash else _stroke_for(world_side)
	if _model == null or not _contacts.has(clip):
		return Vector3(world_side * TB.REACH, 1.0, 0.0)
	var local: Vector3 = _model.transform * (_contacts[clip] as Vector3)
	return global_transform.basis * (local * _yaw.scale)


## Anticipation: play the stroke up to its loaded frame and hold there until play_swing().
func _load_stroke() -> void:
	var clip := &"Serve_Jump" if _expect_smash else _stroke_for(_expect_side)
	if _holding == clip:
		return
	_holding = clip
	var load_t: float = LOADED_S[clip]
	_clip = clip
	_anim.speed_scale = 1.0
	_anim.play_section(clip, 0.0, load_t, 0.15, load_t / WINDUP_S)
	_set_face(Face.DETERMINED, 0.0)


func _stroke_for(world_side: int) -> StringName:
	# Local side: the far avatar is rotated 180 deg, so world right is its local left.
	var local_right := float(world_side) * -facing > 0.0
	return &"Swing_Forehand" if local_right != left_handed else &"Swing_Backhand"


func _play(clip: StringName, blend: float, speed := 1.0) -> void:
	_anim.speed_scale = speed
	if _clip == clip and _anim.is_playing():
		return
	_clip = clip
	_anim.reset_section()
	_anim.play(clip, blend)


func _emote(clip: StringName, duration: float, face: Face) -> void:
	if _model == null:
		return
	_holding = &""
	_rush_until = -1.0
	_hand_legs_to_layer()
	_play(clip, 0.15)
	_anim.seek(0.0, true)
	_oneshot = clip
	_oneshot_left = duration
	_set_face(face, minf(duration, 0.6) if face == Face.SURPRISED else duration)


## Character size on court, about the feet (model only: ring, badge and contact timing are
## unchanged). Concept-like sizes are ~1.3-1.5. Use instead of scaling the whole avatar node.
func set_display_scale(s: float) -> void:
	_display_scale = maxf(s, 0.1)
	_apply_display_scale()


func get_display_scale() -> float:
	return _display_scale


## Ground ring + badge size (e.g. bigger for far players so the badge stays readable).
func set_marker_scale(s: float) -> void:
	if _marker_root:
		_marker_root.scale = Vector3.ONE * maxf(s, 0.1)


## Show or hide the ground marker (cut-scenes, menus).
func set_marker_visible(v: bool) -> void:
	if _marker_root:
		_marker_root.visible = v


func _apply_display_scale() -> void:
	if _yaw:
		_yaw.scale = Vector3.ONE * _display_scale
	for n in [_body, _head, _pivot]:
		if n != null:
			n.scale = Vector3.ONE * _display_scale
			if n == _body:
				n.position.y = 0.68 * _display_scale
			elif n == _head:
				n.position.y = 1.6 * _display_scale
			else:
				n.position.y = 1.05 * _display_scale


func _build_marker(tag: String) -> void:
	_marker_root = Node3D.new()
	_marker_root.name = "Marker"
	add_child(_marker_root)
	_marker_root.rotation.y = 0.0 if facing < 0.0 else PI   # world-aligned: badge towards the camera
	_marker = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(MARKER_WIDTH, MARKER_WIDTH * MARKER_ASPECT)
	q.orientation = PlaneMesh.FACE_Y
	_marker.mesh = q
	_marker_mat = ShaderMaterial.new()
	_marker_mat.shader = MARKER
	_marker_mat.set_shader_parameter("slot_color", _color)
	_marker_mat.set_shader_parameter("aspect", MARKER_ASPECT)
	_marker_mat.render_priority = -1
	_marker.material_override = _marker_mat
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# ring centred on the feet, badge on the camera side (+z world)
	_marker.position = Vector3(0.0, 0.025, MARKER_WIDTH * (MARKER_ASPECT * 0.5 - 0.5))
	_marker_root.add_child(_marker)
	_tag = Label3D.new()
	_tag.text = tag
	_tag.font_size = 112
	_tag.outline_size = 22
	_tag.modulate = Color(1, 1, 1)
	_tag.outline_modulate = _color.darkened(0.55)
	_tag.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_tag.no_depth_test = true
	_tag.pixel_size = 0.0056
	if facing < 0.0:
		# near side: badge plate flat on the court in front of the ring (concept doubles HUD)
		_tag.rotation.x = -PI / 2.0
		_tag.position = Vector3(0.0, 0.04, MARKER_WIDTH * (1.0 - 0.5))
		_marker_root.add_child(_tag)
		return
	# far side: the camera grazes the court, so the badge stands up towards it (+1 small quad)
	_marker_mat.set_shader_parameter("show_badge", 0.0)
	var badge := Node3D.new()
	badge.name = "Badge"
	badge.position = Vector3(0.0, 0.0, MARKER_WIDTH * 0.47)
	badge.rotation.x = -deg_to_rad(90.0 - BADGE_TILT_DEG)
	_marker_root.add_child(badge)
	var bw := MARKER_WIDTH * 0.66
	var bh := MARKER_WIDTH * 0.32
	var bq := QuadMesh.new()
	bq.size = Vector2(bw, bh)
	bq.center_offset = Vector3(0.0, bh * 0.5, 0.0)
	var bm := MeshInstance3D.new()
	bm.mesh = bq
	var bmat := _marker_mat.duplicate() as ShaderMaterial
	bmat.set_shader_parameter("show_ring", 0.0)
	bmat.set_shader_parameter("show_badge", 1.0)
	bmat.set_shader_parameter("aspect", bh / bw)
	bmat.set_shader_parameter("badge_center", bh / bw * 0.5)
	bmat.set_shader_parameter("badge_size", Vector2(0.30, 0.135) * MARKER_WIDTH / bw)
	bm.material_override = bmat
	bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	badge.add_child(bm)
	_badge_mat = bmat
	_tag.position = Vector3(0.0, bh * 0.5, 0.01)
	badge.add_child(_tag)


func _apply_tint() -> void:
	if _body_mat:
		_body_mat.set_shader_parameter("tint_color", _color)


## Current slot tint (headband + scarf); for tests and UI.
func tint_color() -> Color:
	return _color


## Current expression (Face enum).
func face() -> int:
	return _face


# ------------------------------------------------------------------ face (sprite sheet, Method A)

func _set_face(f: Face, hold: float) -> void:
	_face = f
	_face_hold = hold
	if _face_mat:
		_face_mat.set_shader_parameter("uv_offset", Vector2(float(int(f) & 3), float(int(f) >> 2)) * 0.25)


func _tick_face(delta: float) -> void:
	if _face_hold > 0.0:
		_face_hold -= delta
		if _face_hold <= 0.0:
			_set_face(Face.NEUTRAL, 0.0)
		return
	_blink_in -= delta
	if _face == Face.NEUTRAL and _blink_in <= 0.0:
		_set_face(Face.BLINK, 0.12)
		_blink_in = _rng.randf_range(2.2, 5.0)
	elif _face == Face.BLINK:
		_set_face(Face.NEUTRAL, 0.0)


static func _character_ramp() -> GradientTexture1D:
	if _ramp == null:
		# Light banding: the albedo is the owner's painting (shading painted in), so the sun only
		# adds a soft second tone; the look-dev 3-band ramp double-shaded it (compared 2026-12-07).
		var pts := PackedFloat32Array([0.0, 0.74, 0.42, 0.74, 0.55, 0.95, 1.0, 1.0])
		var g := Gradient.new()
		var offs := PackedFloat32Array()
		var cols := PackedColorArray()
		for i in range(0, pts.size(), 2):
			offs.append(pts[i])
			cols.append(Color(pts[i + 1], pts[i + 1], pts[i + 1]))
		g.offsets = offs
		g.colors = cols
		_ramp = GradientTexture1D.new()
		_ramp.gradient = g
		_ramp.width = 128
	return _ramp


static func _paint_noise() -> NoiseTexture2D:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.02
		n.fractal_octaves = 3
		_noise = NoiseTexture2D.new()
		_noise.noise = n
		_noise.width = 256
		_noise.height = 256
		_noise.seamless = true
		_noise.generate_mipmaps = true
	return _noise


# ------------------------------------------------------------------ capsule fallback

func _build_capsule() -> void:
	_mat.albedo_color = _color
	_mat.roughness = 0.6
	_body = MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.32
	cap.height = 1.35
	_body.mesh = cap
	_body.material_override = _mat
	_body.position.y = 0.68
	add_child(_body)
	_head = MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.3
	sph.height = 0.6
	_head.mesh = sph
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color("#ffd8b0")
	_head.material_override = skin
	_head.position.y = 1.6
	add_child(_head)
	_pivot = Node3D.new()
	_pivot.position = Vector3(0.0, 1.05, 0.0)
	add_child(_pivot)
	_pivot.add_child(_capsule_racket())
	_capsule_rest()


func _capsule_swing(world_side: int, power: float) -> void:
	if _pivot == null:
		return
	if _swing_tween and _swing_tween.is_valid():
		_swing_tween.kill()
	# Racket direction at pivot yaw θ is (cos θ, 0, -sin θ): 0° = right, 90° = forward.
	var local := float(world_side) * -facing
	var from := -60.0 if local > 0.0 else 240.0
	var to := 150.0 if local > 0.0 else 30.0
	_pivot.rotation = Vector3(0.0, deg_to_rad(from), 0.0)
	_swing_tween = create_tween()
	_swing_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_swing_tween.tween_property(_pivot, "rotation:y", deg_to_rad(to), 0.16 - 0.05 * power)
	_swing_tween.tween_interval(0.12)
	_swing_tween.tween_callback(_capsule_rest)


func _capsule_rest() -> void:
	if _pivot:
		_pivot.rotation = Vector3(0.0, deg_to_rad(150.0 if left_handed else 30.0), 0.0)


func _capsule_racket() -> Node3D:
	var r := Node3D.new()
	var handle := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(0.45, 0.04, 0.04)
	handle.mesh = hb
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color("#2b2b33")
	handle.material_override = hm
	handle.position.x = 0.45
	r.add_child(handle)
	var head := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.2
	tor.outer_radius = 0.25
	head.mesh = tor
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("#f2f2f2")
	head.material_override = fm
	head.position.x = 0.9
	head.rotation.x = PI / 2.0
	r.add_child(head)
	return r


## Lower-body layer: Run_Forward legs (and pelvis bob) over whatever the AnimationPlayer plays,
## blended by `influence`, so a swing or emote while moving still steps (QA1-07).
class LegLayer extends SkeletonModifier3D:
	const BONES := ["Thigh_L", "Shin_L", "Foot_L", "Thigh_R", "Shin_R", "Foot_R"]
	var anim: Animation
	var time := 0.0
	## Yaw (rad, skeleton space) turning the legs toward the move direction while the upper
	## body keeps facing the ball (Spine counter-rotates).
	var leg_yaw := 0.0
	## Strokes keep their own pelvis (hip turn + height = racket path); emotes take the run's.
	var own_pelvis := true
	var _tracks: Array = []          ## [bone, track, is_position]
	var _thighs: Array[int] = []
	var _pelvis := -1
	var _spine := -1

	func setup(a: Animation, sk: Skeleton3D) -> void:
		anim = a
		_pelvis = sk.find_bone("Pelvis")
		_spine = sk.find_bone("Spine")
		_thighs = [sk.find_bone("Thigh_L"), sk.find_bone("Thigh_R")]
		for i in a.get_track_count():
			var t := a.track_get_type(i)
			if t != Animation.TYPE_ROTATION_3D and t != Animation.TYPE_POSITION_3D:
				continue
			var bone := String(a.track_get_path(i).get_concatenated_subnames())
			var is_pos := t == Animation.TYPE_POSITION_3D
			if (bone in BONES and not is_pos) or bone == "Pelvis":
				var bi := sk.find_bone(bone)
				if bi >= 0:
					_tracks.append([bi, i, is_pos])

	func length() -> float:
		return anim.length if anim else 1.0

	func _process_modification_with_delta(_delta: float) -> void:
		var sk := get_skeleton()
		if sk == null or anim == null:
			return
		# yaw of the clip's pelvis about its up axis (relative to rest), kept for strokes
		var clip_yaw := 0.0
		if not own_pelvis and _pelvis >= 0:
			var d := sk.get_bone_rest(_pelvis).basis.get_rotation_quaternion().inverse() * sk.get_bone_pose_rotation(_pelvis)
			clip_yaw = 2.0 * atan2(d.y, d.w)
		for tr in _tracks:
			if tr[0] == _pelvis:
				if own_pelvis:
					continue              # stroke: the clip's pelvis stays (racket path)
				if tr[2]:
					sk.set_bone_pose_position(tr[0], anim.position_track_interpolate(tr[1], time))
				else:
					sk.set_bone_pose_rotation(tr[0], Quaternion(Vector3.UP, leg_yaw) * anim.rotation_track_interpolate(tr[1], time))
				continue
			if tr[2]:
				sk.set_bone_pose_position(tr[0], anim.position_track_interpolate(tr[1], time))
				continue
			var q := anim.rotation_track_interpolate(tr[1], time)
			if own_pelvis and tr[0] in _thighs:
				# legs along the motion line, measured against the clip's pelvis turn
				var pd := sk.get_bone_rest(_pelvis).basis.get_rotation_quaternion().inverse() * sk.get_bone_pose_rotation(_pelvis)
				q = Quaternion(Vector3.UP, leg_yaw - 2.0 * atan2(pd.y, pd.w)) * q
			sk.set_bone_pose_rotation(tr[0], q)
		if not own_pelvis and _spine >= 0 and absf(leg_yaw - clip_yaw) > 1e-4:
			sk.set_bone_pose_rotation(_spine, Quaternion(Vector3.UP, -leg_yaw) * sk.get_bone_pose_rotation(_spine))
