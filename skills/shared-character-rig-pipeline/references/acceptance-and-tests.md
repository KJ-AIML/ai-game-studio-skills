# Acceptance metrics and test patterns

## Gates

| Stage | Gate | Tool |
|---|---|---|
| Blender build | 31 bones / 29 deform, 0 unweighted, ≤ 4 influences, sum dev 0, rest 0°, body ≤ 10k tris, face decal ≤ ~800, stance ankle z constant, no-slide speed > 0, contact frames inside clips, bx_audit game gate | `scripts/check_rig_report.py out/<id>_report.json` (all four PolyDock reports pass) |
| Visual | Placement sheet, poses A/B/swing sheets show no candy-wrapper twist, ears and face stable, racket in hand, feet on the ground | `out/<id>_*.png` (look) |
| Godot unit | clips present, loops, contact within clip, contact reached in time from idle / windup / unwound smash, expression cells, tint, fallback, lefty mirror, display scale, run rate ∝ 1/scale, contact head ≤ 0.15 m | `scripts/godot/test_avatar_reference.gd` (read-only reference) |
| Godot probe | planted-foot slip ≤ 10 % of ground speed for every animal × near/far × scale × fwd/side/back × 2/4/7.5 m/s | `game-qa-agents/scripts/godot/foot_slide.gd` (set it to test both sides: near and far/mirrored) |
| Match QA | racket head ↔ ball at the contact frame (median ≤ 0.15 m, p90 ≤ 0.20), gliding frames = 0, no smash on low balls | QA probe logging per frame (see the `game-qa-agents` skill if present) |

## Foot slip measurement (probe pattern)

Fixed 240 Hz step, `AnimationPlayer.callback_mode_process = MANUAL`, avatar runs at constant speed
toward a far target; each step read `Foot_L/R` world positions; planted = the lower foot within
1.5 cm of its minimum; slip = planted foot world speed. Print one line per case:
```
SLIDE arctic_fox far scale=1.5 fwd speed=7.5 planted=269 slide=0.31 m/s (4% of speed) along=+0.10 lateral=+0.00 timescale=2.79 yaw=0deg
```
PolyDock: before 40–68 % (feet slid forward 10–18 cm per step, time scale capped at 4.4, side runs
crabbed 20°); after **4–6 %** for all four animals (`docs/qa/captures/qa1_foot_slide_after_fix.txt`).

## Contact distance (QA definition)

"Contact frame" = first frame after `ball_hit` at which the hitter's clip time ≥ `CONTACT_S`; measure
3D distance racket head ↔ drawn ball there. The racket head radius on screen is ~0.15–0.2 m, so
> 0.3 m reads as a visible miss. PolyDock: median 0.94–1.29 m before (fixed reach, model scaled 1.2/1.5,
ball launched from a guessed point) → near FH 0.15 / BH 0.07, far 0.17 / 0.09, bots 0.06–0.12 m after
(`contact_offset` + launching from `racket_head_world_pos`); serve/special 0.54 → 0.12 m median after
the contact hold + deterministic smash rush.

## Unit-test patterns (GDScript, deterministic)

- Drive time by hand: `av.tick(DT); av._anim.advance(DT)` at 60 Hz, track the furthest playhead.
- **Timing**: after `play_swing`, step `SWING_LEAD_S + 0.03` and assert the playhead passed
  `CONTACT_S`; same from mid-windup and for an unwound smash (`SMASH_RUSH_S + 0.04`), and assert
  speed returns below 2× after contact.
- **Constants mirror the rig**: `CONTACT_S[Forehand] == 6/30`, `Serve_Jump == 20/30`,
  `LOADED_S < CONTACT_S < clip length`.
- **Contact geometry**: `stand + contact_offset(side)` equals the contact x; after a swing the real
  `racket_head_world_pos()` is within 0.15 m of `stand + off` in XZ.
- **Scale invariance**: `_run_rate(4.0)` at display scale 1.0 vs 1.5 → ratio 1.5; measured stride in a
  sane range (0.3–3.0).
- **Expressions**: `uv_offset` equals `(i & 3, i >> 2) × 0.25` for Determined (0.75, 0), Happy
  (0.5, 0), Surprised (0, 0.25); Surprised wears off; Blink fires on its timer.
- **Tint**: `use_tint_mask` true for meshes with a colour array; `set_color` updates tint, ring and
  badge.
- **Fallback**: unknown id → capsule and swings don't crash; empty id → default animal.
- **Handedness**: lefty → negative x scale, ball on the right = backhand.
- **Regression for QA bugs**: hard swing at a low ball stays a groundstroke; high ball = smash.
- Write roster tests against "the unlocked set", not hard-coded ids: unlocking animals broke 4–6
  select/flow tests in PolyDock.
- Mutation check: temporarily revert the fix and confirm the test fails before trusting it.
