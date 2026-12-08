#!/usr/bin/env bash
# Benchmark a debug/perf scene on an Android device without touching the main working tree:
# build an APK from a separate git worktree whose main scene is the bench scene, install it,
# launch, collect the bench's log lines, stop the app, and (optionally) reinstall the normal APK.
#
#   usage: device_bench.sh build <repo> <git-ref> <worktree-dir> <apk-out> <bench-scene res://...> [overlay-dir]
#          device_bench.sh run   <apk> <package> <log-tag-regex> <out-log> [restore-apk]
#
#   build: worktree at <git-ref>; rsync <overlay-dir> on top (uncommitted bench/debug files); copy
#          the repo's app/android build template; point run/main_scene at the bench scene; open the
#          export filter (debug folders are usually excluded); import + export "Android Debug".
#   run:   install, launch, wait until a line matching <log-tag-regex> appears (max 180 s), save
#          all matching lines, force-stop. With [restore-apk], reinstall the owner's normal build.
#
# Assumes a Godot project in <repo>/app with an "Android Debug" export preset (adjust APP_DIR).
# Before running on someone's phone: check nothing important is in the foreground, or have their
# OK to test anytime; ALWAYS restore their normal build afterwards. Remove the worktree with
# `git worktree remove <dir>` when done.
set -euo pipefail
APP_DIR=${APP_DIR:-app}
cmd=${1:-}; shift || true
case "$cmd" in
  build)
    REPO=$1 REF=$2 WT=$3 APK=$4 SCENE=$5 OVER=${6:-}
    git -C "$REPO" worktree prune
    git -C "$REPO" worktree add --detach "$WT" "$REF" >/dev/null
    [ -n "$OVER" ] && rsync -a "$OVER"/ "$WT"/
    rsync -a "$REPO/$APP_DIR/android/" "$WT/$APP_DIR/android/"   # build template is gitignored
    sed -i.bak "s#^run/main_scene=.*#run/main_scene=\"$SCENE\"#" "$WT/$APP_DIR/project.godot"
    sed -i.bak 's#^exclude_filter=.*#exclude_filter=""#' "$WT/$APP_DIR/export_presets.cfg"
    cd "$WT/$APP_DIR"
    godot --headless --path . --import >/dev/null 2>&1 || true
    godot --headless --path . --export-debug "Android Debug" "$APK" > "$WT/export.log" 2>&1 \
      || { tail -30 "$WT/export.log"; exit 1; }
    ls -la "$APK" ;;
  run)
    APK=$1 PKG=$2 TAG=$3 OUT=$4 RESTORE=${5:-}
    adb install -r -d "$APK" >/dev/null 2>&1 || adb install -r "$APK"
    adb logcat -c
    adb shell input keyevent KEYCODE_WAKEUP
    adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
    for _ in $(seq 1 90); do
      sleep 2
      if adb logcat -d | grep -qE "$TAG"; then sleep 2; break; fi
    done
    adb logcat -d | grep -E "$TAG" > "$OUT" || true
    adb shell am force-stop "$PKG"
    cat "$OUT"
    if [ -n "$RESTORE" ]; then adb install -r -d "$RESTORE" >/dev/null && echo "restored $(basename "$RESTORE")"; fi ;;
  *) sed -n '2,20p' "$0"; exit 2 ;;
esac
