# Godot 4 runtime: bus, sound bank, listener, ducking

PolyDock files: `app/cartridges/tennis_brothers/audio/sfx.gd` (bank),
`audio/match_audio.gd` (listener), `ui/ui_kit.gd` (bus + UI sound names), `flow.gd` (owner).
Generic bank: `../scripts/sound_bank.gd`. For bus effects (reverb, limiter, EQ), import settings
and AudioStreamInteractive, see the Godot docs ("Audio buses", "Audio streams", `AudioEffect*`
classes); no dedicated Godot audio skill is installed.

## Ownership and lifecycle

```
flow.gd (game root, lives for the whole session)
 ├─ UiKit.ensure_bus()            # _ready: create "TennisBrothers" bus → Master
 ├─ add_child(Sfx.new())          # one bank, outlives every screen
 ├─ Sfx.music(&"menu")            # title, mode select, character select, results
 ├─ start match: match_node.add_child(MatchAudio.new()); Sfx.music(&"match")
 └─ _exit_tree: UiKit.remove_bus()
```

- The bank must be owned by something that outlives screens: a UI click sound started by a
  screen that is freed in the same frame would cut off if the screen owned the player.
- UI code does not know ids directly: `UiKit.UI_SOUNDS = {"move": &"ui_move", "confirm":
  &"ui_confirm", "back": &"ui_back", "deny": &"ui_deny", "soon": &"ui_soon", "ready": &"ui_ready",
  "start": &"countdown_go"}`, and `UiKit.play(self, "confirm")` forwards to `Sfx.play`.
- **Per-game bus.** In a multi-game host (PolyDock cartridges) each game creates its own bus on
  enter and removes it on exit; the game's sound toggle mutes that bus only. Never mute or
  change Master from game code; the platform owns it.
- No `class_name` on the bank (cartridge rule against global-name collisions); callers
  `preload()` it and call static functions. A static `WeakRef` to the live instance makes every
  call a no-op when no bank exists.

## Bank table fields

| Field | Meaning | PolyDock range |
| --- | --- | --- |
| `files` | variant file stems under `sfx/` | 1–4 |
| `db` | base level; all files peak at -1.5 dBFS so this is the mix | hits -1…-5, calls -6…-11, UI -6…-10, crowd -10…-12, steps -22 |
| `pitch` | ± random fraction of pitch | 0 for melodic cues, 0.02–0.12 for noises |
| `vol` | ± random dB | 0–2 |
| `cooldown` | ms before the same id may start again | 30 (ui_move) … 1000 (match_win) |
| `voices` | max simultaneous voices of this id | 1 for calls/fanfares, 2–3 for hits/crowd/steps |
| `pos` | may play as AudioStreamPlayer3D when a position and a 3D camera exist | hits, bounce, net, whoosh, steps |

Caller-side modulation stays possible: `Sfx.play(id, pos, pitch_scale, volume_db)`. PolyDock
uses it for hit pitch by power and quieter later bounces (`-4 dB · (index-1)`).

## Voice allocation

1. Count playing voices owned by this id. At the cap: reuse this id's oldest voice.
2. Else take any free player in the pool (2D or 3D).
3. Else steal the oldest voice in the pool.

This keeps a burst of steps from evicting a fanfare (steps hit their own cap of 3 first).

## Music crossfade and ducking

- Two `AudioStreamPlayer`s with a `[current, target]` linear gain each; `_process` moves current
  toward target at `delta / 1.2 s`; volume = `MUSIC[id].db + duck + linear_to_db(gain)`.
- `music(id)`: same id → return (no restart when a screen re-requests the menu loop); otherwise
  set both targets to 0, start the new track on the quieter player at gain 0 → 1.
- Duck: `_duck` moves toward the target at 40 dB/s going down, 12 dB/s coming back (fast dip,
  gentle recovery). Target -8 dB.
- The listener asks for ducks with a duration: `_duck_for(1.4)` after a point, `_duck_for(2.4)`
  after game/set/match/kick-off; it keeps the longest pending duration, releases when it expires,
  and releases on `_exit_tree` so a freed match never leaves the music ducked.
- `process_mode = ALWAYS` on the bank so fades and duck release continue while the tree is paused.
- Loop flag set in code (`AudioStreamOggVorbis.loop = true`) because the importer default is
  `loop=false`.

## The listener node (signal-driven cues)

```gdscript
extends Node
signal cue(id: StringName)   # every sound requested; tests and QA count these

const SIGNALS := {
	&"match_started": "_on_match_started",
	&"point_ended": "_on_point_ended",    # (winner_side, reason, {game, set, match, pvp})
	&"match_ended": "_on_match_ended",
	&"ball_hit": "_on_ball_hit",          # (slot, shot, power, grade, pos)
	# ...
}

func _ready() -> void:
	var m := get_parent()
	for s in SIGNALS:
		if m.has_signal(s):
			m.connect(s, Callable(self, SIGNALS[s]))
			_hooked[s] = true

func _play(id: StringName, at: Variant = null, pitch := 1.0, db := 0.0) -> void:
	cue.emit(id)
	Sfx.play(id, at, pitch, db)

func _on_point_ended(side: int, reason: String, result: Dictionary) -> void:
	if result.get("match", false):
		_match_fanfare()                  # once-guarded by _match_done
		return
	# Bigger result replaces the point cue. Literal ids (no string building), so the
	# call-site scan test can see every id this file uses.
	if result.get("set", false):
		_play(&"set_win"); _play(&"crowd_cheer"); _duck_for(2.4)
		return
	if result.get("game", false):
		_play(&"game_win"); _play(&"crowd_cheer"); _duck_for(2.4)
		return
	_duck_for(1.4)
	if result.get("pvp", false):
		_play(&"point"); _play(&"crowd_clap")          # neutral on a shared screen
	elif _team_has_human(side, reason):
		_play(&"point_won"); _play(&"crowd_clap")
	else:
		_play(&"point_lost"); _play(&"crowd_ooh")
```

Rules:
- Attach the listener as a child of the gameplay node from outside (the flow), so gameplay code
  has zero audio knowledge and the listener can be removed for headless sims.
- `has_signal` guard + `is_hooked(sig)` accessor: tests assert every signal in the table is
  actually connected (a renamed signal fails loudly instead of going quiet).
- Facts travel in signal arguments. If audio needs to know "was it a PvP point", add it to the
  gameplay result dictionary; do not reconstruct it from HUD strings, node names or colors.
- One-shot guards for terminal events (`_match_done`), reset at the next start.
- Polling is the exception: PolyDock polls avatar travel only for footsteps (no step event),
  skips jumps > 3 m (teleports between points) and does not emit `cue` for steps (too frequent
  to log usefully).
- Scheduled cues use the wall clock: the serve toss signal carries `apex_ms`; `_process` plays
  `countdown_tick` when `Time.get_ticks_msec()` reaches it (a timing aid for kids).

## Anti-patterns (QA findings and what the code guards against)

| Symptom | Cause | Fix |
| --- | --- | --- |
| Match fanfare never plays (QA1-20) | listener matched banner text `ends_with(" WIN!")`; copy changed to "TEAM %d WINS!" | listen to `point_ended`/`match_ended` signals |
| PvP points silent (QA1-20) | banner text "%s POINT!" unknown to the text matcher | `result.pvp` flag → neutral `point` cue |
| `countdown_go` twice 0.64 s apart (QA1-14) | start button played it and the PLAY! banner text triggered it again | one owner per cue; kick-off cue only from `match_started` |
| Music could stay ducked after leaving a match | duck released only by a timer in the freed node | listener calls `Sfx.duck(false)` in `_exit_tree` |
| Loops kept alive after leaving the game | players still reference streams | stop players, null streams, clear the cache on exit |
