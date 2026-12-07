extends Node
## READ-ONLY POLYDOCK REFERENCE, NOT A DROP-IN FILE. Copied from PolyDock
## app/cartridges/tennis_brothers/tests/test_avatar.gd. Needs PolyDock's test runner (injects `t`
## with ok/eq/near/vec_near), its avatar.gd and the SDK class PDPlayer. Use it as a list of what to
## assert (clips, loops, contact timing, expressions, tint, fallback, lefty, run rate, contact
## distance) and rewrite the tests against your own avatar.
## Avatar (scenes/avatar.gd) with the red panda GLB: swing timing, expressions, slot tint,
## fallback and handedness. Animation is advanced by hand so the test is deterministic.

const Avatar := preload("res://cartridges/tennis_brothers/scenes/avatar.gd")
const DT := 1.0 / 60.0

var t
var av: Node3D


func before_each() -> void:
	av = Avatar.new()
	add_child(av)
	av.build(PDPlayer.slot_color(1), "P1", -1.0)
	av.home = Vector3(0, 0, 12.7)
	av.position = av.home
	av.target = av.home


func after_each() -> void:
	av.queue_free()


func _step(seconds: float) -> float:
	## Ticks the avatar and its AnimationPlayer; returns the furthest playhead reached.
	var furthest := 0.0
	var n := int(ceil(seconds / DT))
	for i in n:
		av.tick(DT)
		av._anim.advance(DT)
		furthest = maxf(furthest, av._anim.current_animation_position)
	return furthest


func test_red_panda_model_and_rig() -> void:
	t.ok(av.has_model(), "red_panda.glb loads")
	var sk: Skeleton3D = av.find_children("*", "Skeleton3D", true, false)[0]
	t.eq(sk.get_bone_count(), 31, "shared skeleton")
	t.ok(sk.find_bone("Racket_Socket_R") >= 0, "racket socket")
	t.eq(av.find_children("RacketSocket", "BoneAttachment3D", true, false).size(), 1, "racket attached")
	for clip in [&"Idle_Court", &"Ready_Stance", &"Run_Forward", &"Swing_Forehand", &"Swing_Backhand",
			&"Serve_Jump", &"Victory_Cheer", &"Miss_Sad"]:
		t.ok(av._anim.has_animation(clip), "clip %s" % clip)
	t.eq(av._anim.get_animation(&"Run_Forward").loop_mode, Animation.LOOP_LINEAR, "run loops")


func test_contact_times_fit_clips() -> void:
	for clip in Avatar.CONTACT_S:
		var length: float = av._anim.get_animation(clip).length
		t.ok(Avatar.CONTACT_S[clip] < length, "%s contact inside the clip" % clip)
		t.ok(Avatar.LOADED_S[clip] < Avatar.CONTACT_S[clip], "%s loads before contact" % clip)
	t.near(Avatar.CONTACT_S[&"Swing_Forehand"], 6.0 / 30.0, 1e-6, "actions.py contact frame 6")
	t.near(Avatar.CONTACT_S[&"Serve_Jump"], 20.0 / 30.0, 1e-6, "actions.py contact frame 20")


func test_swing_during_windup_reaches_contact() -> void:
	# Ball expected on the world right: the near (right-handed) avatar loads a forehand.
	av.target = av.stand_point_for(Vector3(1.5, 0.9, 12.7), 1)
	av.position = av.target
	_step(0.05)
	t.eq(av._holding, &"Swing_Forehand", "windup started")
	t.ok(av._anim.current_animation_position < Avatar.LOADED_S[&"Swing_Forehand"], "still mid-windup")
	av.play_swing(1, 0.5)
	var furthest := _step(0.12)
	t.eq(av._anim.current_animation, &"Swing_Forehand", "stroke playing")
	t.ok(furthest >= Avatar.CONTACT_S[&"Swing_Forehand"], "playhead passed contact (%.3f)" % furthest)


func test_swing_from_idle_hits_contact_now() -> void:
	av.play_swing(-1, 0.3)
	t.eq(av._anim.current_animation, &"Swing_Backhand", "ball on the left = backhand")
	var furthest := _step(Avatar.SWING_LEAD_S + 0.03)
	t.ok(furthest >= Avatar.CONTACT_S[&"Swing_Backhand"], "contact within a frame or two")


func test_unwound_smash_still_meets_the_ball() -> void:
	av.play_swing(1, 1.0, true)
	t.eq(av._anim.current_animation, &"Serve_Jump", "smash clip")
	t.ok(av._anim.current_animation_position <= Avatar.SMASH_CROUCH_S + 1e-3, "starts from the crouch")
	var furthest := _step(Avatar.SMASH_RUSH_S + 0.04)
	t.ok(furthest >= Avatar.CONTACT_S[&"Serve_Jump"], "contact reached in time (%.3f)" % furthest)
	_step(0.1)
	t.ok(av._anim.speed_scale < 2.0, "back to normal speed after contact")


func test_expressions_swap_cells() -> void:
	av.play_swing(1, 0.5)
	t.eq(av.face(), Avatar.Face.DETERMINED, "determined on swing")
	t.vec_near(av._face_mat.get_shader_parameter("uv_offset"), Vector2(0.75, 0.0), 1e-6, "cell 3")
	av.play_victory()
	t.eq(av.face(), Avatar.Face.HAPPY, "happy on victory")
	t.vec_near(av._face_mat.get_shader_parameter("uv_offset"), Vector2(0.5, 0.0), 1e-6, "cell 2")
	av.play_miss()
	t.eq(av.face(), Avatar.Face.SURPRISED, "surprised on miss")
	t.vec_near(av._face_mat.get_shader_parameter("uv_offset"), Vector2(0.0, 0.25), 1e-6, "cell 4 = row 2")
	_step(0.8)
	t.eq(av.face(), Avatar.Face.NEUTRAL, "surprise wears off")
	av.clear_emote()
	av._blink_in = 0.0
	_step(DT * 2)
	t.eq(av.face(), Avatar.Face.BLINK, "blinks on its timer")


func test_tint_follows_slot_color() -> void:
	t.ok(av._body_mat.get_shader_parameter("use_tint_mask"), "red panda carries the headband/scarf mask")
	t.eq(av._body_mat.get_shader_parameter("tint_color"), PDPlayer.slot_color(1), "build colour")
	av.set_color(PDPlayer.slot_color(3))
	t.eq(av._body_mat.get_shader_parameter("tint_color"), PDPlayer.slot_color(3), "set_color retints")
	t.eq(av.tint_color(), PDPlayer.slot_color(3))


func test_unknown_animal_falls_back_to_capsule() -> void:
	av.animal_id = "no_such_animal"
	t.ok(not av.has_model(), "no GLB for this id -> capsule")
	av.play_swing(1, 0.5)        # capsule swing must not crash
	av.animal_id = ""
	t.ok(av.has_model(), "empty id = red panda")


func test_left_handed_mirrors_and_swaps_strokes() -> void:
	av.left_handed = true
	t.ok(av._model.scale.x < 0.0, "mirrored model")
	av.play_swing(1, 0.5)
	t.eq(av._anim.current_animation, &"Swing_Backhand", "ball on the right is a lefty's backhand")


func test_display_scale_sizes_model_not_marker() -> void:
	var marker_before: Vector3 = av._marker_root.scale
	av.set_display_scale(1.4)
	t.near(av.get_display_scale(), 1.4, 1e-6)
	t.vec_near(av._yaw.scale, Vector3.ONE * 1.4, 1e-6, "model scaled")
	t.vec_near(av._marker_root.scale, marker_before, 1e-6, "marker untouched")
	av.set_marker_scale(1.3)
	t.vec_near(av._marker_root.scale, Vector3.ONE * 1.3, 1e-6, "marker scaled")
	# contact timing is unaffected by size
	av.play_swing(1, 0.5)
	t.ok(_step(Avatar.SWING_LEAD_S + 0.03) >= Avatar.CONTACT_S[&"Swing_Forehand"], "contact still on time")


func test_marker_and_outline() -> void:
	t.eq(av._marker_mat.get_shader_parameter("slot_color"), PDPlayer.slot_color(1), "ring in slot colour")
	av.set_color(PDPlayer.slot_color(2))
	t.eq(av._marker_mat.get_shader_parameter("slot_color"), PDPlayer.slot_color(2), "ring follows set_color")
	t.not_null(av._body_mat.next_pass, "outline pass on the body")
	t.eq(av._tag.text, "P1", "badge text")
	var far: Node3D = Avatar.new()
	add_child(far)
	far.build(PDPlayer.slot_color(2), "P2", 1.0)
	t.eq(far.find_children("Badge", "Node3D", true, false).size(), 1, "far side: standing badge")
	far.queue_free()


func test_run_rate_follows_size() -> void:
	# planted-foot speed x world scale x rate = ground speed (QA1-06)
	var r1: float = av._run_rate(4.0)
	av.set_display_scale(1.5)
	var r2: float = av._run_rate(4.0)
	t.near(r1 / r2, 1.5, 0.01, "bigger body -> slower cycle")
	t.ok(av._stride > 0.3 and av._stride < 3.0, "stride measured from the clip (%.2f)" % av._stride)


func test_hard_swing_at_low_ball_is_a_groundstroke() -> void:
	av.stand_point_for(Vector3(1.0, 0.8, 12.0), 1)
	av.play_swing(1, 1.0)
	t.eq(av._anim.current_animation, &"Swing_Forehand", "QA1-05: full power is not a smash")
	av.stand_point_for(Vector3(1.0, 2.0, 12.0), 1)
	av.play_swing(1, 0.5)
	t.eq(av._anim.current_animation, &"Serve_Jump", "high ball = jump smash")


func test_contact_api() -> void:
	var off: Vector3 = av.contact_offset(1)
	t.ok(off.x > 0.2 and off.y > 0.2, "forehand head out to the right and up (%s)" % off)
	t.ok(av.contact_offset(-1).x < 0.0, "backhand head on the left")
	t.ok(av.contact_offset(1, true).y > off.y, "smash contact is higher")
	var stand: Vector3 = av.stand_point_for(Vector3(2.0, 0.9, 12.0), 1)
	t.near(stand.x + off.x, 2.0, 1e-4, "stand point puts the head over the contact x")
	t.near(av.contact_delay(0.5), Avatar.SWING_LEAD_S / 1.15, 1e-6)
	t.near(av.contact_delay(1.0, true), Avatar.SMASH_RUSH_S, 1e-6)
	# the head really is there at the contact frame
	av.position = stand
	av.target = stand
	av.play_swing(1, 0.0)
	_step(Avatar.SWING_LEAD_S)
	var head: Vector3 = av.racket_head_world_pos()
	var want: Vector3 = stand + off
	t.ok(Vector2(head.x - want.x, head.z - want.z).length() < 0.15, "head within 0.15 m at contact (%s vs %s)" % [head, want])
