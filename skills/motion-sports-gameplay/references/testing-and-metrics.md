# Testing motion gameplay headless: fake clocks, flow tests, probes, mutation checks

Worked example: `app/tests/run_tests.gd` (runner), `app/tests/core/motion/test_swing_detector.gd`,
`app/cartridges/tennis_brothers/tests/` (`match_test_base.gd` fixture, `test_match_flow.gd` 436
lines, `test_match_rules.gd` 635 lines, `test_shot_logic.gd`, `test_ball_physics.gd`,
`test_serve_logic.gd`, `test_line_calls.gd`, `test_match_score.gd`, `test_bot_brain.gd`,
`test_special_meter.gd`, `test_audio.gd`), QA probes under `app/debug/qa/`.

## 1. Make time an argument

- Every time-dependent function takes `now_ms` (default `Time.get_ticks_msec()`): detector `feed(t_ms, …)`,
  clock mapper `observe(ts, arrival)`, device `drain_samples(now_ms)`, session `poll(now_ms)`.
- The game's frame is `_tick(now_ms, delta)`; `_process(delta)` only calls `_tick(Time.get_ticks_msec(), delta)`.
- Tests call `cart.set_process(false)` and step `_tick(now += 16, 0.016)`.
- The game stores `_now_ms` from the tick and uses it everywhere (hit-stop, sweet spot), never
  `Time.get_ticks_msec()` directly.
- RNG is a member (`_rng`) the test seeds; difficulty knobs are members (`bot_level`,
  `bot_fault_chance`, `bot_error_chance`) the test sets.

## 2. Layers of tests

| Layer | Example | Speed |
| --- | --- | --- |
| Pure functions | power curve monotonic and floored; aim lane per grade/side/hand; line calls on the line ± radius; score deuce/advantage/sets; serve result per dt/power/serve number; bot miss chance per level | ms |
| Synthetic signals | bell-shaped 100 Hz swings into the detector; jiggles; follow-through within cooldown | ms |
| Ball physics | `solve_launch` clears the net per shot; `predict()` equals stepping the sim; contact on rise when deep | ms |
| Flow on the real scene | serve → return → rally → point → game → match end, per mode | ~1 s each |
| Statistical | win rate vs friendly bot; out-rate equal near/far for equal relative timing; partners never overlap over N points | seconds |
| Signal contracts | every match signal hooked by audio; fanfare once per match; countdown once | ms |

## 3. Flow fixture (see `../templates/flow_test_base.gd`)

```gdscript
func _start(mode):           # real main.tscn, seeded RNG, bot_level "wall", faults/errors off, log signals
func _step():                now += 16; cart._tick(now, 0.016)
func _swing(id, peak_ms, yaw := 11.0, modifier := false, settle := true)
                             # synthetic PDSwingEvent; settle steps until the planned hit launched
func _until_pending(id := 0) -> int   # steps until human id has a ball pending; serves tosses on the apex
func _until_ball(id) -> int           # … without serving anyone's toss
func _until_toss(id) -> int           # returns the apex ms
func _hit(id)                         # waits for the ball, swings exactly on the sweet spot
func _serve(id, offset_ms)            # swings offset from the toss apex
func _steps_until(cond: Callable, max_steps := 1500) -> bool
func _force_shot(hitter, lane)        # re-aims the flight in progress (deterministic zone tests)
```

Game-side debug hooks (duck-typed, used by tests and autoplay harnesses):
`debug_pending_sweet_ms()` (−1 when no human hit is pending; the toss apex during a human toss) and
`debug_receiver_id()` (phone id expected to swing next, 0 if none). Keep them tiny and public.

GDScript note: lambdas capture locals by value, so counters in signal handlers must live in a
Dictionary or Array (`var st := {"serves": 0}` … `st.serves += 1`; `var won := [0, 0]`).

## 4. Tests worth copying (names say the rule)

Flow: `late_arriving_in_window_swing_still_hits` (peak at window end − 40 ms, event +120 ms → rally 2,
no point yet), `no_swing_loses_the_point`, `swing_before_the_bounce_is_too_early`,
`far_human_gets_the_wider_window`, `dropped_far_player_is_covered_by_a_bot`,
`receivers_follow_screen_x_zones`, `phone_mapped_to_another_slot`, `haptics_target_the_phone_not_the_slot`,
`phone_reconnect_retakes_its_slot`, `far_right_hander_forehand_mirror`, `far_aim_is_in_screen_terms`,
`serve_rotation_and_server_position`, `only_players_or_leader_restart`, `pd_start_before_ready_is_deferred`.

Rules: `serve_fault_then_in_then_out`, `double_fault_gives_the_point`, `weak_second_serve_is_a_net_fault`,
`dropped_toss_is_retossed_then_served_for_them`, `practice_swing_before_toss_arriving_late_is_not_a_serve`,
`net_fault_stops_the_ball_and_no_bounce_after_the_call`, `meter_fills_buzzes_and_special_fires_with_modifier`,
`bot_partner_never_spends_a_humans_special`, `all_bot_team_gets_no_winner_bonus_from_a_child_miss`,
`special_window_is_tighter`, `special_ring_flashes_only_in_window`,
`out_rate_equal_on_both_sides_for_equal_relative_timing`, `server_drop_during_toss_serves_at_once`.

One acceptance test per QA bug, named after it:
- `qa1_01_launch_from_the_racket_head_and_stand_point`: avatar target + contact offset = hit point (1 mm);
  ball leaves ≤ 0.15 m from it.
- `qa1_02_early_swing_waits_for_the_contact_point` (peak 200 ms early: not struck yet; struck at
  ≥ sweet − 1 frame, ≤ 0.15 m) and `qa1_02_late_swing_hits_from_the_racket` (peak +200 ms, event +120 ms).
- `qa1_22_ball_never_hovers_with_phone_latency`: on-time swing delivered 130 ms late; slowest drawn
  speed ≥ 30 % of incoming; hit ≤ 0.15 m.
- `qa1_21_doubles_serve_no_stall_server_on_spot`: 240 s of 2v2, every 6th ball missed so points end;
  ≥ 10 serves, 0 off-spot, longest "running in place" ≤ 0.3 s (wants > 0.3 m, moves < 0.5 m/s).
- `qa1_08_partners_never_overlap`: ≥ 6 points, min distance ≥ 0.95 m.
- `qa1_09_friendly_bot_loses_about_half_to_good_timing`: ≥ 40 points, share in [0.3, 0.7].
- `qa1_03_toss_goes_up_in_front_of_the_racket` (both sides, both hands), `qa1_04_bot_serve_tosses`,
  `qa1_05_full_power_groundstroke_is_not_a_smash`, `qa1_10_receiver_stays_on_a_fault_serve`,
  `qa1_13_end_banner_matches_results_screen`, `qa1_17_special_ball_moves_smoothly_onto_the_racket`,
  `qa1_18_pvp_point_is_announced_for_the_winner`, `qa1_19_singles_receiver_lines_up_diagonally`.

Write tests against **semantics**, not today's ids: roster unlocks broke 4–6 select/flow tests that
hard-coded "only red panda". Use "the unlocked set".

## 5. Mutation checks

For each fix: revert it locally (or flip the constant), run its test, confirm it fails with a
readable message containing the measured number, restore. Record "mutation: fails at 0.94 m" in the
commit or QA note. This is what made QA acceptance tests trustworthy when agents fixed bugs in
parallel.

## 6. QA probes (debug scenes, throwaway but invaluable)

`qa_probe.tscn` runs a real match with autoplay and flags:

| Flag | Meaning |
| --- | --- |
| `--mode=1v1|2v2|…` | mode |
| `--offset=0` | swing exactly on the sweet spot |
| `--spread=320` | uniform random timing error ± ms |
| `--latency=130` | event arrives this long after the peak |
| `--miss=0.15` | probability of not swinging |
| `--power=10`, `--fault=0.3`, `--special=near`, `--lefty=1,2`, `--animals=1:otter,…`, `--seed=` | |
| `--dur=240 --log=x.jsonl` | per-frame JSONL: ball (physics and drawn), racket head, avatar positions, clip, signals |
| `--cap-dir --cap-from --cap-to --cap-every --closeup --cam-x/y/z` | image captures for reports |

Python analysis over the JSONL produced every number in the QA reports: racket↔ball at the contact
frame (median, p10–p90 per side/hand/animal), ball distance from body vs `dt_sweet` buckets, planted-
foot speed along/lateral to the run, frames moving > 1 m/s without stepping, partner distance, stalls,
serve positions, signal counts, frames where the drawn ball doesn't move before a hit.
A separate `avatar_slide.tscn` measures foot slip per animal and scale; `qa_flow.tscn --case=` drives
menus (join/leave, restart race, results).

## 7. Metrics that replaced opinions

| Feeling | Metric |
| --- | --- |
| "the racket doesn't touch the ball" | racket-head↔ball distance at the contact frame |
| "ball returns from nowhere" | ball↔body distance at strike vs timing bucket |
| "it floats / freezes" | min drawn ball speed before a hit / incoming speed |
| "skating" | planted-foot speed as % of run speed; frames moving without stepping |
| "bots are impossible" | point win share for simulated kid profiles; points per minute |
| "partners glitch" | min partner distance; longest stall; off-spot serves |
| "sound is missing" | cue count per event type per match |
| "it stutters" | frame p95 / worst, pipeline compiles during play |

## 8. Process notes

- Commit/test discipline with several agents (rerun before committing, stale green runs):
  `ai-game-studio-workflow` §9. QA method: `game-qa-agents`.
- Independent QA (an agent or person who didn't write the code) with repro commands, expected vs
  actual, numbers, evidence images, owner per bug; then a re-test round with fixed / partial / new.
  Re-tests found 4 new bugs created by fixes (QA1-20…23): always re-test.
