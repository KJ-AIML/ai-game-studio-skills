---
name: game-qa-agents
description: "Use when QA-testing a game or interactive app with agents instead of (or before) human testers: gameplay and movement QA with autoplay probe scenes and per-frame logs (hit/contact accuracy, foot sliding, rule correctness, bot win rates, sounds and haptics); stability QA (desktop soak, memory and orphan nodes, network stress with packet loss and reconnects, on-device soak over adb: FPS, thermal, battery, logcat); graphics QA when UI or art looks blurry, cut out or fake (upscale audit, 200 % crops, fake-UI audit). Also when writing a QA report, filing reproducible bugs with seeds, re-testing fixes, mutation-checking acceptance tests, or routing bugs to their owners. Engine-agnostic, Godot 4 scripts included."
license: MIT
---

# Game QA with agents

A QA agent's value is turning "it feels off" into numbers an owner can fix and a re-test can
verify. PolyDock's QA1 found that the racket was ~1 m from the ball at contact while 192 unit
tests were green; QA2 found that phones stopped sending sensors after the screen turned off, by
reading code while devices were unreachable. Both reports are in `docs/qa/` of the (private) PolyDock repo
and are the models for the templates here.

## When this skill applies (full trigger list)

The front-matter description is kept under the 1024-character limit of the skill spec; this is the complete list it summarises.

Use when QA-testing a game or interactive app with agents instead of (or before) human testers: gameplay and movement QA with probe scenes that autoplay the real game and log per-frame state, measuring hit/contact accuracy, foot sliding, characters gliding in non-locomotion poses, teammate collisions, rule correctness against geometry, bot difficulty via win rates, sounds and haptics per event; stability QA with desktop soak loops tracking memory and orphan nodes, network stress over loopback with packet loss, jitter, blackouts and reconnects, and on-device soak over adb (FPS and GPU p95, thermal, battery, logcat, pause/resume lifecycle). Also when writing or reviewing a QA report, filing reproducible bugs with seeds, running a re-test after fixes (fixed / partial / regressed), mutation-checking acceptance tests, or routing bugs to the agent that owns the area. Also graphics QA when UI or art looks blurry, cut out or fake: asset inventory with upscale factors per resolution, 200 % nearest-neighbour crops, fake-UI audit (coming-soon buttons, stats with no effect). Engine-agnostic with Godot 4 scripts included; worked example is PolyDock / Tennis Brothers QA1, QA2 and QA3.

## 1. Ground rules for a QA agent

- **Do not edit game code.** Write probe/driver scenes and scripts under a debug folder
  (`app/debug/qa/`, `app/debug/qa2/`), analysis scripts in `/tmp/qaN/`, the report in
  `docs/qa/<date>-qaN-<topic>.md`, evidence in `docs/qa/captures/qaN_*`.
- **Drive the real thing.** Instantiate the shipping scene and feed inputs through the same API the
  controllers use. Mocks find mock bugs.
- **Measure what the player sees**: drawn ball, skinned bone positions, audible sounds, not only
  simulation state. (PolyDock's re-test switched to `ball_view.ball_position()` once the drawn ball
  was steered toward the racket.)
- **Seed everything** (`--seed=N`); every bug carries an exact repro command.
- **Verify twice.** Reproduce each bug at least twice (other seeds, other characters, other side)
  before filing. Mark code-reading findings as "static, needs device confirmation".
- **Record the tree you tested.** Other agents edit concurrently: note the commit and dirty files
  (QA2 listed `main.gd`, `ball_physics.gd`, ... as being edited) and re-run on the latest tree.
- **Devices**: follow the device etiquette in `ai-game-studio-workflow` §12; if a device is
  unreachable, write the blocked tests and exact commands into the report and move on.

## 2. Plan the round

Split into parallel agents by concern, each with its own report:

| Round | Scope | PolyDock |
| --- | --- | --- |
| Gameplay & movement | contact, locomotion, positioning, rules, balance, audio/haptic/HUD per event, flow edges | QA1: 19 bugs, 9 major |
| Stability, perf, network | soak + memory, flow edge cases, loopback network stress, device soak, lifecycle | QA2: QA2-01..10 |
| Re-test | status of every prior bug + side effects + regression sweep | QA1 re-test: 12 fixed, 5 partial, 4 new |

Before testing, read the specs (design doc, character spec, rules, ADRs) and write down the
expected behaviour per area with numbers. A bug is a measured deviation from a written expectation.

## 3. Gameplay probes

Open [`references/probe-patterns.md`](references/probe-patterns.md) for the probe architecture,
the JSONL schema, and engine notes (Godot, Unity, Unreal, web). Godot starting points:

- [`scripts/godot/qa_probe.gd`](scripts/godot/qa_probe.gd): loads the real game scene, scripted
  player (timing offset/spread, miss rate, input latency), logs per-frame actors (pos, vel, anim,
  feet, tool head), contact-frame distances, signals, sounds, haptics; frame captures in windowed
  mode. Edit only the ADAPTER block.
- [`scripts/godot/foot_slide.gd`](scripts/godot/foot_slide.gd): fixed 240 Hz step, manual animation
  advance, planted-foot speed as % of body speed per character × scale × direction × speed.
- [`scripts/godot/sfx_logger.gd`](scripts/godot/sfx_logger.gd): subclass the sound bank to log every
  play request.
- [`scripts/analyze_probe.py`](scripts/analyze_probe.py): engine-agnostic metrics from the JSONL
  (`python3 -I analyze_probe.py run.jsonl --expect-sfx ball_hit=hit`).

Run the probe over a matrix, not one happy path: every mode × every character × left/right-handed
× near/far side × timing (perfect `--offset=0`, decent `±150 ms`, novice `±320 ms`) × latency
(0 and realistic, e.g. 130 ms for phones) × long durations (240 s per mode).

## 4. Gameplay metrics (definitions and thresholds)

Full catalog with formulas and PolyDock before/after numbers:
[`references/metrics-catalog.md`](references/metrics-catalog.md). The core set:

| Metric | Definition | Accept (PolyDock) |
| --- | --- | --- |
| Contact distance | 3D distance tool head ↔ ball at the **animation's contact frame** (first frame after the hit event where the clip reaches its contact time) | median ≤ 0.2 m, p90 ≤ 0.3 m (was 0.94–1.29 m; fixed 0.07–0.17 m) |
| Remote hits | ball position relative to the hitter at the hit event, bucketed by timing offset | no bucket > ~0.5 m (was 3.3 m at −300 ms) |
| Foot slide | planted-foot horizontal speed / body speed | ≤ ~8 % (was 40–60 %, fixed 4–6 %) |
| Gliding | frames moving > 1 m/s with no stepping (swing/emote pose sliding) | 0 % (was 26 %, 99 % when spamming) |
| Partner separation | min teammate distance, count of approaches < 0.9 m | 0 pass-throughs (was 34 in 27 points) and no deadlock |
| Rules vs geometry | every line call recomputed from bounce position + ball radius | 100 % agreement (~500 bounces) |
| Balance | points won by a scripted player per skill level vs each bot level | decent 30–70 %, novice > 10 %, rallies end (was 0 winners in 5 × 240 s) |
| Sounds per event | sound requests matching each gameplay event within ~120 ms | exactly 1 (0 missing, 0 duplicate) |
| Haptics routing | haptic requests per player id | only the acting player's phone; room-wide only where designed |
| Text vs behaviour | every on-screen instruction actually works | "swing to play again" must work (QA1-13) |

Also file what you can only see: captures at the contact frame from a close-up camera
(`--closeup=<slot> --cam-x/y/z`) and from the broadcast camera; the broadcast view compresses depth
and hides misses.

## 5. Stability QA

Open [`references/stability-qa.md`](references/stability-qa.md) for protocols and interpretation:

- **Desktop soak** ([`scripts/godot/soak_loop.gd`](scripts/godot/soak_loop.gd)): loop the real flow
  through every mode for 10–30 min; CSV of FPS, frame p95/worst, hitches > 50 ms, static/video
  memory, objects, nodes, resources, orphans; snapshot 3 frames after each return to the menu;
  STUCK watchdog. Plateau = OK; linear growth per cycle = leak. Isolate leaks with
  [`scripts/godot/orphan_repro.gd`](scripts/godot/orphan_repro.gd).
- **Flow edge cases**: disconnect on every screen and mid-transition, invalid player ids, everyone
  leaves, restart spam, double-press of PLAY AGAIN.
- **Network stress over loopback** ([`scripts/godot/net_stress.gd`](scripts/godot/net_stress.gd)):
  capacity + reject, graceful vs silent drop timing, host silent, app restart with the same device
  id, handshake-abort churn, malformed payloads, loss/jitter/blackout via `LossyProxy`, full
  integration with simulated clients streaming at the real rate. Record times, not just pass/fail.
- **Device soak** ([`scripts/godot/device_soak.gd`](scripts/godot/device_soak.gd) +
  [`scripts/adb_device_soak.sh`](scripts/adb_device_soak.sh)): 10 min of real gameplay, SOAK lines
  per 30 s (FPS, frame p95, GPU avg/p95, 3D scale, memory) plus thermal, battery, CPU freq, PSS,
  logcat crashes/ANR.
- **Lifecycle on device**: screen off/on, HOME and back, incoming call, rotation, Wi-Fi toggle,
  app kill + relaunch; check the input stream rate recovers (PolyDock QA2-01: sensors never
  restarted after `onMainPause`).

## 5b. Graphics QA (when it looks blurry, cut out or fake)

Open [`references/graphics-qa.md`](references/graphics-qa.md). PolyDock QA3 found the sliced
front end broken at every resolution (21 findings, 2 blockers) with four tools:

1. Windowed captures of every screen and state at 1920x1080 and 2560x1600 (+ device; larger
   sizes computed). Warn the owner: capture windows pop up on their screen.
2. **Asset inventory with upscale factors** per resolution: `S x drawn / source`
   ([`scripts/upscale_audit.py`](scripts/upscale_audit.py)); > 1.0x soft, > 1.5x broken
   (PolyDock: 1.40x at 1080p up to 5.2x on 4K; 9-slice centres 13x).
3. **200 % crops** with nearest-neighbour zoom ([`scripts/crop_zoom.py`](scripts/crop_zoom.py)) of
   feet, cut-out edges, 9-slice seams, icons, text over art; sliced sprites on magenta at 4x.
4. **Fake-UI audit**: press everything; flag "coming soon" buttons, stats nothing reads,
   controls inert in some input mode, placeholder text.

End with a rebuild (3D / code-drawn) vs hide vs keep table so the coordinator can route it.

## 6. Bug reports

Template: [`templates/qa-report.md`](templates/qa-report.md); single entry:
[`templates/bug-entry.md`](templates/bug-entry.md). Every bug has:

- **ID** `QA<round>-<nn>` (stable forever; new bugs in a re-test take the next numbers).
- **Severity**: major/High (breaks the core loop or strands players), minor/Medium, cosmetic/Low,
  Info (measured behaviour worth knowing, design decision needed).
- **Area/owner**: the folder or agent that will fix it (avatar/rig, gameplay `main.gd`, HUD,
  audio, core/network, android-plugin, env/perf). One bug can name two owners; say who leads.
- **Repro**: exact command with flags and seed; how often it reproduces (e.g. 3/3, 7/7).
- **Expected** (cite the spec line) vs **Actual** (numbers, distributions, a small table).
- **Evidence**: capture/log paths.
- **Suspected cause**: file:function and the constant or line, phrased as suspicion.

Close the report with "What works (verified)", "Not tested / limits" with reasons, and top risks
before giving the build to players.

## 7. Re-test protocol

Template: [`templates/retest-section.md`](templates/retest-section.md). A fresh agent appends a
`# Re-test (<date>, HEAD <hash>, v<version>)` section:

1. Re-run every repro on the same seeds plus new ones, all variants.
2. Status table: `ID | fixed / partially / not fixed / regressed / by design? | before → after numbers`.
3. **Hunt side effects of each fix.** Every fix that adds a constraint or a wait creates a new
   failure at its edge: PolyDock's partner-separation fix caused a doubles serve deadlock (QA1-21);
   the no-remote-hits fix made the ball hover mid-air when phone latency is real (QA1-22); changing
   banner text silenced the win fanfare because audio parsed the text (QA1-20).
4. Regression sweep of the previous "what works" list.
5. Update probes if the fix changed what must be measured, and say so.

## 8. Mutation checks

For each acceptance test a fix adds: revert only the fix (stash or edit), run the test, confirm it
fails for the right reason, restore exactly, confirm green. Report "mutation: fails without fix ✔".
A test that passes with the bug present is decoration. Never leave the tree modified; other agents
are working in it.

## 9. Routing and closing the loop

- The summary table's area column is the routing table. The coordinator sends each owner only its
  bugs, with IDs, repro commands and numbers verbatim.
- Fix commits cite IDs (`fix(tennis_brothers): QA1-05/06/07 — ...`); the report's after-fix section
  lists the verifying measurement (`C4b 31.6 s → ~20 ms`).
- Decisions surfaced by QA (timeouts, reconnect semantics, pause when everyone leaves) go to an ADR
  (PolyDock ADR 0011) or to the owner as a question with a recommendation.
- Iterate fix → review → re-test until no major/High is open; then release.

## 10. Pitfalls

- Only testing headless: captures and camera-dependent bugs need a window
  (`--resolution 1280x720`), and some renderer features differ.
- Measuring at the gameplay hit event instead of the animation contact frame (hides the visual miss).
- Measuring at default scale when the game scales characters (PolyDock 1.2 near, 1.5 far).
- Treating host-machine artifacts as game bugs (Mac 60↔145 Hz switching stalls ~1 s on every
  screen) or trusting a broken monitor (`RENDER_TEXTURE_MEM_USED` underflow on Metal).
- Jittered proxies reorder packets: unreliable-sequenced channels drop late ones, so measured loss
  exceeds injected loss. Note it; do not file it as a bug without device evidence.
- Filing a race you could not reproduce. Record it under limits with attempts (QA1: 0/3).
- Spending an hour retrying unreachable devices. Report blocked, hand over commands.
- Re-test done by the agent that wrote the fix or the original report author with the fixer's notes.

Related: `ai-game-studio-workflow` (how the coordinator briefs QA, routes bugs and commits fixes),
`motion-sports-gameplay` and `shared-character-rig-pipeline` (what the contact and locomotion
metrics are testing).

## Files in this skill

| File | Open when |
| --- | --- |
| [`references/metrics-catalog.md`](references/metrics-catalog.md) | Choosing/defining gameplay metrics and thresholds |
| [`references/probe-patterns.md`](references/probe-patterns.md) | Building a probe for any engine; JSONL schema; analysis |
| [`references/stability-qa.md`](references/stability-qa.md) | Soak, leaks, network stress, device soak, lifecycle |
| [`references/graphics-qa.md`](references/graphics-qa.md) | Graphics audit: asset inventory, upscale factors, 200 % crops, fake UI |
| [`templates/qa-report.md`](templates/qa-report.md) | Writing a QA report |
| [`templates/bug-entry.md`](templates/bug-entry.md) | Filing one bug |
| [`templates/retest-section.md`](templates/retest-section.md) | Appending a re-test |
| `scripts/analyze_probe.py` | Computing metrics from any engine's JSONL |
| `scripts/godot/*.gd` | Godot 4 probe, foot slide, soak, net stress, device soak, sfx logger, orphan repro |
| `scripts/adb_device_soak.sh` | Android device soak sampling (thermal, battery, PSS, logcat) |
| `scripts/upscale_audit.py` | Upscale factor per asset per resolution (SOFT / BROKEN marks) |
| `scripts/crop_zoom.py` | Nearest-neighbour evidence crops (200–400 %) |
