extends Node
## Foot-slide measurement at a fixed timestep (Godot 4.x). Generalised from PolyDock
## app/debug/qa/avatar_slide.gd. Runs each character at a constant ground speed in several
## directions and scales, advances animation MANUALLY at 240 Hz (no frame-rate noise), and prints
## the planted foot's world speed as a % of body speed. Accept ≤ ~8 %; PolyDock: 40-60 % before
## the fix (QA1-06), 4-6 % after.
##   godot --headless --path <proj> res://debug/qa/foot_slide.tscn
##
## Adapt AVATAR, CHARACTERS, _spawn() and the foot bone names. Measure at the scale used in game:
## PolyDock's bug only showed at display scale 1.2/1.5 because run rate ignored the display scale.
## Single owner of the slide probe for these skills (the rig skill links here). If your game mirrors
## or rotates characters per side (PolyDock: near side faces -z, far side +z at scale 1.5), spawn
## both sides and flip "fwd"/"back" per side: PolyDock measured every animal x near/far.

const AVATAR := "res://game/scenes/avatar.gd"           # the character script/scene used in game
const CHARACTERS := ["hero_a", "hero_b"]
const SCALES := [1.0, 1.2, 1.5]
const DIRECTIONS := {"fwd": Vector3(0, 0, -1), "side": Vector3(1, 0, 0), "back": Vector3(0, 0, 1)}
const SPEEDS := [2.0, 4.0, 7.5]                          # m/s: walk, run, sprint/max
const DT := 1.0 / 240.0
const PLANTED_EPS := 0.015                               # foot within 1.5 cm of its lowest = planted


func _ready() -> void:
	var world := Node3D.new()
	add_child(world)
	for ch in CHARACTERS:
		for sc in SCALES:
			for dname in DIRECTIONS:
				for spd in SPEEDS:
					_measure(world, ch, sc, dname, DIRECTIONS[dname], spd)
	get_tree().quit()


## Build one character the way the game does. Return the node; it must expose tick(dt) or similar.
func _spawn(world: Node3D, ch: String, sc: float) -> Node3D:
	var av: Node3D = load(AVATAR).new()
	av.set("character_id", ch)
	world.add_child(av)
	if av.has_method("set_display_scale"):
		av.set_display_scale(sc)
	return av


func _measure(world: Node3D, ch: String, sc: float, dname: String, dir: Vector3, spd: float) -> void:
	var av := _spawn(world, ch, sc)
	var anim := av.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var sk := av.find_child("Skeleton3D", true, false) as Skeleton3D
	if anim == null or sk == null:
		push_error("no AnimationPlayer/Skeleton3D under %s" % ch)
		av.free()
		return
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	av.set("run_speed", spd)
	av.set("target", dir * 1000.0)          # run forever in one direction
	var fl := sk.find_bone("Foot_L")
	var fr := sk.find_bone("Foot_R")
	var prev := {}
	var lo := 99.0
	var samples: Array = []                 # [foot_y, horizontal speed, along-dir speed]
	for i in int(3.0 / DT):
		if av.has_method("tick"):
			av.tick(DT)                     # the game's own locomotion step
		else:
			av.global_position += dir * spd * DT
		anim.advance(DT)
		var p := {fl: sk.global_transform * sk.get_bone_global_pose(fl).origin,
				fr: sk.global_transform * sk.get_bone_global_pose(fr).origin}
		if i > int(1.0 / DT):               # skip acceleration and turning
			lo = minf(lo, minf(p[fl].y, p[fr].y))
			if not prev.is_empty():
				var low: int = fl if p[fl].y <= p[fr].y else fr
				var v: Vector3 = (p[low] - prev[low]) / DT
				if prev[low].y <= lo + PLANTED_EPS:     # planted in both frames (no foot-switch spikes)
					samples.append([p[low].y, Vector2(v.x, v.z).length(), v.dot(dir)])
		prev = p
	var planted := samples.filter(func(s: Array) -> bool: return s[0] <= lo + PLANTED_EPS)
	var sl := 0.0
	var along := 0.0
	for s in planted:
		sl += s[1]
		along += s[2]
	var n := maxi(planted.size(), 1)
	print("SLIDE %-10s scale=%.1f %-4s speed=%.1f planted=%3d slide=%.2f m/s (%.0f%% of speed) along=%+.2f anim_speed=%.2f" % [
		ch, sc, dname, spd, planted.size(), sl / n, 100.0 * sl / n / spd, along / n, anim.speed_scale])
	# along > 0: stride too short for the ground speed (feet skate forward); < 0: too long
	av.free()
