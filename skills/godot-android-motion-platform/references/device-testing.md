# Device testing runbook (Wi-Fi ADB, OEM quirks, no-CLI Android)

Worked example: host Xiaomi Pad 7 (Snapdragon 7+ Gen 3, Adreno 732, Android 16 / API 36,
3200×2136, 11.2"); controller HONOR WIN RT (AAK-AN00, Android 16). Both on one 192.168.1.0/24 Wi-Fi.

## 1. Check that a phone can be a controller

```sh
adb -s <serial> shell dumpsys sensorservice | grep -iE 'game_rotation_vector|gyroscope\(|linear_acceleration'
```

All three must be listed. Note max rates (HONOR: rotation vector up to 500 Hz, gyro 200 Hz;
Pad 7 has LSM6DSO). A phone without a game rotation vector can't play: say so on its screen
(`startSensors()` returns false).

## 2. Wireless debugging

1. Phone: Developer options → Wireless debugging → *Pair device with pairing code*.
2. Mac:
   ```sh
   adb pair <ip>:<pair_port>           # 6-digit code; pair port ≠ connect port
   adb devices -l                      # usually appears via mDNS as adb-<id>._adb-tls-connect._tcp
   adb mdns services                   # if not listed yet
   adb connect <ip>:<connect_port>     # port shown on the Wireless debugging screen
   ```
3. Several devices: always `adb -s <serial>`; keep a table of serial ↔ role in the device-testing doc.

Drops and recovery:
- adb daemon restart (another tool ran `adb kill-server`, or a version mismatch) → wireless devices
  vanish. Wait ~5–8 s, `adb devices` again; mDNS usually brings them back. Else `adb connect`.
- Screen lock / Wi-Fi sleep / Wireless debugging auto-off after a while → unreachable from the Mac.
  Nothing to do remotely: ask the owner to re-enable it. Record it in the report as "not verified on
  device" instead of guessing (QA2 was blocked for an hour this way; the fix shipped verified by
  tests only).

## 3. OEM quirks

| OEM | Quirk | Fix |
| --- | --- | --- |
| Xiaomi / HyperOS | `adb install` → `INSTALL_FAILED_USER_RESTRICTED` | Developer options → **Install via USB** (requires Mi account sign-in, SIM/internet on while toggling) + **USB debugging (Security settings)** |
| HONOR / MagicOS | none; installs directly | — |
| Many OEMs | UDP broadcast not delivered | MulticastLock in the plugin; `/24` directed broadcast from the host |
| Android in general | DPI reported unreliably | detect tablet by aspect ratio (< 1.8) |

## 4. Build, install, launch, logs

```sh
godot --headless --path app --import
godot --headless --path app --export-debug "Android Debug"            # build/<app>-debug.apk
adb -s <serial> install -r build/<app>-debug.apk
adb -s <serial> shell am start -n <package>/com.godot.game.GodotAppLauncher
adb -s <serial> logcat -c && adb -s <serial> logcat | grep -E 'godot|PERF|QA_'
adb -s <serial> shell am force-stop <package>
```

Courtesy and safety on shared devices: check what is in the foreground first
(`adb shell dumpsys activity activities | grep -E 'topResumedActivity|mResumedActivity'`). If the
owner is playing, don't install or force-stop, unless the owner gave a standing OK for that
device (PolyDock's owner did for their phone: "just test, I'm only playing"). Either way,
reinstall the latest normal build after any bench/debug APK (`scripts/device_bench.sh run ...
<restore-apk>`), and keep the permission per device in the project memory note.

## 5. Android has no command line: static args + boot buttons

Desktop debug scenes take `-- --mode=2v2 --gfx=tablet_high`. On Android there is no way to pass
user args, so:

```gdscript
# in the debug scene
static var extra_args: PackedStringArray = ["--prewarm"]    # defaults for device runs
func _arg(name: String, default := "") -> String:
    for a in Array(OS.get_cmdline_user_args()) + Array(extra_args):
        if a.begins_with("--" + name + "="): return a.substr(name.length() + 3)
        if a == "--" + name: return "1"
    return default

# in the boot picker (main scene during development)
var b := Button.new(); b.text = "Look-dev court (tablet low)"
b.pressed.connect(func() -> void:
    var LookDev: GDScript = load("res://debug/lookdev/lookdev.gd")
    LookDev.extra_args = PackedStringArray(["--tablet=low", "--hud"])
    get_tree().change_scene_to_file("res://debug/lookdev/lookdev.tscn"))
```

Static vars survive `change_scene_to_file` because the script resource stays loaded. Cartridge
code that must read flags (quality tier, outline mode) exposes its own `static var debug_args`
that the probe forwards, so the boundary rules still hold (debug may reference cartridges, not the
reverse). The boot picker also auto-selects with `--host` / `--controller` / `--<scene>` on desktop.

Boot picker contents that paid off: Host, Controller (suggested by aspect ratio), game playtest,
look-dev tiers, perf probe (placed near the top so it fits on the tablet screen), the device model
and LAN IPs at the top.

## 6. Two-window desktop loop (no devices)

```sh
godot --path app res://debug/gyro_sandbox/sandbox_host.tscn &
godot --path app res://debug/gyro_sandbox/sandbox_controller.tscn     # join 127.0.0.1
```

Simulator keys: arrows tilt, Space forehand, B backhand. Each desktop process gets its own
`device_id` so two simulated controllers don't take over each other.

## 7. Real-device session script (gyro sandbox → game)

1. Install on host + every phone. Host: *SCREEN (Host)*; phones: *CONTROLLER* → room appears in ≤ 1 s → Join.
2. Hold the phone like a racket handle (screen up, top towards the screen), press **RECENTER**.
3. Swing: host log shows FOREHAND/BACKHAND + power; phone buzzes. Check 100 Hz, loss %, RTT per phone.
4. Tune detector sliders on the host if needed; write accepted values back into the detector defaults.
5. Lifecycle checks: screen off 10 s → on; HOME → back; kill app → relaunch; toggle Wi-Fi; reboot
   router. Each must end in the same slot without touching the host.
6. Owner plays a real match; watch their hands, not the screen.

## 8. Long-session checks (thermal, memory)

Every 30 s during a 10-minute soak on the host:

```sh
adb shell dumpsys thermalservice | grep -E 'Temperature|Status'
adb shell dumpsys battery | grep -E 'level|temperature'
adb shell cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq
adb shell dumpsys meminfo <package> | grep TOTAL
```

On desktop, an autoplay soak through the real flow (menu → mode → select → match → results →
again, every mode, phones dropping and rejoining) with `Performance` monitors to CSV every 5 s
found: 0 crashes in 33 min / 14 matches, flat memory, and one orphan-node leak (QA2-05). Check
`print_orphan_nodes()` at menu return; keep it at zero.
