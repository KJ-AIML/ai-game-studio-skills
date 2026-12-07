extends "res://game/audio/sfx.gd"
## NEEDS ADAPTING BEFORE IT PARSES: "res://game/audio/sfx.gd" above is a PLACEHOLDER. Point the
## extends at your game's real sound-bank script and match _play()'s signature to its single play
## entry point (PolyDock: _play(id, at, pitch_scale, volume_db) -> bool).
## Sound-bank logger pattern (Godot 4.x). From PolyDock app/debug/qa/sfx_logger.gd.
## Subclass the game's real sound bank in debug code, override its single play entry point, and
## record every request (id, accepted or throttled, time). The probe drains log_lines into its
## JSONL as {"ev":"sfx"} so analyze_probe.py can count sounds per gameplay event.
## Found in PolyDock: countdown "go" played twice (QA1-14), win fanfare never played after banner
## text changed (QA1-20, audio was parsing UI strings).
## If the game has no single entry point, hook AudioStreamPlayer creation instead, or add one:
## "one function every sound goes through" is worth having for QA alone.

static var log_lines: Array = []


func _play(id: StringName, at: Variant, pitch_scale: float, volume_db: float) -> bool:
	var ok: bool = super._play(id, at, pitch_scale, volume_db)
	log_lines.append({"ms": Time.get_ticks_msec(), "id": String(id), "played": ok})
	return ok
