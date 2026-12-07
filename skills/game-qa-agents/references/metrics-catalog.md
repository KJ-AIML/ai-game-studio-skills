# Gameplay & movement metrics catalog

Each metric: what it catches, how to compute it, a threshold, and PolyDock's before → after.
Thresholds are starting points for a readable kids' game on an 11" screen viewed from 1.5 m; tune
them to your game and write them in the brief before testing.

## Contact and hit integrity

### Tool ↔ target distance at the contact frame
- **Catches:** visual misses (racket/sword/foot passes the ball while gameplay registers a hit),
  wrong reach after scaling, wrong contact height per side.
- **Compute:** for each hit, find the first frame after the gameplay hit event where the hitter's
  clip time ≥ the clip's contact time (PolyDock `CONTACT_S` = 0.2 s Forehand/Backhand, 0.667 s
  Serve_Jump). Distance in 3D between the tool head and the drawn ball at that frame. Tool head =
  centre of the hoop/blade from the merged mesh AABB under the hand socket (cache in socket space),
  or an API on the avatar (`racket_head_world_pos()`); cross-check both (≤ 5 cm agreement).
- **Group by:** human/bot, near/far side, stroke type, character, handedness.
- **Threshold:** median ≤ 0.2 m, p90 ≤ 0.3 m (head radius on screen ~0.15–0.2 m, so > 0.3 m is a
  visible miss).
- **PolyDock:** QA1-01 near 0.97 m (p10–p90 0.73–2.36), far 1.29 m; re-test FH 0.15/0.17 m, BH
  0.07/0.09 m, bots 0.06–0.12 m. Serve contact 2.55 m → 0.08–0.10 m (perfect timing).

### Remote hits by timing bucket
- **Catches:** generous timing windows that return the ball from where it is when the input
  arrives (metres away from the body).
- **Compute:** at each hit event, distance ball ↔ hitter body; bucket by `dt_sweet` = input peak time
  − ideal time (−300…−201, −200…−101, −100…0, …, +200…+299 ms).
- **PolyDock:** QA1-02 3.30 m at −300 ms, 2.19 m at −200 ms, 2.09 m at +200 ms → fixed by planning
  the contact (all strokes off the racket head p90 ≤ 0.20 m).

### Contact latency / hover
- **Catches:** the fix side effect: ball waits mid-air for a late swing.
- **Compute:** frames where the drawn ball does not move before a hit, outside intentional hit-stop;
  run with latency 0 and realistic latency (phones ~100–150 ms).
- **PolyDock:** QA1-22 median hover 133 ms (max 250); at 130 ms latency 150 ms hover in 78 % of
  rallies → fixed by keeping the ball moving with expected latency accounted.

### Wrong animation for the situation
- **Catches:** power thresholds choosing a jump smash for a low ball; late contact frames.
- **Compute:** count hits by clip vs ball height at contact; contact-frame delay in frames after
  ball launch.
- **PolyDock:** QA1-05 90/600 groundstrokes used Serve_Jump (≥ 13 rad/s swing), contact 11 frames
  late → 0/600.

## Locomotion

### Foot slide (% of speed)
- **Compute:** at a fixed step (240 Hz) with manual animation advance, planted foot = lowest foot
  within 1.5 cm of its minimum height, planted in both consecutive frames; slide = horizontal speed
  of that foot; report as % of body speed, plus signed "along" component (> 0: stride too short,
  feet skate forward). Matrix: characters × in-game scale × fwd/side/back × walk/run/max speed.
  Idle must be 0.00 m/s.
- **Threshold:** ≤ ~8 % of speed; side-running yaw limits should not add a lateral crab slide.
- **PolyDock:** QA1-06 40–60 % (e.g. red panda +1.83 m/s along at 4 m/s), timescale 4.4 at 7.5 m/s
  (unreadable cycle) → 4–6 % after IK run cycles and run rate = ground speed / (planted-foot
  speed × skeleton world scale).

### Gliding in non-locomotion poses
- **Compute:** frames where body speed > 1 m/s and the locomotion layer is not stepping
  (`is_stepping()`), grouped by current clip.
- **PolyDock:** QA1-07 1,845 / 7,092 moving frames (26 %) in swing/emote clips; 99 % under swing
  spam → 0 / 6,744 (1v1), 0 / 10,107 (2v2) with layered legs under swings.

### Running in place / stuck
- **Compute:** windows ≥ 0.5 s where the run clip plays, target distance > 1 m, displacement ≈ 0.
- **PolyDock:** QA1-21 10 occurrences in 240 s (2vbot), serve from the wrong side 4/35.

## Positioning and collisions

### Teammate separation and pass-through
- **Compute:** per frame min horizontal distance between teammates; count distinct approaches
  below the body width (0.9 m); for scaled characters use scaled width (far side ×1.5 overlaps
  visually at 1.0 m).
- **PolyDock:** QA1-08 34 pass-throughs (0.01–0.16 m) in 27 points → min 0.99 m, but deadlock
  (QA1-21) until routing let partners go around each other.

### Pre-serve / formation positions
- **Compute:** server and receiver positions at serve time vs rules (deuce/ad side, diagonal).
- **PolyDock:** deuce/ad correct 163/163; singles receiver at x = 0 (QA1-19) → diagonal 41/41.

## Rules

### Calls vs geometry
- **Compute:** recompute every in/out/let/net from the logged bounce position, line geometry
  (ITF dimensions) and ball radius; compare with the game's call. Also check signals exist for the
  call (a NET fault must have a net-touch event).
- **PolyDock:** 100 % of ~500 bounces; QA1-10 "NET" serve never reached the net (no
  `ball_net_touch`).

### Scoring state machine
- Force states with flags (`--points=3,3 --games=5,5`) and verify 40-AD/DEUCE/GAME/SET, serve
  rotation (A1 B1 A2 B2), fault → second serve, double fault, auto-serve after 3 dropped tosses.

## Balance and difficulty

### Point win rate by skill vs bot level
- **Compute:** scripted player profiles: perfect (`--offset=0`), decent (±150 ms, 10 % miss),
  novice (±320 ms, 15 % miss); 3 seeds × 300 s per mode; points won by the human team, plus how
  points end (winner / opponent error / special). Also bots-only rally length.
- **Threshold (kids' game):** decent wins 30–70 % vs friendly bot; novice not zero; rallies end
  (PolyDock: ~12 s per point).
- **PolyDock:** QA1-09 one rally of 140–154 hits in 200 s, 0 winners in 5 × 240 s, novice lost
  0–2 every match → decent 42–45 %, perfect 89 %, novice 14–19 %.

## Feedback channels

### Sounds per gameplay event
- **Compute:** log every sound request (subclassed sound bank); for each gameplay event, count
  matching sound ids within ~120 ms. Also per-match counts for once-per-match cues (fanfare).
- **Threshold:** exactly one per event; once-per-match cues exactly once.
- **PolyDock:** hit/bounce 0 missing, 0 duplicate in 300+ events; QA1-14 `countdown_go` twice;
  QA1-20 `match_win` 0 times in 7 matches (regression) and PvP points silent.

### Haptic routing
- **Compute:** haptic requests by player id and pattern; flag any to non-acting or non-human ids.
- **PolyDock:** only the hitter's phone; HEAVY to the whole room at match end; special once.

### Text vs behaviour
- Every instruction on screen must be executable at that moment; wording consistent across screens
  (QA1-13: "P1 WIN! · swing to play again" while swings were ignored; results said "TEAM 1 WINS!").
- Labels fit (QA1-12 "CAPYBA"); per-character art is actually per character (QA1-11 every portrait
  was the red panda).

## Flow

- Cases: results → play again (double press safe), results → menu, drop on select (ready
  cancelled, start blocked), drop mid-match (bot stands in, slot returned on rejoin), spectator
  inputs ignored, rapid restart × 6 (no leaked match nodes).
- PolyDock `qa_flow.tscn --case=restart_race|results|join_leave|rapid`.
