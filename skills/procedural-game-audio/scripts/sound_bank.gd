extends Node
## Generic Godot 4 sound bank (trimmed from PolyDock: app/cartridges/tennis_brothers/audio/sfx.gd).
##
## Pooled players on the game's own bus, random variant (no immediate repeat), pitch
## and volume jitter per play, per-id cooldown and voice cap (steals the oldest voice),
## optional positional playback, two-player music crossfade with ducking.
##
## Setup: add ONE instance to the game's root scene (it must outlive the screens that
## play sounds). Everything else uses the static API:
##   SoundBank.play(&"hit", ball_pos)   # Vector3 = positional (if the id allows it), null = 2D
##   SoundBank.music(&"menu")           # &"" fades out; same id = no restart
##   SoundBank.duck(true)               # music dips DUCK_DB (banners, fanfares)
## With no instance in the tree every call is a silent no-op (unit tests, previews).
##
## Use it via preload (const SoundBank := preload("res://.../sound_bank.gd")); no class_name,
## so several games in one project cannot collide on a global name.

const DIR := "res://audio/"            ## sfx/<file>.ogg and music/<file>.ogg below this
const BUS := "Game"                    ## created by ensure_bus(); mute this, never Master

const POOL_2D := 14
const POOL_3D := 8
const DUCK_DB := -8.0
const MUSIC_FADE_S := 1.2
const SILENT_DB := -60.0
const UNIT_SIZE := 30.0                ## soft distance falloff (tablet/phone speakers)
const PANNING := 0.35                  ## narrow stereo: small speakers, players side by side

## id -> files (variants), db (base gain; assets peak -1.5 dBFS so this is the mix),
## pitch (± fraction), vol (± dB), cooldown (ms), voices (max at once), pos (may be 3D).
## Mix rule of thumb from PolyDock: hits -1..-5, UI -6..-10, crowd -10..-12, steps -22.
const BANK := {
	&"hit": { "files": ["hit_1", "hit_2", "hit_3"], "db": -3.0, "pitch": 0.06, "vol": 1.0, "cooldown": 40, "voices": 3, "pos": true },
	&"bounce": { "files": ["bounce_1", "bounce_2"], "db": -9.0, "pitch": 0.08, "vol": 1.5, "cooldown": 50, "voices": 3, "pos": true },
	&"point": { "files": ["point"], "db": -7.0, "pitch": 0.0, "vol": 0.0, "cooldown": 300, "voices": 1 },
	&"match_win": { "files": ["match_win"], "db": -3.0, "pitch": 0.0, "vol": 0.0, "cooldown": 1000, "voices": 1 },
	&"crowd_cheer": { "files": ["crowd_cheer_1"], "db": -10.0, "pitch": 0.05, "vol": 1.0, "cooldown": 600, "voices": 2 },
	&"step": { "files": ["step_1", "step_2"], "db": -22.0, "pitch": 0.12, "vol": 2.0, "cooldown": 70, "voices": 3, "pos": true },
	&"ui_move": { "files": ["ui_move"], "db": -10.0, "pitch": 0.05, "vol": 0.5, "cooldown": 30, "voices": 2 },
	&"ui_confirm": { "files": ["ui_confirm"], "db": -6.0, "pitch": 0.0, "vol": 0.0, "cooldown": 60, "voices": 2 },
}

## Loops normalised to -16 LUFS by the generator; db places them under the SFX.
const MUSIC := {
	&"menu": { "file": "music_menu", "db": -7.0 },
	&"match": { "file": "music_match", "db": -13.0 },   # quieter: gameplay SFX carry the match
}

static var _inst: WeakRef
static var _streams: Dictionary = {}   ## "sfx/name" -> AudioStream, loaded once

var _pool_2d: Array[AudioStreamPlayer] = []
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _started: Dictionary = {}          ## player -> start msec
var _owner_id: Dictionary = {}         ## player -> id
var _last_ms: Dictionary = {}          ## id -> last start msec
var _last_variant: Dictionary = {}     ## id -> variant index
var _rng := RandomNumberGenerator.new()
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_id: StringName = &""
var _gain: Dictionary = {}             ## player -> [current linear, target linear]
var _duck := 0.0
var _duck_target := 0.0


# ------------------------------------------------------------------ static API

static func ensure_bus() -> void:
	if AudioServer.get_bus_index(BUS) >= 0:
		return
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, BUS)
	AudioServer.set_bus_send(i, "Master")


static func remove_bus() -> void:
	var i := AudioServer.get_bus_index(BUS)
	if i > 0:
		AudioServer.remove_bus(i)


static func bank() -> Node:
	var n: Node = _inst.get_ref() if _inst else null
	return n if n and n.is_inside_tree() else null


## false when skipped (no bank, unknown id, inside cooldown).
static func play(id: StringName, at: Variant = null, pitch_scale := 1.0, volume_db := 0.0) -> bool:
	var b := bank()
	return b != null and b._play(id, at, pitch_scale, volume_db)


static func music(id: StringName) -> void:
	var b := bank()
	if b:
		b._music(id)


static func current_music() -> StringName:
	var b := bank()
	return b._music_id if b else &""


static func duck(on: bool) -> void:
	var b := bank()
	if b:
		b._duck_target = DUCK_DB if on else 0.0


## Every file the tables reference (for the "every id has a file" test).
static func all_paths() -> Array[String]:
	var out: Array[String] = []
	for id in BANK:
		for f in BANK[id].files:
			out.append(DIR + "sfx/%s.ogg" % f)
	for id in MUSIC:
		out.append(DIR + "music/%s.ogg" % MUSIC[id].file)
	return out


static func stream(rel: String) -> AudioStream:
	if not _streams.has(rel):
		_streams[rel] = load(DIR + rel + ".ogg")
	return _streams[rel]


# ------------------------------------------------------------------ node

func _init() -> void:
	name = "SoundBank"
	process_mode = Node.PROCESS_MODE_ALWAYS   # keeps fading/ducking while the tree is paused


func _enter_tree() -> void:
	_inst = weakref(self)


func _exit_tree() -> void:
	for c in get_children():   # drop streams now, or playbacks keep the loops alive
		if c is AudioStreamPlayer or c is AudioStreamPlayer3D:
			c.stop()
			c.stream = null
	if _inst and _inst.get_ref() == self:
		_inst = null
		_streams.clear()


func _ready() -> void:
	_rng.randomize()
	var bus := BUS if AudioServer.get_bus_index(BUS) >= 0 else "Master"
	for i in POOL_2D:
		var p := AudioStreamPlayer.new()
		p.bus = bus
		add_child(p)
		_pool_2d.append(p)
	for i in POOL_3D:
		var p := AudioStreamPlayer3D.new()
		p.bus = bus
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.unit_size = UNIT_SIZE
		p.max_db = 0.0
		p.panning_strength = PANNING
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p)
		_pool_3d.append(p)
	_music_a = _music_player(bus)
	_music_b = _music_player(bus)


func _music_player(bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	p.volume_db = SILENT_DB
	add_child(p)
	_gain[p] = [0.0, 0.0]
	return p


func _process(delta: float) -> void:
	# Duck down fast (40 dB/s), recover slowly (12 dB/s).
	_duck = move_toward(_duck, _duck_target, delta * (40.0 if _duck_target < _duck else 12.0))
	for p: AudioStreamPlayer in [_music_a, _music_b]:
		var g: Array = _gain[p]
		g[0] = move_toward(g[0], g[1], delta / MUSIC_FADE_S)
		if not p.playing:
			continue
		if g[0] <= 0.0 and g[1] <= 0.0:
			p.stop()
			continue
		var base: float = MUSIC[p.get_meta("id")].db if p.has_meta("id") else 0.0
		p.volume_db = base + _duck + linear_to_db(maxf(g[0], 0.001))


func _play(id: StringName, at: Variant, pitch_scale: float, volume_db: float) -> bool:
	var d: Dictionary = BANK.get(id, {})
	if d.is_empty():
		push_warning("SoundBank: unknown sound id %s" % id)
		return false
	var now := Time.get_ticks_msec()
	if now - int(_last_ms.get(id, -100000)) < int(d.cooldown):
		return false
	_last_ms[id] = now
	var files: Array = d.files
	var vi := _rng.randi_range(0, files.size() - 1)
	if files.size() > 1 and vi == int(_last_variant.get(id, -1)):
		vi = (vi + 1) % files.size()   # never the same variant twice in a row
	_last_variant[id] = vi
	var s := stream("sfx/" + files[vi])
	if s == null:
		return false
	var positional: bool = at is Vector3 and d.get("pos", false) \
		and get_viewport() and get_viewport().get_camera_3d() != null
	var p: Node = _voice(id, int(d.voices), positional)
	p.stream = s
	p.pitch_scale = maxf(0.05, pitch_scale * (1.0 + _rng.randf_range(-1.0, 1.0) * float(d.pitch)))
	p.volume_db = float(d.db) + volume_db + _rng.randf_range(-1.0, 1.0) * float(d.vol)
	if positional:
		(p as AudioStreamPlayer3D).global_position = at
	_started[p] = now
	_owner_id[p] = id
	p.play()
	return true


## Free player from the right pool; at the id's voice cap steal its oldest voice,
## pool exhausted -> steal the oldest voice overall.
func _voice(id: StringName, max_voices: int, positional: bool) -> Node:
	var pool: Array = _pool_3d if positional else _pool_2d
	var mine: Array = []
	var free: Node = null
	for p in pool:
		if p.playing:
			if _owner_id.get(p) == id:
				mine.append(p)
		elif free == null:
			free = p
	if mine.size() >= max_voices:
		return _oldest(mine)
	return free if free else _oldest(pool)


func _oldest(players: Array) -> Node:
	var best: Node = players[0]
	for p in players:
		if int(_started.get(p, 0)) < int(_started.get(best, 0)):
			best = p
	return best


func _music(id: StringName) -> void:
	if id == _music_id:
		return
	_music_id = id
	for p: AudioStreamPlayer in [_music_a, _music_b]:
		_gain[p][1] = 0.0                       # fade out whatever plays
	if id == &"" or not MUSIC.has(id):
		return
	var next := _music_a if _gain[_music_a][0] <= _gain[_music_b][0] else _music_b
	var s := stream("music/" + MUSIC[id].file)
	if s == null:
		return
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true  # .import defaults to loop=false
	next.stop()
	next.stream = s
	next.set_meta("id", id)
	_gain[next] = [0.0, 1.0]
	next.volume_db = SILENT_DB
	next.play()
