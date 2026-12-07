# Scripted Blender props and dioramas (bpy kit)

What works: environment props, set dressing and key-art dioramas built from a small reusable bpy
module. What does not: organic characters (they plateaued at 4/10 in PolyDock; use
`image-to-3d-characters` from the owner's turnaround instead).

Worked example: PolyDock commit `b2149d7 art: scripted stylized tennis-island diorama v2 with
reusable Blender kit`:

| File (PolyDock repo) | What |
| --- | --- |
| `art-src/common/stylized.py` | ~275 lines: `material()` with per-object colour variation + AO-tinted crevices, `rbox()` rounded boxes, `ball()`, `tube()`, `between()` rods, seeded `rock()`, `bush()`, `tree()`, `flower()`, `grass_tuft()`, `cloud()`, `sun()`, `area_light()`, `pastel_sky()`, `setup_cycles()` (Metal) |
| `art-src/tennis_brothers/blender/tennis_island.py` | floating court island key art using the kit; bloom via the Blender 5.x compositor; `--quick` preview ~16 s, full ~55 s on an M-series Mac |
| `art-src/common/chibi.py` | scripted chibi kids: kept only as the record of the rejected route |

Run headless:

```sh
blender -b --factory-startup --python-exit-code 1 -P art-src/<game>/blender/<scene>.py -- <out_dir> --quick
```

## Rules that held

- One module of **parametric, seeded** builders (`seed=` everywhere) so a scene script is a list
  of placements and re-runs give the same image.
- Every builder bevels/subdivides a little (`bevel`, `seg`, `sub`) and smooth-shades: rounded,
  toy-like silhouettes are most of the "stylized" read.
- Materials carry their own variation (per-object hue/value jitter, crevice darkening), so props
  do not look like flat CG colour.
- Name objects by category (`rock`, `bush`, `tree`, ...) so the same pieces can be exported to the
  engine and tagged for `--env-off=` profiling (see `perf-mobile.md`).
- For the game, keep the in-engine builders (`leaf_bush_builder.gd`, `mesh_merger.gd`) as the
  runtime source; use the bpy kit for key art, box covers and props that need real modelling,
  exported to GLB (`scenario-blender-export`).
- Blender 5.x API differs from older tutorials (compositor is a node group, Glare is set through
  its `Type` input): load `scenario-blender-expert` / `scenario-blender-lighting-rendering`.

## When to stop scripting

If two review rounds score the same on likeness to a specific drawn character, stop: scripted
modelling has no way to see the drawing. Props and environments do not have that problem because
they are judged on style and palette, not likeness.
