# Stability, performance and network QA

## 1. Desktop soak (memory, leaks, hitches, stuck states)

Protocol (`scripts/godot/soak_loop.gd`):
1. Drive the real front end through every screen and mode in a loop for 10–30 minutes. Alternate
   PLAY AGAIN and MENU. With `--drop`, disconnect/rejoin a player on the select screen and mid-match.
2. Sample every 5 s and **3 frames after every return to the menu** (after `queue_free` settled):
   FPS, frame p95/worst, hitches > 50 ms, static memory, video memory, objects, nodes, resources,
   orphan nodes, draw calls. Write CSV.
3. Watchdog: same screen for 6 minutes = STUCK (push_error).
4. Run at least two configurations (desktop tier and the device's quality tier).

Interpretation:
| Pattern | Meaning |
| --- | --- |
| Rises on first load of each mode/character, then flat | caches (OK) |
| Grows by a constant per cycle (orphans +2/match, objects +8–16) | leak: `Node.print_orphan_nodes()` names the type; isolate with `orphan_repro.gd` |
| Hitch at the same transition every time (7/7) | real: preload/prewarm (PolyDock kick-off 316 → 45 ms by preloading during mode select) |
| ~1 s stalls on every screen, FPS flipping 60/145 | host display switching refresh rate: environment, not a bug |
| Absurd memory values (1.7e13 MB) | monitor underflow (`RENDER_TEXTURE_MEM_USED` on Metal): use `RENDER_VIDEO_MEM_USED` |

PolyDock QA2 table (memory at menu returns) is a good report format: run, cycle, t, static MB,
video MB, objects, resources, orphans.

## 2. Flow edge cases

Script them (`flow_edges.tscn` in PolyDock): drop on results then the other player presses PLAY
AGAIN; drop during the start tween; invalid player ids (0, 5, 99, −1) sending every input type on
every screen; every controller drops mid-match then returns; match end → menu → quick match with
fewer players. Expected: no crash, bots stand in, slots return correctly, mode auto-adjusts.

## 3. Network stress over loopback

Harness (`scripts/godot/net_stress.gd`): host + simulated clients in one process, each polled per
frame. Failure simulation:

| Real-world event | Simulation |
| --- | --- |
| App closes normally | `client.close()` |
| Wi-Fi lost, app frozen/killed | stop polling the client (no FIN) |
| Host tablet backgrounded/frozen | stop polling the host |
| App crash + relaunch | silent drop + new client with the same device id |
| Join/Back spam | connect then close next frame, before WELCOME |
| Flaky Wi-Fi | `LossyProxy` loss 10/30/50 % with jitter 20–80/30–150/50–250 ms |
| Router reboot | proxy blackout for N seconds, all clients |
| Hostile/garbage input | random payloads, oversized ids, NaN sensor values, emoji names (311 cases in QA2 C5) |

Scenario list (PolyDock C1–C10, I1): capacity + reject reason; graceful leave latency; silent drop
detection time (host side and client side); same-device rejoin (slot retention, ghost eviction);
connect/close churn ×50; handshake aborts; malformed payloads; loss/jitter (join time, reliable
ordering, stream rate, RTT); host stop/start state reset; full room + aborts + restart; blackout
with all clients auto-reconnecting; integration with the real host harness and 4 clients streaming
sensors at 100 Hz, swings synthesized from gyro curves through the real detector.

Report measured times: PolyDock before → after: silent drop 9.1 s → ~5 s; client notices host
gone 6.4–9.2 s → 3.2–4.6 s; join after 5 aborts 31.6 s → ~20 ms; restarted phone: new slot / "room
full" 6–10 s → same slot in ~20 ms with 0 rejects. A raw-ENet baseline of this harness reproduces
both the ~9.5 s silent-drop detection and the aborted-handshake slot exhaustion.

Acceptance after fixes should be honest about physics: at 50 % loss + 250 ms jitter a reliable
channel stalls ~6 s; with 3–5 s timeouts the client may drop and auto-reconnect. Write the new
criterion explicitly (buttons that arrive are in order and complete, except across a link drop).

## 4. Device soak

`scripts/godot/device_soak.gd` in the app + `scripts/adb_device_soak.sh` on the host:
- Build and install the debug build; **check the foreground app first**; clear logcat; launch the
  soak scene with `--esa command_line_params` (or a debug boot button).
- 10 minutes of real gameplay with bots after the shipping warmup; SOAK line per 30 s: FPS, frame
  avg/p95/worst, hitches, GPU avg/p95 (`viewport_get_measured_render_time_gpu`), 3D render scale
  (adaptive), memory, objects, orphans, draw calls.
- Host samples every 30 s: `dumpsys thermalservice` status, `dumpsys battery` level/temperature,
  `scaling_cur_freq` per CPU, `dumpsys meminfo <pkg>` PSS; then grep logcat for SOAK lines,
  `AndroidRuntime|FATAL|ANR in|SCRIPT ERROR`.
- Look for: GPU p95 creeping up (thermal throttling), adaptive scale dropping over time, battery
  temperature trend, PSS growth.
- PolyDock reference: Adreno 732 tablet ≈ 58–60 FPS, GPU ≈ 12.5 ms at 0.67 render scale for a full
  2v2 scene (target ≤ 9 ms still open).

## 5. Lifecycle on device

First thing to check on a phone-as-controller or any mobile game:
1. Join, `adb shell input keyevent POWER` twice (screen off/on) → input/sensor stream rate back to
   nominal? (PolyDock QA2-01: plugin stopped sensors in `onMainPause` and never restarted them.)
2. `input keyevent HOME`, then relaunch with `am start` on host and client.
3. Rotation (`settings put system user_rotation <n>`), incoming call, Wi-Fi toggle.
4. App killed from recents, relaunched: same slot within seconds.
5. Keep-screen-on actually holding during play.

If devices are unreachable, read the lifecycle code paths (grep for pause/resume handlers and
every start/stop call site), file as "static, needs device confirmation", and list the commands.

## 6. Unreachable devices

Wireless debugging turns off when the screen locks on many vendors; mDNS may still advertise a
dead port. Check for a few minutes, then stop: write "Not tested (blocked: no adb)" with the exact
commands to run, and tell the coordinator what to ask the owner (enable Wireless debugging, keep
the screen on). Do not port-scan networks or pair unknown devices.
