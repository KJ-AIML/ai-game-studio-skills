# Mobile performance: measured numbers, tiers, procedure

Single owner of the on-device render-perf runbook for the skills in this repo (the motion-platform
skill links here and keeps only controller-phone notes).

Device: Xiaomi Pad 7 (Snapdragon 7+ Gen 3, Adreno 732, 11" 3:2), Godot 4.7.2 Mobile renderer,
Vulkan. Scene: full 2v2 cozy tennis court (4 animated characters, crowd, foliage, ball trail, HUD).

## History (what each step bought)

| Step (PolyDock commit) | Before | After |
| --- | --- | --- |
| Look-dev v1–v6, naive (76c4fae) | — | 124 draw calls, ~91k prims (Mac) |
| Primitive segment clamp (800406a) | 566k prims | 158k prims |
| Merge statics by vertex colour + foliage per material + MultiMesh crowd + baked static shadows (e548314, v10) | 347 draw calls | 28 draw calls |
| v11 on tablet, tablet_high (91ca8bc) | — | steady 60 FPS, GPU ~12.8 ms, 43 draw calls, 183k prims, 263 MB VRAM |
| Environment LOD: crowd ~180 tris/spectator, fewer but larger leaf cards, coarser fruit/cores (4d153a0) | 117k env tris | 68k env tris |
| Pipeline prewarm under menus + export shader baker (4d153a0) | ~40 ms first-rally hitch | 0 pipeline compiles in play |
| Far characters: ink rim instead of hull outline (a84f387) | 232k prims | 194k prims |
| Shipped v0.7.0 | | ≈58–60 FPS, GPU ≈12.5 ms at 0.67 render scale; next target GPU ≤ 9 ms |

Biggest remaining costs on Adreno 732, from the sweep: foliage alpha-scissor overdraw, avatar
outline passes, MSAA. Vertex count mattered less than overdraw once draw calls were < 50.

## Tiers (`quality.gd`; generic copy `scripts/gd/quality_tiers.gd`)

| Tier | 3D scale | AA | Shadows | Atlas | Glow | Hull outlines |
| --- | --- | --- | --- | --- | --- | --- |
| desktop | 1.0 | MSAA 2× | soft LOW | 2048 | on | all |
| tablet_high (Android default) | 0.67 bilinear | MSAA 2× | soft VERY_LOW | 1024 | off | near side |
| tablet_low | 0.5 bilinear | FXAA, no MSAA | hard | 1024 | off | near side |

- `auto` = tablet_high when `OS.has_feature("mobile")`; `--gfx=<tier>` overrides (unknown value →
  warn and fall back to auto). Do not detect tablets by DPI.
- FSR1 is Forward+ only: on Mobile the scaler is bilinear; request FSR only if
  `RenderingServer.get_current_rendering_method() == "forward_plus"`.
- MSAA stays on tablet_high because alpha-to-coverage on leaves needs it; tablet_low trades
  soft leaf edges for FXAA.
- `apply()` returns the previous viewport + engine state and `restore()` puts it back when the 3D
  scene leaves; RenderingServer has no getters, so read the baseline from ProjectSettings
  (`get_setting_with_override`, honours `.mobile` overrides).
- Apply the tier in `_enter_tree` of the 3D scene, before the first frame.

## Adaptive 3D scale (`scripts/gd/adaptive_scale.gd`)

Tablet tiers only. Down once 0.67 → 0.5 when average GPU > 13 ms or frame > 18.5 ms over 3 s;
up once after 20 s under 8 ms GPU and 17.5 ms frame. Only the scale changes: changing MSAA,
shadows or glow mid-play creates new pipelines (compile hitch). Never disable
`viewport_set_measure_render_time` from game code (a probe may be reading it). `--no-adapt`
for measurements.

## Pipeline compiles: shader baker + prewarm

Two separate problems:
1. **Shader source compile**: export preset `shader_baker/enabled=true`. The shader baker needs a
   windowed export (a real display/GPU context); do not rely on a `--headless` export to bake.
2. **Device pipeline compile** (per material × render state × MSAA): `env/warmup.gd` draws every
   material variant (environment, near/far/mirrored characters, markers, ball + trail + landing
   ring, HUD panels and text) for 6 frames in the MAIN viewport with the game's tier, under an
   opaque menu (HUD copy on a canvas layer at −50). A hidden SubViewport was measured and does not
   work: its pipelines differ. Generation of meshes/textures is also spread one step per frame
   during the menu (`CourtEnv.warmup(get_tree())`).

Acceptance: probe prints `pipelines: at_load=… settle=… measured_window=0`. Start the warmup at the
earliest menu and expose `is_done()`: PolyDock QA2-06 saw a 170–285 ms hitch entering the match
when character select was left before the warmup finished. Skip it when
`DisplayServer.get_name() == "headless"`.

## Measurement procedure (`scripts/gd/perf_probe.gd`, PolyDock `app/debug/lookdev/game_perf.gd`)

1. Representative frame: the real game scene with bots/autoplay (PolyDock reuses the
   `modes_capture` harness), all players on court, ball in play. Not an empty look-dev scene.
2. Settle 3 s, measure 4–6 s, print frame min/avg/p95/worst, GPU avg/p95
   (`viewport_get_measured_render_time_gpu`), render CPU, draw calls, primitives, objects,
   video memory, pipelines compiled per phase, environment triangles per category.
3. Sweep in one run: reload the scene per config with flags (`--avatar-outline=all|none`,
   `--avatar-shadow=0`, `--msaa=0 --fxaa=1`, `--scale3d=0.6`, `--shadows=0`,
   `--env-off=crowd`, `--env-off=trees,front,bushes,tufts`). Each line is a cost attribution:
   GPU(base) − GPU(feature off).
4. Android has no command line: a debug boot button sets `static var extra_args` on the probe /
   quality class, then loads the scene. Read with
   `adb logcat -d | grep -E "LOOKDEV_PERF|LOOKDEV_SWEEP"`.
5. Desktop runs rank changes only. On macOS use `--rendering-driver vulkan` (Metal reports
   GPU 0 ms). Always confirm on the device before claiming a win.
6. Device etiquette (check the foreground app before installing/launching): `ai-game-studio-workflow` §12.

Probe skeleton (grep-able lines, min/avg/p95/worst, never only the average):

```gdscript
var vp := get_viewport().get_viewport_rid()
RenderingServer.viewport_set_measure_render_time(vp, true)
await get_tree().create_timer(3.0).timeout          # settle
while elapsed < secs:
    await get_tree().process_frame
    frames.append(frame_ms)
    gpus.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
print("PERF game tier=%s scale3d=%.2f msaa=%d draw_calls=%d primitives=%d objects=%d" % …)
print("PERF game frame_ms min=%.2f avg=%.2f p95=%.2f worst=%.2f | gpu_ms avg=%.3f p95=%.3f | video_mem_mb=%.1f" % …)
print("PERF game pipelines: at_load=%d settle=%d measured_window=%d" % …)
```

Monitors: `RENDER_TOTAL_DRAW_CALLS_IN_FRAME`, `RENDER_TOTAL_PRIMITIVES_IN_FRAME`,
`RENDER_TOTAL_OBJECTS_IN_FRAME`, `RENDER_VIDEO_MEM_USED`, `PIPELINE_COMPILATIONS_SURFACE /
_SPECIALIZATION / _DRAW`. Not `RENDER_TEXTURE_MEM_USED` (underflows to ~1.7e13 MB). Desktop
iteration: `godot --path app --rendering-method mobile --rendering-driver vulkan
res://debug/lookdev/game_perf.tscn -- --mode=2v2 --gfx=tablet_high`; on the device
`adb logcat | grep PERF`.

Environment categories for `--env-off` / stats: sky, static, hero, wire, trees, bushes, front,
crowd, tufts, ground. Make your environment builder tag every piece with a category from day one.

## Budget heuristics that held

- Draw calls < 50 for the whole 3D frame on Adreno 7xx; merge anything static that shares a
  material; MultiMesh anything repeated.
- Real-time shadow casters: net, hero props, players, ball. Everything else baked.
- One directional light, one ortho shadow split, max distance just past the far players.
- Foliage: overdraw is the cost; fewer, larger cards; no cards behind opaque cores (put a
  low-poly opaque core sphere inside each canopy so you need fewer cards to look full).
- Characters: hull outline on near side only; ink rim elsewhere.
- Glow off on mobile; depth fog is nearly free; the LUT is free (part of tonemap pass).

## Thermal / long sessions

A 6 s window says nothing about a 10-minute match. Run a soak with the perf line every 30 s plus
`dumpsys thermalservice`, battery temperature and CPU frequencies
([`../../game-qa-agents/scripts/adb_device_soak.sh`](../../game-qa-agents/scripts/adb_device_soak.sh)). Throttling shows as p95 creeping up while draw calls stay flat.
