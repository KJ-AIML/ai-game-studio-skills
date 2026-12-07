# Testing audio without ears

PolyDock: `app/cartridges/tennis_brothers/tests/test_audio.gd` (custom harness: methods
`test_*`, assertion object `t` with `ok/eq/not_null`; the same shape works in GUT or gdUnit4),
`app/debug/qa/sfx_logger.gd` (logging bank for QA runs), QA report
`docs/qa/2026-12-07-qa1-gameplay.md` (QA1-14, QA1-18, QA1-20).

## 1. Assets: every id has a file, every file loads

```gdscript
func test_every_bank_file_loads() -> void:
	for path in Sfx.all_paths():            # bank + music tables → res:// paths
		var s: AudioStream = load(path)
		t.ok(s is AudioStreamOggVorbis, "%s loads as OGG Vorbis" % path)
		if s == null: continue
		var len := s.get_length()
		if path.contains("/music/"):
			t.ok(len >= 60.0 and len <= 90.0, "%s loop is 60–90 s (got %.1f)" % [path, len])
		else:
			t.ok(len > 0.02 and len <= 4.0, "%s is a short SFX (got %.2f s)" % [path, len])

func test_audio_budget_under_8mb() -> void:
	var total := 0
	for path in Sfx.all_paths():
		total += FileAccess.open(path, FileAccess.READ).get_length()
	t.ok(total < 8 * 1024 * 1024, "total audio %d bytes" % total)
```

## 2. Every call site resolves to a bank id

Static scan of the game's own scripts (excluding tests):
- `Sfx\.play\(&"(\w+)"` and `Sfx\.music\(&"(\w*)"` everywhere;
- UI sound names on lines containing `UiKit.play(` or `.sound = `, checked against `UI_SOUNDS`;
- in the audio folder, the listener's `_play\(&"(\w+)"`;
- every other `&"…"` literal in the listener file that is not a key of its `SIGNALS` table
  (catches ids returned by helpers such as `hit_id(power)`).
Assert the scan found a plausible number of sites (≥ 10) so a regex that silently matches
nothing cannot pass.

## 3. Bank behaviour

- Without an instance: `Sfx.play(&"hit")` returns false (no crash, no audio needed in tests).
- With an instance on the game bus: first `ui_ready` plays, an immediate second one is rejected
  by the cooldown.
- Voice cap: clear the cooldown between calls (`bank._last_ms.erase(&"step")`), play 6 times,
  count players owned by `step` that are playing, assert ≤ `voices`.
- Every pooled player's `bus` is the game bus.
- `music(&"match")` → `current_music() == &"match"`; `music(&"")` → `&""`.
- Free the bank and wait ~0.15 s before removing the bus (the audio server drops playbacks
  asynchronously).

## 4. Each cue fires exactly once per event (stub signals)

Build a stand-in for the gameplay node from source at test time, so the listener can be tested
without the real match:

```gdscript
const STUB_SRC := """extends Node
signal match_started()
signal point_ended(winner_side: int, reason: String, result: Dictionary)
signal match_ended(summary: Dictionary)
signal ball_hit(slot: int, shot: int, power: float, grade: int, pos: Vector3)
var humans := [true, false]
func _team_has_human(side: int) -> bool:
	return humans[side]
"""

func _make_stub(near_human: bool, far_human: bool) -> void:
	var gd := GDScript.new()
	gd.source_code = STUB_SRC
	gd.reload()
	_stub = Node.new()
	_stub.set_script(gd)
	_stub.humans = [near_human, far_human]
	add_child(_stub)
	_ma = MatchAudio.new()
	_stub.add_child(_ma)
	_cues = []
	_ma.cue.connect(func(id: StringName) -> void: _cues.append(id))

func _expect_only(expected: Array, msg: String) -> void:
	var got := _cues.duplicate(); got.sort()
	var want := expected.duplicate(); want.sort()
	t.eq(got, want, msg)      # exact multiset: catches missing AND duplicated cues
	_cues.clear()
```

Cases PolyDock covers:
- every signal in `SIGNALS` is hooked on the stub;
- vs bots: human win → `[point_won, crowd_clap]`; bot win by miss/out → `[point_lost, crowd_ooh]`;
  bot double fault → child's point;
- PvP: both sides → `[point, crowd_clap]` (no sad cue on a shared screen);
- kick-off once; game → `[game_win, crowd_cheer]` replacing the point cue; set → `set_win`;
  `point_ended{match}` followed by `match_ended` → `[match_win, crowd_cheer]` exactly once; a
  second `match_ended` → `[]`; after a new `match_started`, `match_ended` alone → fanfare again;
- ball cues: power 0.2 → `hit_soft`, 0.5 with EARLY grade → `hit` only, 0.9 with PERFECT →
  `[hit_power, perfect]`; net touch + net call → `[net, call_out]` (no double net thud).

Comparing sorted lists (not "contains") is what makes these exactly-once tests.

## 5. End-to-end through the real flow

Instantiate the real flow scene, skip to a match, find the listener child, connect to `cue`,
force points for one side until `is_game_over()`, then assert:
`match_win == 1`, `set_win == 0` (the deciding set is the match fanfare), `game_win ≥ 1`,
`point_won + point ≥ 1`, `point_lost == 0` for a side that never lost. A second test checks
music follows the front end: `menu` on title, `match` in play, `menu` after `show_menu()`.

## 6. QA logging bank

`sfx_logger.gd` extends the bank and overrides `_play` to append
`{ms, id, played}` to a static log; QA probes (`qa_probe.tscn`, `qa_flow.tscn`) swap it in and
write the log into their JSONL. That is how QA1-20 was found: counting `match_win` over 7
finished matches gave 0, and `point_won`/`point_lost` over 240 s of PvP gave 0. Also how QA1-14
was found: two `countdown_go` at t=3.01 and t=3.65. Logging `played=false` too shows cooldowns
swallowing duplicates (a symptom worth fixing at the source).

Useful counts from a long bot run: cues per minute per id (steps and crowd should not dominate),
pairs that must co-occur (`match_win` with `crowd_cheer`), cues that must never appear in a mode
(`point_lost` in PvP).

## 7. Mutation check

After the fix, temporarily reintroduce the bug and run the suite:
- delete the `_match_done` guard → "match fanfare exactly once" must fail;
- route `point_ended` through a text check again → PvP / match tests must fail;
- drop a variant file → "every bank file loads" must fail.
A test that still passes with the bug back is not protecting anything. Restore and re-run.

## 8. Objective checks on the files (offline, Python)

```sh
python scripts/synth.py --out /tmp/a --report   # duration, peak dBFS, LUFS (≥ 0.4 s clips)
ffmpeg -hide_banner -i music_menu.ogg -af ebur128=peak=true -f null - 2>&1 | grep -E "I:|Peak:"
```
- Decoded SFX peak ≤ -1 dBFS (decode with soundfile, `20·log10(max|x|)`).
- Music integrated -16 ± 0.5 LUFS, true peak ≤ -1.5 dBFS.
- Loop seam: `max|x[0] - x[-1]|` should be no larger than typical sample steps inside the loop.
- Determinism: render a cue twice, compare **decoded samples** (`np.array_equal`); OGG bytes
  differ because of the random Ogg stream serial.
- Harshness proxy: share of spectral energy above 4 kHz per cue; compare against the softest
  accepted cues rather than an absolute number.

None of this replaces an owner listening on the target device; report results as "measured,
not ear-tested" until they have.
