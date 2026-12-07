# Ball flight, contact planning and the serve

Worked example: `logic/ball_physics.gd` (183 lines), `logic/serve_logic.gd`, `main.gd`
(`_assign_receiver`, `_make_plan`, `_tick_plan`, `_ball_ts`, `_real_until`, `_ball_visual_pos`,
`_tick_toss`), `scenes/avatar.gd` (`contact_offset`, `contact_delay`, `play_swing`,
`stand_point_for`, `expect_ball`). Court axes: x across (+x = right seen from the near side), y up,
z along the court, net at z = 0, near side +z, broadcast camera behind the near baseline.

## 1. Arcade ball you can predict

- Before the first bounce: gravity + `SPIN_DROP[shot]` (topspin +5 m/s² dives, slice −2.5 floats,
  flat/lob 0). After: plain gravity. No drag. Every flight is closed-form.
- Bounce: vertical restitution `{flat 0.72, topspin 0.80, slice 0.55, lob 0.70}`, horizontal speed kept
  `{0.80, 0.90, 0.65, 0.75}` (topspin kicks and skips, slice stays low and grips).
- `solve_launch(from, target, shot, flight_time)`: ballistic velocity that lands on the target
  after `flight_time`; if the ball's bottom at the net plane is below tape + `NET_CLEARANCE[shot]`
  (flat 0.25, topspin 0.55, slice 0.20, lob 2.5 m), lengthen the flight by 6 % and retry (≤ 40 times).
  Net height sags from 1.07 m at the posts to 0.914 m at the centre (lerp on |x|).
- Flight time and depth come from shot + power (`FLIGHT_TIME[shot] = (t@power0, t@power1)`, e.g.
  flat 1.35 → 0.85 s; `DEPTH` flat 7.0 → 10.3 m from the net).
- Simulate at 120 Hz substeps; detect net crossing below the tape (`ball_net_touch`) and bounces.
- `predict(contact_height)` returns `{land_time, land_pos, contact_time, contact_pos, apex_after_bounce}`;
  `pos_at(t)` gives the closed-form position for any time of a fresh flight.

Why closed form: auto-move, the landing ring, bot reach checks and contact planning all need
the future. A physics-engine ball with drag and collisions makes all of them approximate.

## 2. The sweet spot (contact time)

```text
contact_delay(vy_after_bounce, height):   # seconds after the bounce
    apex = r + vy²/2g
    if apex ≤ height: return vy/g                       # at the apex
    return (vy + sqrt(vy² − 2g(height − r))) / g        # descending through racket height
if delay > 0.65 s or contact z beyond baseline + 1.5 m:
    delay = max(rise_delay(vy, height), 0.12 s)         # take it on the rise
    clamp so the contact stays within baseline + 1.5 m
```

`height` is the **receiver's racket-head height at its contact frame** (from the rig), not a
constant: re-predict after choosing the receiver and stroke.

## 3. Contact planning from the avatar

The avatar exposes what gameplay needs, measured from the actual clips:

```gdscript
# world-space offset from avatar position to racket head at the clip's contact frame
func contact_offset(world_side: int, smash := false) -> Vector3
# seconds from play_swing() to the contact frame
func contact_delay(power := 0.5, smash := false, held := false) -> float
#   groundstroke: SWING_LEAD_S / (1 + 0.3·power), SWING_LEAD_S = 1/30 s (clip starts 1 frame before contact)
#   smash/serve:  0.16 s, same with or without the windup
func stand_point_for(contact, world_side) -> Vector3     # contact − offset; arms anticipation
func expect_ball(world_side, eta_s, contact)            # starts the windup so the loaded pose is held before contact
func play_swing(world_side, power, smash := false)
```

Contact frames come from the rig build (Tennis Brothers: forehand/backhand contact at frame 6 of
30 fps, loaded pose at frame 3; Serve_Jump contact at frame 20, loaded at 12). Racket head =
`Racket_Socket_R` bone × `(0, 0.28, 0)`. The offset includes display scale (near 1.2×, far 1.5×),
facing (far side rotated 180°) and mirroring.

Receiver assignment per flight (`_assign_receiver`):

1. Pick the receiving side's player whose **screen-x half** (zone) the contact falls in.
2. Set up on the avatar's forehand side unless the ball is clearly across the body (> 1.2 m the other way).
3. `off = contact_offset(setup_side)`; re-predict with `predict(off.y)`.
4. Human receiver: `hit_t = contact_time + SLOW_FACTOR × (EXPECTED_SWING_LATENCY 0.130 s + SWING_LEAD_S)`
   (see §4). Bot: `hit_t = contact_time`.
5. `hit_pos = pos_at(hit_t)`; `avatar.target = hit_pos − off` (flattened); `expect_ball(…)`.
6. Others on that side go home. If the serve in the air is a fault, nobody runs (QA1-10: the
   receiver used to sprint to the net for a ball that never crossed it).
7. Bot receiver: decide miss / weak / normal now (BotBrain) and plan.

Plan execution (`_tick_plan`, every tick):

```text
not played yet and real_time_until(hit_t) ≤ lead  → play_swing() (clip starts)
played and clip time ≥ lead and ball.time ≥ hit_t → launch from racket head (avatar.pos + offset)
bot: if the avatar isn't within 0.5 m of its stand point → it missed (reachability is real)
```

- **Early human swing** inside the window: decision (shot, lane, power, error) is made at swing
  time; the strike happens at `hit_t` from the racket head.
- **Late human swing**: `hit_t` already passed; the clip plays now and the ball, which slowed to a
  crawl near the racket (§4), launches one `lead` later from the racket head.
- The clip time is counted from the frame after `play_swing()` (AnimationPlayer processes before
  the game node), so contact lands on the intended frame.

## 4. Latency without hovering (QA1-22)

First fix for "ball returned from mid-air" made late swings freeze the ball at the contact point
until the event came. With real phones (~130 ms latency) the ball **stopped in mid-air** in 78 % of
returns (median 150 ms). Final design:

- Ball time scale `ts` = 1 until `SLOW_RAMP_S = 0.08` s (ball time) before contact, then eases
  linearly to `SLOW_FACTOR = 0.35`, stays there after contact. Only while a human receiver may
  still swing; bots get the real flight.
- The planned meeting point moves to where an on-time swing's event typically lands
  (`+ 0.35 × (0.130 + 1/30)` s of ball time), so the typical swing needs no waiting at all.
- `_real_until(target)` integrates the warp analytically (log form over the ramp) so sweet-spot
  wall-clock times, ring progress and clip start times stay exact.
- Acceptance test: on-time swing arriving 130 ms late → slowest drawn speed ≥ 30 % of incoming,
  hit within 0.15 m of the racket.

## 5. Drawing the ball onto the racket

```text
visual = (vis_from + (phys_now − phys_from)).lerp(racket_point, k)
k = 0 until the clip is playing, then anim_t / lead (0..1)
```

The drawn ball keeps moving along its path and is pulled linearly onto the racket head only during
the clip's lead (≤ 0.15 s), so it never stops and never teleports. On the launch frame draw it
exactly at the racket head once (`_launched_this_frame`). A shot's origin y is at least 0.35 m.
Special shot: launched from the racket like any other (it used to force `y ≥ 1.8` → a 0.4–1.4 m
one-frame jump, QA1-17).

## 6. Serve

Toss kinematics: launch speed `sqrt(2 g H)` for `TOSS_HEIGHT H = 1.4 m` → apex at 0.53 s; drop time 2×
apex. Drawn at 0.6 vertical scale, starting `H × 0.6` below the racket head's **serve contact point**
(so it peaks right there), horizontally at the racket hand. Bug QA1-03: the toss was placed by court
side (deuce/ad), 2–3 m from the racket of a far right-hander.

```text
SERVE_WAIT: server walks to (±1.4, baseline) [deuce = server's right on even points];
            toss starts only when within 0.15 m of the spot (or placed there after 2.5 s)
TOSS: ready pause 0.6 s → toss up → emit serve_toss(slot, apex_ms, window_ms) for humans
      human swing: dt = peak − apex; result:
        dt < −window → LONG (hit rising)   dt > window → NET (hit falling)
        power < 0.45 on a second serve → NET   else IN
      window = 260 ms (first serve × 1.6)
      target x moves from the T (0.5 m) to the wide corner (3.4 m) with timing; depth 5 m from the net
      NET fault: aimed 1.5 m past the net on a short (0.75 s) flight without net-clearance search →
                 really hits the tape, stops there, "NET" call (QA1-10: it used to bounce short on the server's side)
      bot: swings at apex ± 60 ms; fault chance 12 % first / 4 % second serve (LONG/WIDE/NET)
      no swing by drop time + 150 ms grace → re-toss; after 2 retries serve it IN for them (TAP haptic)
FAULT → "FAULT / Second serve", everyone walks home, 1.1 s pause; second fault → point
```

- The serve swing uses the jump smash clip; if the server was wound up (swing ≥ apex − 50 ms) the
  smash starts from the loaded pose, else from the crouch; both reach contact in 0.16 s.
- Bot serves toss too (QA1-04: the ball used to appear at the top and the racket arrived 170 ms later).
- Server's phone drops during the toss → the stand-in bot serves at once.
- Singles receiver lines up diagonally behind the target box (x = ∓1.6 m), not mid-baseline (QA1-19).

## 7. Special shot

Team meter full + MODIFIER held during an in-window swing → plan a special: flat, 0.62 s flight, 10.4 m
deep, gold trail, 120 ms hit-stop, shake, HEAVY haptic to the team's phones. The receiver's window
× 0.7; a bot returns it 35 % of the time. Timing is still judged normally (it only happens on a
hit), so a special can't be "spammed" into a miss-free point.
