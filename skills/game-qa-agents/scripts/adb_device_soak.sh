#!/usr/bin/env bash
# Host-side companion for an on-device soak (Android). Generalised from the commands in PolyDock
# docs/qa/2026-12-07-qa2-stability.md. Samples thermal, battery, CPU frequency and app memory every
# INTERVAL seconds while the in-app soak scene runs, then extracts the in-app SOAK lines and crashes
# from logcat. Output: one directory with samples.tsv, logcat.txt, soak_lines.txt.
#
#   scripts/adb_device_soak.sh <serial> <package> <activity> <scene> [seconds=600] [interval=30]
#   e.g. adb_device_soak.sh <ip>:<port> <package> com.godot.game.GodotAppLauncher \
#        res://debug/qa2/device_soak.tscn 600 30
#
# SAFETY: refuses to start if the package is already in the foreground (someone may be playing).
# Never run on a device the owner is using; ask first. Wi-Fi adb drops on screen lock / daemon
# restart: wait ~8 s for mDNS or `adb connect ip:port`.
set -uo pipefail
SERIAL="${1:?serial}"; PKG="${2:?package}"; ACT="${3:?activity}"; SCENE="${4:?scene}"
SECS="${5:-600}"; INTERVAL="${6:-30}"
ADB="${ADB:-adb}"
OUT="${OUT:-/tmp/device_soak_$(date +%Y%m%d_%H%M%S)}"
mkdir -p "$OUT"
A() { "$ADB" -s "$SERIAL" "$@"; }

A get-state >/dev/null 2>&1 || { echo "device $SERIAL not reachable (Wireless debugging off? ask the owner)"; exit 2; }
if A shell dumpsys activity activities 2>/dev/null | grep -E "mResumedActivity|topResumedActivity" | grep -q "$PKG"; then
  echo "REFUSING: $PKG is in the foreground on $SERIAL (owner may be playing). Ask first."; exit 3
fi

A logcat -c
A shell am start -n "$PKG/$ACT" --esa command_line_params "$SCENE,--,--seconds=$SECS" >/dev/null
echo -e "t_s\tthermal_status\tbattery_level\tbattery_temp_dC\tcpu_freqs_khz\tpss_total_kb" > "$OUT/samples.tsv"
T0=$(date +%s)
while :; do
  T=$(( $(date +%s) - T0 ))
  [ "$T" -gt $(( SECS + 20 )) ] && break
  TH=$(A shell dumpsys thermalservice 2>/dev/null | grep -m1 -E "Thermal Status|mStatus" | tr -dc '0-9')
  BL=$(A shell dumpsys battery 2>/dev/null | awk -F': ' '/ level/{print $2}' | tr -d '\r')
  BT=$(A shell dumpsys battery 2>/dev/null | awk -F': ' '/temperature/{print $2}' | tr -d '\r')
  CF=$(A shell 'cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq 2>/dev/null' | tr '\r\n' ',,' )
  PSS=$(A shell dumpsys meminfo "$PKG" 2>/dev/null | awk '/TOTAL PSS|TOTAL:/{print $3; exit}' | tr -d '\r')
  echo -e "$T\t$TH\t$BL\t$BT\t$CF\t$PSS" | tee -a "$OUT/samples.tsv"
  sleep "$INTERVAL"
done
A logcat -d > "$OUT/logcat.txt"
grep -E "SOAK" "$OUT/logcat.txt" > "$OUT/soak_lines.txt" || true
echo "== crashes / ANR / script errors"
grep -E "AndroidRuntime|FATAL|ANR in|SCRIPT ERROR" "$OUT/logcat.txt" | head -20 || true
echo "== results in $OUT (samples.tsv, soak_lines.txt, logcat.txt)"
