# Adapting the tennis model to other motion sports

The reusable core is the same everywhere: **event detection from gyro peaks → host-time
timestamp → judge against a predicted moment → map timing/speed/orientation to outcome → plan the
animation so contact is visibly real**. What changes is the gesture, the "sweet spot" event, and
which degrees of freedom carry aim. Numbers below are starting points to measure, not PolyDock
results (only tennis was shipped).

## Mapping table

| Sport | Grip / gesture | Detect | "Sweet spot" | Aim from | Power from | Type from |
| --- | --- | --- | --- | --- | --- | --- |
| Tennis (shipped) | racket handle, horizontal swing | peak \|ω\|, yaw sign | ball apex after bounce at racket height | timing early/late | swing speed, ease-out | face roll/pitch + modifier |
| Badminton | handle, overhead + side swings | peak \|ω\| | shuttle reaching racket height (no bounce; fast drag decel) | timing + overhead vs side (pitch at peak) | speed | pitch at peak: clear (up) / smash (down) / drop (slow + modifier) |
| Table tennis | short wrist flicks | lower thresholds, shorter window (≤ 100 ms active) | ball after bounce on own side | timing | speed (small range) | roll for topspin/backspin |
| Baseball batting | two-hand bat, horizontal | peak \|ω\| about the bat's long axis | pitch arriving at the plate | timing → pull / centre / opposite field | speed | bat pitch at peak → grounder / line drive / fly |
| Golf | two hands, vertical arc, slow backswing | backswing (slow ω reversal) then downswing peak | no ball timing: the player sets the tempo | face yaw at peak (open/closed → slice/hook) | downswing peak speed; tempo ratio backswing:downswing ≈ 3:1 as accuracy bonus | club choice from a menu, not from motion |
| Bowling | underarm pendulum, release button | swing peak forward + **button release** (MODIFIER up) | release near the bottom of the arc | yaw rate at release → spin/curve; release timing → board | forward speed at release | — |
| Boxing / punching | jab / hook / uppercut | peak linear accel along device axes + ω pattern | opponent's open window | — | peak \|a\| | direction of peak accel (forward / sideways / up) |

## What stays identical

- Detector state machine, clock mapper, recenter, haptics, signals, fake-clock tests.
- Judge on the event's **peak host time**; keep the target pending for ~150 ms after its window.
- Auto-move (or auto-position) for kids; the child controls timing and strength only.
- Contact planning from the animation's contact frame and implement offset; acceptance ≤ 0.15 m.
- Bots tuned by measured win share for simulated player profiles (timing spread + whiff rate).
- Mirror controls for anyone facing the camera: player's right = screen's right.

## What changes, sport by sport

**No bounce (badminton, volleyball):** the sweet spot is when the object crosses a hit height on
its path; add aerodynamic drag in closed form (shuttle: exponential velocity decay with a terminal
velocity) or precompute the trajectory into a table you can query. Prediction must still be exact
for telegraph and auto-move.

**Self-timed (golf, bowling, darts):** there is no incoming ball, so timing judges **tempo** or
**release point** instead. Golf: detect backswing start (|ω| above a low threshold in the opposite
direction), top (ω sign change), downswing peak; tempo ratio and face angle at the peak give
accuracy. Bowling: hold MODIFIER during the swing, release = button-up event with its own timestamp;
judge the release against the pendulum's lowest point (gyro sign change in the swing axis).
Add the button's timestamp to the protocol (PolyDock's buttons are reliable edges without a phone
timestamp; for release timing send the phone `timestamp_ms` with the edge and map it through the
clock mapper).

**Two-handed grips (baseball, golf):** the phone's yaw axis changes (bat long axis); make
`yaw_axis` a per-game setting of the detector, and recenter in the address pose.

**Short gestures (table tennis, boxing):** lower `start_gyro`/`min_peak_gyro`, shorter
`max_active_ms` and `cooldown_ms`; test with synthetic pulses of the real duration (record a few
from the sandbox and replay them in tests).

**Throws (bowling, darts, frisbee):** never "throw the phone": always a button-release gesture with
the strap on; show the reminder at pairing.

## Starting thresholds to measure in a sandbox

| Gesture | start ω | min peak ω | active max | cooldown |
| --- | --- | --- | --- | --- |
| Tennis / badminton swing (shipped tennis) | 4 rad/s | 6 rad/s | 140 ms | 300 ms |
| Table-tennis flick | 3 | 5 | 100 ms | 200 ms |
| Bat swing (two hands) | 4 | 7 | 180 ms | 400 ms |
| Golf downswing | 2 (backswing) | 6 | 300 ms | 800 ms |
| Bowling pendulum | 2 | 4 | 600 ms | 1000 ms |

Record 20 real gestures per player type (small child, adult) in the sandbox, plot |ω|, set
thresholds between the jiggle cloud and the weakest real gesture, and keep the recordings as test
fixtures.
