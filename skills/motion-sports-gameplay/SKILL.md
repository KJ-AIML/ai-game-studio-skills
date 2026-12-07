---
name: motion-sports-gameplay
description: "Use when designing or fixing gameplay driven by phone motion (a phone swung like a racket, bat, club or ball) for tennis, badminton, table tennis, baseball, golf, bowling or similar party sports: swing detection from gyro peaks (never integrating the accelerometer), recentering, mapping phone clocks to host time, judging hits by the swing peak time with grace for late network events, timing as aim and swing speed as power, shot type from racket-face angle, mirrored far-side controls, auto-move assists, making the ball leave the racket (contact offset/delay from the animation), a ball hovering mid-air waiting for a late swing, serves with toss and faults, line calls, tennis scoring, special meters, bots tuned to a measured win rate, doubles partners that neither overlap nor deadlock, HUD/audio driven by gameplay signals, kid-friendly assists, haptics to the right phone, and headless tests with fake clocks, flow tests and mutation checks."
license: MIT
---

# Motion-controlled sports gameplay

How to turn a stream of phone motion samples into a sports game that feels fair to a 7-year-old
and stays testable. Distilled from Tennis Brothers (PolyDock cartridge, v0.7.0): 1–4 phones,
one shared tablet screen, near and far sides, bots filling empty slots, two QA rounds with 23
gameplay bugs measured and fixed. Transport, Android plugin and platform architecture are the
sibling skill `godot-android-motion-platform`.

Worked example paths: `app/core/motion/` (platform side) and
`app/cartridges/tennis_brothers/logic/` + `main.gd` (game side). Every number below is the
shipped, measured value: keep it as the default until you measure your own.

## 0. The rules that everything else depends on

1. **Never double-integrate the accelerometer for position.** It drifts out of the room within
   seconds. Classify **events**: peak gyro angular velocity, peak linear acceleration, and the
   recentered orientation at the peak.
2. **Aim comes from timing, not from where the hand points.** Players stand side by side at
   1–1.5 m from one screen; nobody can point a phone at a 3D target. Early/on-time/late against the
   ball's sweet spot is readable, learnable and fair on both court sides.
3. **Judge on the swing peak's host time, never on arrival time.** Detector release + Wi-Fi delay
   the event by ~100–150 ms; keep the hit pending that long after the window closes.
4. **Auto-move by default**: the character runs to the ball; the child only times the swing.
5. **The ball leaves the racket head.** Plan contact from the avatar's own animation data
   (racket-head offset and time to the contact frame); acceptance ≤ 0.15 m at the contact frame.
6. **All gameplay numbers in one tuning file**, units in names (`_MS`, `_DEG`), every constant
   commented with why and which bug set it (`tuning.gd`, 251 lines).
7. **Pure logic in static functions, flow in one `_tick(now_ms, delta)`** so tests drive time.

## 1. Pipeline (host side, per player)

```text
SENSOR packet ─▶ clock mapper ─▶ light low-pass (20 Hz, display only) ─▶ recenter q_rel
               (min offset, 3 s)                                         │
               raw lin_accel + gyro ─────────────────────────────────────┴▶ swing detector ─▶ SwingEvent
SwingEvent { player_id, host_time_ms (peak), duration_ms, peak_lin_accel, peak_gyro: Vector3,
             yaw_rate (signed), q_rel_at_peak, modifier_held }  ─▶ game: _pd_swing(event)
```

- Platform core emits **raw peaks**; the game decides forehand/backhand, shot type, aim, power.
- Detection uses **unfiltered** samples (filtering flattens a 100 ms swing); filter only for drawing.
- Recenter: player points the phone at the screen and presses RECENTER → store `q_ref⁻¹`,
  `q_rel = q_ref⁻¹ ⊗ q`. Uses GAME_ROTATION_VECTOR (no magnetometer: no indoor compass jumps).
- Templates: [`templates/swing_detector.gd`](templates/swing_detector.gd),
  [`templates/clock_mapper.gd`](templates/clock_mapper.gd). Depth:
  [`references/swing-and-timing.md`](references/swing-and-timing.md).

### Swing detector (shipped defaults, 100 Hz)

```text
IDLE ──|ω| > 4 rad/s or |a| > 10 m/s²──▶ ACTIVE (track peak |ω|, its vector, q_rel, time)
ACTIVE fires when |ω| < 0.7·peak after ≥ 30 ms, or at 140 ms
  peak |ω| < 6 rad/s and peak |a| < 14 m/s² → jiggle, back to IDLE (no cooldown)
  else emit event, COOLDOWN until peak + 300 ms (ignores the follow-through / pull-back)
yaw_rate = peak_gyro · yaw_axis (device z when held like a racket handle); sign = swing direction
```

### Clock mapping

`offset = min(arrival_host − unwrap(ts_phone))` over 3 s; `host_time = unwrap(ts) + offset`.
The fastest packet bounds the true offset; jitter never moves swing times. 64-bit storage.

## 2. From swing to shot (tennis; other sports in [`references/other-sports.md`](references/other-sports.md))

| Output | Input | Rule (Tennis Brothers) |
| --- | --- | --- |
| Hit or miss | `dt = peak_host_ms − sweet_ms` | window −260 / +240 ms (× per-player scale); before the bounce = "TOO EARLY" |
| Timing grade | `dt` | \|dt\| ≤ 70 ms PERFECT, else EARLY / LATE |
| Aim lane | grade + contact side | EARLY = cross-court (away from contact side), PERFECT = centre, LATE = down the line; lane x = ±2.9 m ± 0.35 jitter |
| Power | `max(|peak_gyro|, |yaw_rate|)` | 6 → 15 rad/s mapped 0..1, ease-out `1−(1−x)²`, floor 0.35; half speed ≈ 75 % power |
| Stroke side | `sign(yaw_rate)` + handedness | `swing_side = sign(yaw)` for right-handers, inverted for left |
| Shot type | face roll/pitch at peak (+ modifier) | pitch ≥ 35° LOB · roll ≥ +25° TOPSPIN · roll ≤ −25° SLICE · modifier held → LOB · else FLAT; roll mirrored by `sign(yaw_rate)` |
| Out risk | `dt / window_scale`, power | long from power > 0.8 and lateness > 120 ms; wide beyond \|dt\| 170 ms; × (1 − 0.55 land-in assist) |
| Off-side stroke | swing direction ≠ set-up side | power × 0.85; the stroke is played on the set-up side (never reach across the body) |

Template: [`templates/shot_logic.gd`](templates/shot_logic.gd).

### Far side: mirror controls (ADR 0009)

Everybody faces the same screen. **The player's right is the screen's right on both sides**: the
far avatar (facing the camera) is drawn mirrored (`avatar_left_handed = player_left XOR far_side`),
spin comes from the physical swing direction `sign(yaw_rate)` (same for either hand and side),
aim early/late is computed in screen terms. Kids never mentally flip left/right. Far-side humans
also get a **1.25× hit window** (depth is harder to read at 27 m), a bigger avatar (1.5× vs 1.2×),
bigger rings; **shot error is computed on `dt / window_scale`** so equal *relative* timing carries
equal out risk on both sides (measured equal out rates in a test).

## 3. Contact: make the ball meet the racket

Depth: [`references/contact-and-flight.md`](references/contact-and-flight.md),
template [`templates/ball_physics.gd`](templates/ball_physics.gd).

1. **Closed-form ball** (gravity + per-shot "spin drop" before the bounce, no drag): the game
   predicts bounce and contact exactly, which powers the landing-ring telegraph and auto-move.
2. **Contact point** = apex after the bounce, or the descent through the receiver's racket-head
   height if the apex is higher; take it on the rise if that would be > 0.65 s after the bounce or
   > 1.5 m behind the baseline; never < 0.12 s after the bounce.
3. **Racket geometry from the rig**: `avatar.contact_offset(world_side, smash)` = racket head at the
   clip's contact frame in world space (scale, facing, handedness included);
   `avatar.contact_delay(power, smash, held)` = seconds from `play_swing()` to that frame. Re-predict
   the contact at **that** height, send the avatar to `contact − offset`, start the clip one
   `contact_delay` before the ball gets there, launch from the racket head on the contact frame.
   A fixed `REACH = 0.75` m ignoring the 1.2×/1.5× display scale put the racket ~1 m from the ball.
4. **Early swing** in the window: decided now, struck at the predicted contact time. **Late swing**
   in the window: the ball waited at the racket, struck immediately. Never launch from wherever
   the ball is when the event arrives (QA1-02: balls returned from 2–3 m away).
5. **No mid-air hover** (QA1-22): plan the racket meeting point where an on-time swing's event
   typically lands (`contact + SLOW_FACTOR × (130 ms expected latency + clip lead)`) and **slow**
   the ball (time scale 1 → 0.35 over 80 ms of ball time before contact) instead of stopping it.
   Accept: drawn ball never below 30 % of its incoming speed before the hit with 130 ms latency.
6. **Draw the ball onto the racket** linearly during the clip's lead (≤ 0.15 s), from where it was
   drawn, so it never stops and never warps (special shots once jumped 0.4–1.4 m in one frame).
7. **Hard swing ≠ smash**: only a high ball (contact ≥ 1.55 m) or a serve/special jumps; a full-power
   groundstroke stays a groundstroke (QA1-05: jump smash at low balls, contact 11 frames late).

## 4. Serve, rules, scoring, bots

Depth: [`references/rules-bots-doubles.md`](references/rules-bots-doubles.md).

- **Serve**: toss in front of the **racket hand**, peaking at the racket head's serve contact
  (apex ≈ 0.53 s for a 1.4 m toss); window ±260 ms around the apex (first serve 1.6× and no
  "too weak" fault); early = LONG, late = NET, weak second serve (< 0.45) = NET. A dropped toss is
  never a fault: re-toss, and after 2 drops serve it in for them (with a TAP haptic). Practice swings
  that **peaked before the toss left the hand** are ignored even if they arrive after. Bots toss too.
- **ITF line calls**: ball IN if any part touches the line (centre within boundary + radius); serve
  box is diagonal (deuce court on even point totals); doubles alleys only when both sides have two.
- **Scoring**: 0/15/30/40, deuce, advantage, games, short sets for kids (first to 2, no tie-break,
  configurable win-by-two and best-of-3), serve alternates per game, doubles rotate the server
  within the team. Template [`templates/tennis_score.gd`](templates/tennis_score.gd).
- **Special meter (anti-snowball)**: per team 0..1; PERFECT +0.25, good +0.12, bot +0.08, +0.04 per hit
  after 4 in a rally, +0.15 for an unreturned winner — **but an all-bot team gets nothing from a child's
  miss**, a bot never spends a human teammate's special, and the receiver's window shrinks to 0.7×.
- **Bots** ([`templates/bot_brain.gd`](templates/bot_brain.gd)): difficulty of the incoming ball
  (pace, width, depth, spin) → miss / weak / normal. "friendly": miss 4 % + 20 % × difficulty, 30 % weak
  returns, run 6 m/s. Tuned by **measured win rate**, not feel: a kid with decent timing (±150 ms,
  10 % whiffs) wins ~45 % of points; perfect timing ~89 %; beginner (±320 ms) 14–19 %. A bot that never
  misses a reachable ball made rallies of 150 hits (QA1-09).
- **Doubles**: receivers split by screen-x halves; partners never closer than 1.0 m; when they must
  swap halves, the server walks the baseline while the partner goes **via the net (4.5 m)**, and a
  crossing pair is pushed front/back, not sideways. The toss waits until the server is within
  0.15 m of the spot (placed there after 2.5 s as last resort). Sideways-only separation deadlocked
  them mid-court for 2.3 s and served from the wrong side (QA1-21).

## 5. Presentation hooks

- **Signals, once per event**, carry everything HUD/audio need: `match_started`, `serve_toss(slot,
  apex_ms, window_ms)`, `ball_hit(slot, shot, power, grade, pos)`, `ball_bounced(pos, n)`,
  `ball_net_touch(pos)`, `call_made(kind, info)`, `point_ended(winner_side, reason, {game,set,match,pvp})`,
  `special_changed/ready/fired`, `match_ended(summary)`. Audio parsing banner text broke silently when
  the wording changed (QA1-20: no fanfare, silent PvP points). Test "every signal is hooked" and
  "fanfare once per match".
- **Point reasons from the child's perspective**: "MISS" + sad cue only when a child lost to an all-bot
  team; between humans announce "P2 POINT!" for the winner (QA1-18); bot misses are "WINNER!".
- **Telegraph**: landing ring in the receiver's slot color shrinks to the sweet spot and flashes
  only while a swing now would be in the window; trail color per shot type.
- **Juice**: hit-stop 60 ms (special 120 ms) during which the sweet spot moves with the freeze;
  trauma-based shake; HIT haptic intensity 0.4 + 0.6 × power, 60 ms.
- **Haptics go to the phone, not the slot**: phone player ids and game slots differ (2-vs-bot: phone
  P2 plays slot 3). Losing side's phones get TAP; meter full → CHARGE to that team's phones; special → HEAVY.
- **Restart**: after the match a 2 s lock, then only a phone that played (or the lowest connected id)
  can restart; the banner text must match the results screen and say only what works.

## 6. Testing (depth: [`references/testing-and-metrics.md`](references/testing-and-metrics.md))

- Pure logic unit tests (shot logic, ball physics, serve, line calls, score, meter, bot brain).
- **Flow tests on the real scene with a fake clock**: instantiate `main.tscn`, `set_process(false)`,
  step `_tick(now, 16 ms)`, seed the RNG, bot level `"wall"` for determinism, log every signal, swing
  with synthetic `SwingEvent`s at exact `host_time_ms`. Helpers: `_until_pending`, `_until_toss`,
  `_hit`, `_serve(id, offset)`, `_steps_until(cond)`. Fixture: [`templates/flow_test_base.gd`](templates/flow_test_base.gd).
- Expose duck-typed debug hooks on the game (`debug_pending_sweet_ms()`, `debug_receiver_id()`) so tests
  and autoplay harnesses don't reach into private state.
- **Statistical acceptance tests** with seeded RNGs: friendly bot win share 30–70 % over ≥ 40 points;
  partners' min distance ≥ 0.95 m over 6 points; 240 s of 2v2 with 0 off-spot serves and no stall > 0.3 s.
- **Mutation check every QA fix**: revert the fix locally, watch its test fail, restore.
- QA probes (debug scenes) log JSONL per frame (`racket↔ball distance at contact`, foot slip,
  clip names, signals) and accept `--mode --offset --spread --latency --miss --seed`; analysis scripts
  turn them into the numbers in the bug reports.

## 7. Pitfalls

The 23 QA findings with symptom → cause → fix → acceptance metric are in
[`references/pitfalls.md`](references/pitfalls.md). Read it before tuning anything: most "feel"
problems were measurable geometry or timing errors.

## 8. Acceptance metrics (what "done" meant)

| Metric | Target | Shipped |
| --- | --- | --- |
| Racket head ↔ ball at contact frame | ≤ 0.15 m (p90 ≤ 0.20) | near FH 0.15 / BH 0.07, far FH 0.17 / BH 0.09, bots 0.06–0.12 m |
| Swings anywhere in the window | ball leaves the racket | p90 ≤ 0.20 m at ±320 ms spread |
| Ball speed before a late (130 ms) on-time swing | ≥ 30 % of incoming | pass |
| Groundstrokes using the jump smash | 0 | 0 / ~600 |
| Planted-foot slide | ≤ ~7 % of run speed | 4–6 % (was 40–60 %) |
| Gliding (moving > 1 m/s without stepping) | 0 frames | 0 / 26k frames |
| Doubles partners min distance | ≥ 1.0 m, no stall > 0.3 s | pass over 240 s |
| Kid (±150 ms) vs friendly bot | ~45 % points | 1vbot 45 %, 2vbot 42 % (3 seeds each) |
| Rally length | ~12 s per point | ~12 s (was 1 point in 200 s) |
| Audio cues per event | exactly once | countdown "go" was doubled (QA1-14) |

## 9. Files in this skill and related skills

| Path | What |
| --- | --- |
| `references/swing-and-timing.md` | frames, detector, recenter, face angles, clock mapping, hit judging, aim, power, assists |
| `references/contact-and-flight.md` | closed-form ball, sweet spot, avatar contact API, plan execution, latency warp, serve, special |
| `references/rules-bots-doubles.md` | modes/slots, ITF calls, scoring, meter, bots, doubles, signals, haptic map |
| `references/testing-and-metrics.md` | fake clocks, flow fixture, tests per QA bug, mutation checks, probes, metrics |
| `references/pitfalls.md` | QA1/QA2 findings as symptom → cause → fix → acceptance |
| `references/other-sports.md` | badminton, table tennis, baseball, golf, bowling, boxing mappings and thresholds |
| `templates/swing_detector.gd`, `clock_mapper.gd` | platform-side motion core |
| `templates/shot_logic.gd`, `ball_physics.gd`, `tennis_score.gd`, `bot_brain.gd` | game-side pure logic |
| `templates/flow_test_base.gd` | fake-clock flow fixture + two example acceptance tests (uses the platform SDK's `PDPlayer` / `PDSwingEvent`; see its header to rename) |

Related: `godot-android-motion-platform` (sensors, transport, reconnect, device testing),
`shared-character-rig-pipeline` (contact frames, `contact_offset`, foot-slip-free run cycles),
`game-qa-agents` (probes and analysis), `procedural-game-audio` (signal-driven cues).
