# Probe patterns (engine-agnostic, Godot specifics)

A probe is a debug-only scene/script that runs the **real** game with a scripted player and writes
a machine-readable log. Analysis happens offline in Python, so one analyzer serves every engine.

## Architecture

```text
probe scene (debug folder)
 ├── loads the shipping game scene/level, configures the match through its public/debug API
 ├── scripted player: decides WHEN to send inputs (ideal time + offset/spread/miss), delays them by
 │   a simulated latency, sends them through the same entry point the real controller uses
 ├── loggers: per-frame state, contact-frame report, game signals/events, sound requests, haptics
 ├── optional capture: frames to JPG in a time window, optional close-up camera on one actor
 └── exits after --dur seconds (so agents can batch runs)
analysis (/tmp/qaN/*.py or scripts/analyze_probe.py): JSONL → metrics tables for the report
```

Design rules:
- **CLI flags for every dimension** of the test matrix: `--mode --seed --dur --log --characters
  --lefty --offset --spread --miss --latency --serve --points --games --drop/--rejoin --spam
  --allbots --cap-dir --cap-from --cap-to --cap-every --closeup --cam-x/y/z --nolog-frames`.
- **Debug hooks, not game edits.** If the probe needs "who hits next and when", ask the owner of
  the game code to expose `debug_receiver_id()` / `debug_pending_sweet_ms()`; reading private
  fields (`get("_oneshot")`) is acceptable only in debug code.
- **Log both simulation and visual state** (`ball` and drawn `vb`), so a fix that steers visuals is
  still measurable.
- **Human-readable trace on stdout** for non-frame events (`[qa] {...}`), full data in the file.
- **Keep probes after the round.** PolyDock committed `app/debug/qa/` and the re-test extended
  them (logs `vb`, `step`, `rk_api`). QA2's drivers were throwaway but kept for re-runs.

## JSONL schema (read by `scripts/analyze_probe.py`)

```json
{"ev":"setup","t":0,"humans":[1,2],"teams":{"1":0,"2":1}}
{"ev":"frame","t":1.234,"f":74,"actors":{"1":{"p":[0,0,13.4],"v":[1.8,0,0],"stepping":true,"anim":"Run_Forward","foot_l":[..],"foot_r":[..],"tool":[..]}},"ball":[0.2,0.9,13.8]}
{"ev":"contact","t":1.40,"actor":"1","bot":false,"anim":"Forehand","tool":[..],"ball":[..]}
{"ev":"event","t":1.21,"name":"ball_hit","actor":"1"}
{"ev":"sfx","t":1.22,"id":"hit_flat","played":true}
{"ev":"haptic","t":1.22,"pid":1,"pattern":"hit"}
{"ev":"point","t":9.8,"winner_team":0,"reason":"winner"}
```

Units: metres, seconds, engine world axes. Rounded to 1 cm. ~60 lines/s; 240 s ≈ 15k lines, fine.

## Scripted player

- Arm once per opportunity (key = rally/serve/phase), pick an offset, fire at ideal + offset.
- Profiles: perfect (`--offset=0`), decent (±150 ms, 10 % miss), novice (±320 ms, 15 % miss),
  spam (input every N ms, ignores the ball).
- Strength/direction randomised in the real range (PolyDock yaw 8–15 rad/s, 70 % forehand).
- Latency queue: deliver at `peak + latency` with the original peak timestamp, as a real network
  would (PolyDock phones ~100–150 ms → `ARRIVAL_GRACE_MS`).

## Fixed-step measurement (locomotion)

Frame-rate noise ruins sub-centimetre foot measurements. Spawn the character alone, switch the
animation player to manual processing, step logic and animation together at 240 Hz for 3 s, skip
the first second, sample bone world positions. Use the in-game scale (`foot_slide.gd`).

## Captures

Windowed run only (headless has no framebuffer): `--resolution 1280x720`, capture after
`frame_post_draw`, resize to ~960 px, JPG 0.8, file name with frame and time. Close-up camera
behind/beside the actor for contact; broadcast camera for "what the player sees". Compose
side-by-sides for the report; name evidence `qaN_<topic>.jpg`.

## Godot specifics

- Run a scene with args: `godot --headless --path app res://debug/qa/qa_probe.tscn -- --mode=1v1`;
  read with `OS.get_cmdline_user_args()`.
- SceneTree scripts for isolated repros: `godot --headless --path app -s res://debug/x.gd`.
- `Engine.max_fps = 60` for stable pacing; `Time.get_ticks_msec()` matches the game's clock.
- Connect many signals with `bind(name)`; bound args land after the real ones, so a handler with
  default-null parameters must find the name in the first unused slot.
- Skeleton bone world position: `sk.global_transform * sk.get_bone_global_pose(i).origin`.
- `AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL` + `anim.advance(dt)` for fixed steps.
- Android has no CLI args: give debug scenes `static var extra_args` and boot buttons, or use
  `am start ... --esa command_line_params "res://scene.tscn,--,--flag=1"`.
- GDScript lambdas capture by value: accumulate into arrays (`left.append(...)`) or `.assign`.

## Other engines

| Engine | Probe host | Inputs | State/bones | Logging |
| --- | --- | --- | --- | --- |
| Unity | test scene or PlayMode test loading the real scene; `-batchmode -executeMethod` | call the same input handler the controller uses (Input System `InputTestFixture` or your router) | `Animator.GetBoneTransform`, `transform.position`, `Rigidbody.velocity` | `StreamWriter` JSONL in `Application.persistentDataPath` |
| Unreal | Functional test / Gauntlet; `-ExecCmds` | PlayerController / Enhanced Input injection | `USkeletalMeshComponent::GetSocketLocation` | `FFileHelper` JSONL |
| Web (three.js/Phaser) | Playwright page with a `?qa=1` flag | dispatch the same events the controller sends | expose a debug getter on `window.__qa` | `page.on('console')` or download a Blob |
| Native mobile | instrumented build flavour | intent/URL flags | engine APIs | logcat/os_log lines prefixed `QA ` |

The analyzer and thresholds stay the same.
