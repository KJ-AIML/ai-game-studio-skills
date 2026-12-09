---
name: godot-android-motion-platform
description: "Use when building or debugging a 'big screen host + phones as motion controllers' platform in Godot 4.x on Android: Android toolchain and export setup (templates, JDK 17, SDK, Gradle, keystore, AAB), a Kotlin Godot Android plugin v2 for 100 Hz sensors and haptics, LAN room discovery phones cannot see, ENet sessions (timeouts, ghost peers, 'room full', auto-reconnect), a binary sensor protocol, the core / SDK / game-cartridge split, testing on real devices over Wi-Fi ADB, on-device benchmarks, and Godot 4.7 traps (enum named Button, lambda captures, Vector2i overflow)."
license: MIT
---

# Godot + Android motion-controller platform

A tablet (or TV box) runs the game as **Host**; every player's phone runs the same APK as a
**Controller** that streams fused orientation + gyro + linear acceleration at 100 Hz over
the LAN and plays haptics on command. This skill is the build order, the architecture and the
traps, distilled from PolyDock (Godot 4.7.2, Xiaomi Pad 7 host, HONOR phone controllers,
zero to a playable 4-player tennis game in ~24 h). Gameplay on top of the motion stream
(swing detection, timing, aim, rules, bots) is the sibling skill `motion-sports-gameplay`.

Worked example paths below are PolyDock's (`app/core/...`, `android-plugin/...`); swap in your
own names. Numbers are measured, not guessed: keep them as defaults until you measure yours.

## When this skill applies (full trigger list)

The front-matter description is kept under the 1024-character limit of the skill spec; this is the complete list it summarises.

Use when building or debugging a 'big screen host + phones as motion controllers' platform in Godot 4.x on Android: Android toolchain setup (export templates, JDK 17, SDK/build-tools matching the template, the headless build-template install hang, export preset, Gradle build, release keystore / versionCode / AAB), a Kotlin Godot Android plugin v2 (100 Hz rotation vector + linear accel + gyro on a HandlerThread, packed sample drain, VibrationEffect patterns, MulticastLock, keep-screen-on, sensors not resuming after screen-off), LAN room discovery phones cannot see, ENet sessions (channels, throttle dropping packets, timeouts, ghost peers, 'room full' after relaunch, auto-reconnect), a binary sensor protocol, core / SDK / game-cartridge split, testing on real devices over Wi-Fi ADB (Xiaomi INSTALL_FAILED_USER_RESTRICTED), passing arguments to Android builds, benchmarking a debug scene on the device from a separate git worktree APK, and Godot 4.7 traps (enum named Button, lambdas capturing by value, Vector2i overflow).

## 0. Decide these before writing code

| Question | PolyDock answer | Why |
| --- | --- | --- |
| Engine / language | Godot 4.7, GDScript, Mobile renderer | one APK for host + controller, no .NET runtime on Android |
| Sensor access | Kotlin plugin v2 | Godot `Input` has no rotation vector, reads at frame rate, `vibrate_handheld()` has no patterns |
| Transport | ENet, one UDP port, 2 channels + separate UDP beacon | ENet unreliable-sequenced drops late packets for you; one port = one connect/disconnect path |
| Where swings are detected | on the Host (raw samples sent) | tune thresholds live on one device; all phones identical |
| Games | folders in one Godot project + SDK + boundary checker | `.pck` games lose their `project.godot` (autoloads, input map, layers) |
| Clock sync | min-offset filter over 3 s, 64-bit | jitter-free swing timestamps; RTT/2 is worse |

Write each as an ADR (`docs/decisions/NNNN-*.md`, context / decision / why / consequences).
Every owner pivot later becomes one more ADR; agents and humans read them before touching code.

## 1. Build order (prove the pipe before features)

1. **Toolchain + smoke APK on real devices** (day 0). An empty scene that prints the model name,
   exported and installed on the host and one phone. Details: [`references/toolchain.md`](references/toolchain.md).
2. **Kotlin plugin**: sensors, haptics, multicast lock, keep-screen-on; GDScript wrapper with a
   desktop simulator so everything runs on the Mac. [`references/android-plugin.md`](references/android-plugin.md),
   skeleton in [`scripts/android-plugin/`](scripts/android-plugin/) + [`scripts/godot/device_bridge.gd`](scripts/godot/device_bridge.gd).
3. **Protocol + session**: beacon discovery, ENet host/client, packet codecs, seq tracker, PING/RTT.
   [`references/protocol-design.md`](references/protocol-design.md).
4. **Motion core** (host): clock mapper → light low-pass → recenter → swing detector. Templates live
   in `motion-sports-gameplay/templates/`.
5. **Gyro sandbox** debug scene: host shows a racket following each phone, a live graph of |ω|,
   detected swings, rate/loss/RTT per player, sliders for detector thresholds; controller shows
   join/recenter/handedness/test-haptic. Have the owner swing for real before building any game.
6. **SDK + first cartridge**, boundary checker in a pre-commit hook.
7. **Lifecycle + reconnect hardening** (sleep, HOME, app crash, Wi-Fi drop) before giving it to kids.
8. **Perf on the real host device**, tiers + prewarm: owned by `cozy-lookdev-godot-mobile`
   ([`../cozy-lookdev-godot-mobile/references/perf-mobile.md`](../cozy-lookdev-godot-mobile/references/perf-mobile.md)).
9. **Release signing** before the first build leaves your devices (section 6).

## 2. Architecture

```text
phones (Controller)                                tablet (Host) ── HDMI → TV (optional)
┌──────────────────────────┐  UDP beacon 47000  ◀── core/network/discovery
│ Kotlin plugin 100 Hz      │  ENet 47001 ch0 reliable: HELLO/WELCOME/REJECT/PING/BUTTON/HAPTIC
│ core/device (wrapper+sim) │  ENet 47001 ch1 unreliable sequenced: SENSOR 54 B
│ controller UI             │ ─────────────────────▶ core/motion (clock→filter→recenter→swing)
└──────────────────────────┘ ◀──── haptic ───────── cartridges/<id> via sdk/ (events in, haptics out)
```

| Area | Folder | May reference | Never |
| --- | --- | --- | --- |
| SDK (contract) | `app/sdk/` | `res://sdk/` | anything else |
| Core (platform) | `app/core/` | core, sdk, addons | cartridges (except the loader, which scans `cartridge.json`), debug |
| Cartridge (game) | `app/cartridges/<id>/` | sdk, its own folder | core, other cartridges, `Core*` identifiers, `class_name` |
| Debug / tests | `app/debug/`, `app/tests/` | anything | — |
| Android plugin | `android-plugin/` → AAR in `app/addons/<name>/bin/` | called only through a core wrapper | — |

- Prefix classes per area (`Core*`, `PD*`); cartridges never declare `class_name` (two games would
  collide in the global namespace) and use `preload()`.
- SDK surface (PolyDock v1.1.0): `PDCartridge` (`_pd_start(players)`, `_pd_swing(event)`,
  `_pd_button(event)`, `_pd_motion(player_id, q_rel)`, `_pd_player_changed(player)`; signals
  `haptic_requested`, `exit_requested`), `PDSwingEvent` (raw peaks, host time), `PDButtonEvent`,
  `PDHapticEvent` (`TAP/HIT/HEAVY/CHARGE`, intensity, duration), `PDPlayer` (slot id 1–4,
  platform-assigned slot color, name, handedness, connected). Games interpret swings; core
  never says "forehand" or "topspin".
- `cartridge.json`: `id` = folder, semver `version`, `sdk` major, `entry` inside the folder,
  `players {min,max}`, `inputs`, `status planned|dev|stable` (launcher hides planned; dev only in
  debug builds). Validate it in the loader and in the checker.
- Versioning rules: SDK addition = minor, rename/removal = major + update every cartridge; bug fix
  in a cartridge = patch bump + CHANGELOG line; one commit touches one area.
- Platform knows **slots, slot colors, names, handedness**. Characters, modes, character select and
  results belong to the game (otherwise the second game inherits the first game's cast).

Boundary checker: one owner, the studio skill:
[`../ai-game-studio-workflow/scripts/check_boundaries.py`](../ai-game-studio-workflow/scripts/check_boundaries.py)
with [`boundaries.example.json`](../ai-game-studio-workflow/scripts/boundaries.example.json), which
reproduces exactly the table above (res:// paths, `Core*` identifiers, `class_name` prefixes,
`cartridge.json` keys/semver/status/entry). Copy the script to `tools/` and the config to
`tools/boundaries.json` (its default path), install as
`.githooks/pre-commit` + `git config core.hooksPath .githooks` (re-run after every clone).

## 3. Kotlin plugin rules (walkthrough: [`references/android-plugin.md`](references/android-plugin.md))

- `TYPE_GAME_ROTATION_VECTOR` (no magnetometer) is the sample clock; each event carries the latest
  linear accel + gyro. All three at `periodUs = 10000` on a `HandlerThread`.
- Buffer, don't call back: packed 44 B records in a 256-sample ring, one `drainSamples()` JNI call
  per frame; on overflow drop old samples and count them.
- One lock for wanted/start/stop/pause/resume; a generation number per `start()` drops stale samples.
- Belt and braces in GDScript: re-apply sensors, keep-screen-on and multicast lock on resume, plus a
  stall watchdog (1.5 s, doubling to 30 s). Without it phones go silent after screen-off (QA2-01).
- Haptics as waveform/composition patterns, `cancel()` before each; host rate-limits per player (30 ms).
- Hold a `MulticastLock` while listening for beacons; keep the screen on via both
  `DisplayServer.screen_set_keep_on` and `FLAG_KEEP_SCREEN_ON`.

## 4. Network rules (walkthrough + QA2 numbers: [`references/protocol-design.md`](references/protocol-design.md))

- Beacon to `255.255.255.255` **and** every private `/24` broadcast; host IP from the UDP source;
  always offer a manual IP / QR fallback.
- ENet: channel 0 reliable control, channel 1 unreliable sequenced sensors.
  `throttle_configure(1000, 32, 0)` and `set_timeout(32, 3000, 5000)` **after** `EVENT_CONNECT`
  (the default throttle dropped 11.8 % of sensor packets).
- 32 peer slots for 4 players, reap peers without HELLO in 5 s, trust the session's player id,
  `stop()` clears every table.
- Same `device_id` returns → same slot; still live → takeover (REJECT REPLACED to the old peer,
  `player_changed`, no leave/join).
- Client auto-reconnect with jittered backoff for 60 s; stop for good on REPLACED/unknown reasons;
  `reconnect_now()` after a pause ≥ 1 s measured in wall-clock time.
- Emit signals only after state is final; a generation counter guards re-entrant handlers.
- `send_button()` returns `false` when not joined: the UI must show it.

## 5. Device testing (details in [`references/device-testing.md`](references/device-testing.md))

```sh
adb pair <ip>:<pair_port>                 # 6-digit code from Wireless debugging
adb devices -l                            # mDNS finds it; else: adb connect <ip>:<connect_port>
adb -s <serial> shell dumpsys sensorservice | grep -iE 'game_rotation_vector|gyroscope\(|linear_acceleration'
godot --headless --path app --export-debug "Android Debug"   # → build/<app>-debug.apk
adb -s <serial> install -r build/<app>-debug.apk
adb -s <serial> shell am start -n <package>/com.godot.game.GodotAppLauncher
```

- Xiaomi/HyperOS: `INSTALL_FAILED_USER_RESTRICTED` until Developer options → **Install via USB**
  (needs a Mi account + SIM/internet to toggle) and **USB debugging (Security settings)**.
  HONOR/MagicOS installs immediately.
- Wi-Fi ADB drops when the adb daemon restarts or the screen locks: wait ~5–8 s for mDNS, else
  `adb connect`. A device with Wireless debugging off is unreachable: ask the owner.
- Device etiquette (owner's session, Wi-Fi ADB patience): `ai-game-studio-workflow` §12.
- **Android has no command line**: debug scenes expose `static var extra_args: PackedStringArray`
  that a boot-screen button sets before `change_scene_to_file()`; read
  `OS.get_cmdline_user_args() + extra_args`. Put a boot picker (Host / Controller / perf probe /
  playtest) as the main scene in development.
- Host vs controller detection: **aspect ratio**, not DPI (Android DPI is unreliable): tablets
  1.33–1.6, phones 2.0–2.4 → suggest Host when `aspect < 1.8`. Set
  `get_window().content_scale_size` per orientation (720×1280 portrait phone, 1280×720 landscape)
  or the phone UI renders tiny.

## 6. Release signing and store builds

PolyDock so far ships **debug-signed APKs only** (one `Android Debug` preset, the debug keystore from
[`references/toolchain.md`](references/toolchain.md)). Before anything leaves your own devices, walk
the checklist in [`references/toolchain.md`](references/toolchain.md#10-release-signing-and-store-builds):
release keystore created once and backed up outside the repo, passwords via
`GODOT_ANDROID_KEYSTORE_RELEASE_*` env vars (never committed), a separate `Android Release` preset,
`version/code` incremented on every upload and `version/name` matching the game's semver, AAB
(`gradle_build/export_format`) for Play, APK for side-loading.

## 7. Performance

Host rendering perf (probe, tiers, adaptive scale, prewarm, shader baker, thermal soak) is owned by
`cozy-lookdev-godot-mobile`:
[`../cozy-lookdev-godot-mobile/references/perf-mobile.md`](../cozy-lookdev-godot-mobile/references/perf-mobile.md).
What is specific to this platform is the **controller phone**:

- Controllers render 2D UI only (no 3D) so the sensor thread and the network keep their time
  slice. Liquid Glass on the phone UI turned out affordable (6 elements +1.3–1.8 ms GPU on a
  Snapdragon 8 Elite phone, 120 FPS held; `concept-art-to-game-ui`
  `references/liquid-glass-godot.md`), but re-check the 100 Hz send rate with it on, and drive
  the glass light from `Input.get_gravity()` (angles only, never integrated acceleration).
- **Bench on the device from a separate git worktree** (`scripts/device_bench.sh`): main scene
  swapped to the probe, debug folders let into the export, the main tree untouched; collect the
  probe's log lines, then reinstall the normal build. PolyDock ran before/after APKs for the
  clay pass and the glass spike this way, two runs each (DVFS noise ≈ ±0.2 ms).
- Measure the send rate on the phone (`sending 100 Hz`) and the windowed loss on the host **during
  a real match**, not only in the gyro sandbox.
- Keep the phone screen on in a room and off outside it (battery); check battery temperature on
  long sessions like any device soak (`game-qa-agents`).

## 8. Godot 4.7 traps that cost real time

| Trap | Symptom | Fix |
| --- | --- | --- |
| `enum Button {…}` in a script | type errors on `Button` nodes everywhere in that script | name enums `PadButton` etc.; never shadow native classes |
| Lambdas capture locals **by value** | counters in signal lambdas stay 0 in tests | capture a Dictionary/Array and mutate it (`st.count += 1`), assign typed arrays with `.assign()` |
| `Vector2i` is 32-bit | clock offsets (ms since boot × unix) overflow | `PackedInt64Array` / plain `int` (64-bit) |
| `--install-android-build-template` headless | hangs forever (4.7.2) | unzip `android_source.zip` yourself (toolchain ref) |
| Non-resource files (`*.json`) | `cartridge.json` missing in the APK, launcher empty | preset `include_filter="*.json"` |
| `ENetPacketPeer.throttle_configure` before connect | handshake fails | call it on `EVENT_CONNECT` |
| New `class_name` not visible to headless tests | "identifier not declared" | run `godot --headless --path app --import` first |
| FSR1 on the Mobile renderer | silently not applied | bilinear; FSR only when `get_current_rendering_method() == "forward_plus"` |
| `print_orphan_nodes()` noise | real leaks hidden by a member `TextureRect.new()` never added | create children only when you add them; keep orphan count at 0 so it stays a leak detector |

## 9. Tests that run headless on the Mac

- A 120-line runner (`app/tests/run_tests.gd`, `extends SceneTree`) discovers `test_*.gd` under
  `res://tests` and `res://cartridges/*/tests`, injects an asserter as `var t`, supports `await`,
  `before_each/after_each`; `tools/test.sh [filter]` runs the boundary check, `--import`, the runner,
  and fails on any `SCRIPT ERROR`. Copy: [`scripts/godot/run_tests.gd`](scripts/godot/run_tests.gd).
- **Real ENet over 127.0.0.1** in tests: pump `host.poll()` / `client.poll()` with `OS.delay_msec(2)`
  until a condition (2 s cap). Covers join, sensors, haptics, takeover, reaping, reconnect, timeouts.
- Fake clocks everywhere: every `poll()/feed()/drain()` takes `now_ms` with a default of
  `Time.get_ticks_msec()`, so watchdogs and backoff are tested without sleeping.
- A throwaway **net stress** scene (abort N connects, ghost a peer, loss/jitter, blackout 4 phones)
  produced every QA2 number in the protocol reference; keep it under `debug/`.

## 10. Acceptance checklist before handing phones to kids

- [ ] 100 Hz arriving at host, windowed loss < 1 % on home Wi-Fi (PolyDock: 0.0 %).
- [ ] Screen off / HOME / incoming call → back in app → sensors resume within 1.5 s, same slot.
- [ ] Kill and relaunch the controller app in a full room → same slot in ~20 ms, no "room full".
- [ ] Host silent → controller notices in 3–5 s, reconnects itself to the same slot when host returns.
- [ ] 5–10 rapid Join/Back taps don't lock anyone out (reaping + 32 slots).
- [ ] Boundary checker + full test suite green; APK exported from a clean clone using the docs only.
- [ ] Perf probe on the real host: p95 frame ≤ 16.7 ms in the heaviest mode, 0 pipeline compiles in play (cozy-lookdev perf reference).

## 11. Files in this skill and related skills

| Path | What |
| --- | --- |
| `references/toolchain.md` | install, templates + SHA-512, Gradle versions, debug keystore, build template workaround, preset, release signing checklist |
| `references/android-plugin.md` | Kotlin plugin v2 walkthrough, lifecycle fix, haptics, GDScript wrapper |
| `references/protocol-design.md` | beacon, message table, 54 B sensor packet, slots, takeover, reconnect state machine, QA2 table |
| `references/device-testing.md` | Wi-Fi ADB, OEM quirks, static args + boot buttons, real-device script, soak commands |
| `scripts/android-plugin/` | minimal Gradle project + `MotionPlugin.kt`, `SensorStream.kt`, `Haptics.kt` |
| `scripts/godot/addon_motion_plugin/` | `plugin.cfg` + `export_plugin.gd` (packs the AAR) |
| `scripts/godot/device_bridge.gd` | wrapper + desktop simulator + stall watchdog + axis mapping |
| `scripts/godot/run_tests.gd`, `scripts/godot/test.sh` | headless test runner and the one-command check |
| `scripts/device_bench.sh` | worktree bench APK (probe as main scene) → install → collect log lines → restore the normal build |

Related: `motion-sports-gameplay` (swing detector, clock mapper, timing, contact, rules, bots),
`game-qa-agents` (net stress, soak, probes), `cozy-lookdev-godot-mobile` (render kit and all host
render perf), `ai-game-studio-workflow` (multi-agent process, ADRs, commit-per-area, boundary
checker). Installed engine skills: `scenario-godot-performance-export` (export presets in general),
`scenario-godot-expert`.
