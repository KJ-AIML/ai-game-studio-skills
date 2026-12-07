# Pitfalls: the QA findings, as rules

From `docs/qa/2026-12-07-qa1-gameplay.md` (QA1, 19 bugs + 4 found at re-test) and
`docs/qa/2026-12-07-qa2-stability.md` (QA2, gameplay-relevant items). Format: symptom → cause →
fix → acceptance. Severity as filed.

## Contact and timing

**QA1-01 (major) Racket never touches the ball.** Racket head 0.97 m from the ball near side, 1.29 m
far side at the contact frame (n ≈ 1000). Cause: constant `REACH = 0.75` while the models are drawn
1.2× / 1.5×; contact z clamped while the real sweet spot was further; far contact height not the
ball's. Fix: avatar API `contact_offset(world_side, smash)` + `contact_delay(...)` from the clips;
stand point = contact − offset; re-predict contact at racket-head height. Acceptance: median
0.07–0.17 m per side/stroke, bots 0.06–0.12 m, worst animal 0.21 m.

**QA1-02 (major) Early/late swings return the ball from mid-air 2–3.3 m away.** Cause: the strike
used the ball's position when the event arrived. Fix: decide at swing time, strike at the planned
contact from the racket head (early waits, late strikes at once). Acceptance: p90 ≤ 0.20 m over a
±320 ms spread.

**QA1-22 (minor, regression of the QA1-02 fix) Ball hovers before a late swing.** On real phones
(~130 ms event latency) the ball stood still median 150 ms in 78 % of returns. Fix: plan the meeting
point at the expected latency and **slow** the ball (×0.35 with an 80 ms ramp) instead of stopping.
Acceptance: slowest drawn speed ≥ 30 % of incoming. Lesson: test every timing fix with realistic
latency (`--latency=130`), not 0.

**QA1-05 (major) Full-power swing = jump smash at a low ball.** `play_swing` chose Serve_Jump when
power ≥ 0.97 (≈ 13 rad/s, kids reach it); contact 11 frames late, racket 2.3–2.8 m from the ball.
Fix: only a high ball (contact ≥ 1.55 m), serve or special uses the smash. Acceptance: 0 / ~600.

**QA1-17 (cosmetic) Special shot teleports the ball up to 1.8 m.** Forced origin height. Fix:
launch from the racket like every shot; ease onto the racket during the lead. Acceptance: racket↔ball
0.11–0.16 m; max drawn step 0.35 m/frame (= normal flight speed).

## Serve

**QA1-03 (major) Toss on the wrong side of the racket hand** (2–3 m away) — placed by deuce/ad court
side, not by hand. Fix: toss in front of the racket hand, peaking at the serve contact point.
Acceptance: 0.08–0.10 m near, 0.26–0.31 m far, both hands. (In-match median with ±120 ms random
timing stayed ~0.7 m: known open item, the toss doesn't follow a mistimed swing.)

**QA1-04 (minor) Bot serve without a toss**; ball appears at the top; racket arrives 170 ms after
the ball left. Fix: bots toss and swing at the apex through the same plan as humans.

**QA1-10 (minor) "NET" serve never reaches the net, and the receiver sprints to the net and back.**
Net-fault target was 1.2 m short on the server's half; receiver assignment ran for faults. Fix: aim
the net fault just past the net on a short flat flight without net-clearance search so it meets the
tape (emit `ball_net_touch`), stop it there; nobody runs for a known fault.

**QA1-19 (cosmetic) Singles receiver waits mid-baseline.** Fix: line up diagonally behind the target
box (x = ∓1.6 m).

## Movement and animation

**QA1-06 (major) Feet slide 40–60 % of run speed; crab runs 20° sideways.** Run clip rate ignored
display scale; the clip's real stride was shorter than declared; max body yaw 70°. Fix: playback
rate = ground speed / (planted-foot speed measured from each animal's clip × skeleton world scale);
IK-generated run cycles with constant stance-foot speed; side runs turn fully (125°). Acceptance:
4–6 % slip at 2–7.5 m/s, every animal, both sides.

**QA1-07 (major) Gliding during swings/emotes** (26 % of moving frames, 99 % when spamming swings):
the one-shot clip returned before locomotion while the position kept moving. Fix: legs on a separate
layer under upper-body swings/emotes; one-frame contact hold. Acceptance: 0 frames > 1 m/s without
stepping out of 26k.

## Doubles

**QA1-08 (major) Partners walk through each other** (0.01–0.16 m apart, 34 times in 27 points) when
swapping deuce/ad halves along the same z line. **QA1-21 (major, from the first fix)** sideways
min-separation made them **deadlock** mid-court (±0.5 m) for 2.3 s, running in place, then serve from
the wrong half with the toss 2–3.5 m from the racket (3–4 of ~35 serves). Fix: partner goes via the
net (4.5 m), crossing pairs pushed front/back, toss waits until the server is on the spot (2.5 s
fallback). Acceptance: 0 off-spot serves, no stall > 0.3 s in 240 s; min distance ≥ 1.0 m. Lesson:
a separation constraint needs a path, not just a push.

## Difficulty

**QA1-09 (major) Bots never miss a reachable ball.** One rally of 140–154 hits in 200 s; points only
from random bot errors; a kid with 15 % whiffs lost every match 0-2. Bot ran 6.5 m/s with 0.8 m
reach tolerance, so it reached everything. Fix: BotBrain miss/weak/normal from ball difficulty,
"friendly" default, reach tolerance 0.5 m. Acceptance: decent kid 42–45 %, rally ~12 s/point.

## HUD, audio, flow

**QA1-11 (minor)** All portraits red panda (only one file existed). **QA1-12 (minor)** "CAPYBARA"
clipped to "CAPYBA" in an 80 px label. **QA1-13 (minor)** End banner "P1 WIN! · swing to play again"
while swings were locked and the results screen took over; different words from results ("TEAM 1
WINS!"). **QA1-14 (minor)** Countdown "go" twice (two triggers). **QA1-15 (cosmetic)** Feedback text
and banners over players and badges. **QA1-16 (minor)** Team meter diagonal to its team panel.
**QA1-18 (cosmetic)** PvP announced "MISS" with the losing sound every point. **QA1-20 (major,
regression)** No match fanfare and silent PvP points: audio parsed banner strings that were reworded.
**QA1-23 (cosmetic)** "FINAL 0 - 2" for the winning far team. Rules: drive cues from signals; one
trigger per cue; text only promises what works; winner-first scores; measure text fits.

## From stability QA (gameplay-facing)

- **QA2-01** Controller sensors not resuming after screen-off/HOME: swings silently stop while
  buttons work. Gameplay can't fix it, but show "no motion data" on the HUD when a player's rate drops to 0.
- **QA2-03/04** Relaunch or Wi-Fi drop used to move a kid to another slot or lock them out: the game
  must treat `player_changed(connected)` as "same slot, bot covers meanwhile", never re-seat players.
- **QA2-10** All phones dropped → the match continued bot-only; kids returned to a changed score.
  Consider pausing when no human is connected.
- **QA2-05** Orphan `TextureRect` per HUD construction (member initializer only added when used): keep
  orphan count 0 so it stays a leak detector.
- **QA2-06** 170–285 ms hitch entering the match when the warmup hadn't finished: start pipeline
  prewarm at the first menu, check it's done.

## Process pitfalls

- Fixing one number broke another behavior three times (QA1-02 → QA1-22, QA1-08 → QA1-21, banner
  wording → QA1-20). Re-test the whole match, not just the bug.
- "Feels off" reports from the owner were each a measurable quantity; measure before tuning.
- Tests that encode old decisions (one unlocked animal) break on every owner pivot.
