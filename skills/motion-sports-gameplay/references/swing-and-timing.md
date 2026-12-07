# Swing detection, clocks and timing judgment

Worked example: `app/core/motion/core_swing_detector.gd` (96 lines), `core_clock_mapper.gd`,
`core_calibrator.gd`, `core_low_pass.gd`, `core_motion_tracker.gd`, `core_axes.gd`;
game side `app/cartridges/tennis_brothers/logic/shot_logic.gd` and `main.gd::_pd_swing`.

## 1. Sensors and frames

- Phone streams at 100 Hz: GAME_ROTATION_VECTOR quaternion, LINEAR_ACCELERATION (gravity removed),
  GYROSCOPE, plus buttons (a MODIFIER held during the swing) and a timestamp in the phone clock.
- Android frames: world z-up; device x right, y top of the phone, z out of the screen. Godot:
  y-up, −z forward. Map `(x, y, z) → (x, z, −y)`; quaternions by their vector part. With this
  mapping a phone held screen-up pointing at the TV (after recenter) has its top along Godot −z.
- Grip: "like a racket handle" — screen up, top of the phone towards the screen. Then a
  horizontal swing is rotation about **device z**: `yaw_axis = (0, 0, 1)`, and `sign(ω·z)` is
  the swing direction (positive = forehand for a right-hander in PolyDock's convention). Validate
  the sign on a real phone in the sandbox and write it in the detector's doc comment.
- Remind players to use the wrist strap (onboarding screen).

## 2. Why not position

Double-integrating linear acceleration accumulates bias quadratically: tens of centimetres per
second on phone IMUs. Even ZUPT-style resets need foot contact or rest periods a swing doesn't
have. Everything a racket game needs is available without position:

| Need | Signal |
| --- | --- |
| A swing happened, when | peak of \|ω\| (fast, clean, 100 Hz) |
| Strength | peak \|ω\| and \|a_lin\| |
| Direction (forehand/backhand) | sign of the yaw component of ω |
| Racket face (topspin/slice/lob) | recentered quaternion at the peak |
| Aim | **timing** vs the ball's sweet spot |

## 3. Detector state machine (shipped)

```gdscript
var start_gyro := 4.0        # rad/s   enter ACTIVE
var start_accel := 10.0      # m/s²    … or on acceleration
var min_peak_gyro := 6.0     # rad/s   weaker swings ignored …
var min_peak_accel := 14.0   # m/s²    … unless acceleration is strong
var release_ratio := 0.7     # fire when |ω| < 0.7 × peak
var min_active_ms := 30
var max_active_ms := 140
var cooldown_ms := 300       # from the PEAK, swallows the follow-through and pull-back
```

- Event time = **time of the peak**, not of the release; `duration_ms = peak − start`.
- A jiggle (crossed the start threshold, failed the peak test) returns to IDLE **without** cooldown,
  so a real swing right after isn't eaten.
- Modifier: OR of the button over the active phase (kids press late).
- Tune live in a sandbox with sliders and a scrolling |ω| graph; write the accepted values back as
  defaults. Synthetic tests: bell-shaped `sin(πx)` pulses at 100 Hz (16 frames ≈ 150 ms) on an axis.
  Cases: single swing fires once with peak time mid-pulse; backhand negative yaw and
  `swing_side()` inverted for left-handers; jiggle (5 rad/s, 8 m/s²) ignored and no cooldown;
  pull-back 160 ms later ignored; second swing after cooldown fires; modifier during swing captured.

Release latency: the event exists only after |ω| falls below 70 % of the peak (≤ 140 ms after start),
then Wi-Fi adds a few ms to tens of ms. Measured on devices: the game sees swing events
**~100–150 ms after the peak**. Everything in §6 exists because of this.

## 4. Recenter and face angles

```gdscript
func recenter(q_curr): _ref_inv = q_curr.normalized().inverse()
func relative(q_curr): return (_ref_inv * q_curr.normalized()).normalized()
```

Face angles for the shot type (Godot axes, degrees): `e = to_godot(q_rel).get_euler()`;
`roll = rad_to_deg(e.z)`, `pitch = rad_to_deg(e.x)`. Mirror roll by `sign(yaw_rate)` (the
physical swing direction), **not** by forehand/backhand, so the same face rotation relative to the
hit direction means the same shot for both hands and both court sides. Thresholds (±25° roll,
35° pitch) were set in code and marked "validate on real phones": do that in the sandbox log before
shipping. A modifier held with no strong tilt = an accessible lob for small kids.

Proposed SDK improvement (not done in PolyDock): ship `face_angles_deg()` on the swing event so
every game stops re-deriving axes.

## 5. Clock mapping

```text
observe(ts_phone, arrival_host):   ts = unwrap_u32(ts_phone)
                                   push (arrival_host, arrival_host − ts); drop entries older than 3 s
offset = min(offsets in window)    to_host(ts) = unwrap(ts) + offset
```

- The minimum is the packet that suffered the least queueing: offset ≈ clock difference + minimum
  one-way latency. Using it, swing time stamps don't wobble with Wi-Fi jitter. RTT/2 assumes a
  symmetric path and inherits the jitter.
- 3 s window adapts to phone clock drift and Wi-Fi changes without following momentary spikes.
- **64-bit**: store in `PackedInt64Array`. A `Vector2i(arrival, offset)` (32-bit) overflowed on real
  device clocks.
- u32 unwrap: if a new ts is smaller than the last by more than 2³¹, add 2³² to the base; `to_host`
  must *peek* the unwrap without mutating state.
- Reset on reconnect (new session, new seq).

The host also needs a **display latency** term: what players see is late by the tablet's display
pipeline. PolyDock left `DISPLAY_LATENCY_MS = 0` with a TODO to measure (expected 40–80 ms); measure
it (high-speed phone video of a flash + haptic) and shift human sweet spots later by it.

## 6. Judging a hit

```gdscript
func _pd_swing(e):
    var dt_ms := e.host_time_ms - _sweet_ms                 # peak time, host clock
    var w := _window_scale(slot) * (SPECIAL_WINDOW_SCALE if special_flight else 1.0)
    if dt_ms < -HIT_WINDOW_EARLY_MS * w or e.host_time_ms < _land_ms:
        play_swing(); feedback("TOO EARLY"); return           # whiff, ball not yet bounced
    if not in_window(dt_ms, w):
        play_swing(); return                                  # too late: the tick will call the miss
    … decide shot now, plan contact (contact-and-flight.md)

func _check_receiver(now):   # every tick
    if human and dt_now > HIT_WINDOW_LATE_MS * w + ARRIVAL_GRACE_MS:
        point_over(…)                                         # miss only after the grace
```

- Window: −260 / +240 ms; PERFECT ±70 ms; ARRIVAL_GRACE 150 ms. A late-in-window swing whose event
  arrives 120 ms later still hits (test `late_arriving_in_window_swing_still_hits`).
- Recompute `_sweet_ms` every tick in wall-clock ms (the ball may be slowed/hit-stopped, so the
  sweet spot moves; during hit-stop add the remaining freeze).
- Swings outside a pending hit still animate the avatar (feedback that the phone works).
- Serve: same idea against the toss apex. A swing whose **peak** is before the toss left the hand is a
  practice swing even if the event arrives after (test).
- After the game is over, swings are ignored for a lock period (2 s), then restart only for players.

## 7. Timing → aim, swing speed → power

```gdscript
static func timing_grade(dt):  EARLY if dt < -70; LATE if dt > 70; else PERFECT
static func aim_lane(dt, contact_side):  EARLY → -contact_side (cross-court); LATE → +contact_side; else 0
static func power_from_swing(peak_gyro, yaw_rate):
    var x := clamp(inverse_lerp(6.0, 15.0, max(peak_gyro.length(), abs(yaw_rate))), 0, 1)
    return lerp(0.35, 1.0, 1.0 - (1.0 - x) * (1.0 - x))     # floor: any detected swing returns the ball
```

- `contact_side` = the screen-x side of the body where the ball is struck (+1 right): `swing_side`
  for right-handers, `−swing_side` for left-handers, the same formula on both court sides (mirror).
- Kids never need a full-arm swing: half speed ≈ 75 % power. Over-power (> 0.8) is what makes balls
  sail long, so the strong child learns control and the small one isn't punished.
- Error model (`shot_error(dt, power, assist, window_scale)`): `dt /= window_scale`;
  `long = max(0, power − 0.8) × 9 m + max(0, dt − 120 ms) × 0.025 m/ms`;
  `wide = max(0, |dt| − 170 ms) × 0.03 m/ms`; both × (1 − LAND_IN_ASSIST 0.55). Apply long along z away
  from the net, wide outward on the target's side (or the lane's side when aimed centrally).

## 8. Per-player assists (configurable, default on)

| Assist | Value | Where |
| --- | --- | --- |
| Auto-move | on (players only swing) | avatar runs at 7.5 m/s, accel 30 m/s² |
| Far-side window | × 1.25 | `_window_scale(slot)` |
| Land-in assist | 0.55 (0 raw … 1 never out) | `shot_error` |
| First-serve assist | window × 1.6, no "too weak" | serve logic |
| Dropped toss | re-toss; after 2, served in for them | serve flow |
| Power floor | 0.35 | power curve |
| Visual ball | drawn 3.4× real size | ball view |

Design for "the younger sibling gets a wider sweet spot": keep the window scale per slot so it can
be set per player later.
