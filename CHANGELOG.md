# Changelog

## 1.1.1 (2026-12-09)

- Front-matter descriptions of `game-qa-agents`, `concept-art-to-game-ui`,
  `godot-android-motion-platform` and `cozy-lookdev-godot-mobile` shortened below the
  1024-character limit of the skill spec (hosts may truncate or reject longer ones). Trigger
  words are kept; the full trigger list moved into a "When this skill applies" section of each
  `SKILL.md`.

## 1.1.0 (2026-12-08)

Lessons from PolyDock day 2 (Tennis Brothers 0.7.1 → 0.9.7, platform shell in A·Glass Alive v2).

- `ai-game-studio-workflow`: owner refs saved the hour they arrive (`docs/design/references/`),
  reviewers score against refs and taste rules never override them (E2→E8 drift rejected);
  clickable prototypes before platform UI; AI concept art = reference, not asset; measure the
  ref when the owner names a feeling; coordinator assigns versions (duplicate 0.9.2); never
  commit others' staged files; session ends stop agents (git status, then SendMessage resume);
  windowed captures pop up on the owner's Mac (warn first); device etiquette with the owner's
  standing OK + always restore the normal build; day-2 case study; visual reviewer brief scores
  against refs, checks 200 % crops and fake UI.
- `concept-art-to-game-ui`: slice only when every element is ≤ 1.0x on the largest screen,
  else rebuild crisp (SDF boards, vector icons, 3D portraits, 3D select) or use purpose-made
  painted plates (Real-ESRGAN 4x); scripted Blender backdrop rejected ("PS2"). New references
  `concept-art-as-reference.md`, `clickable-prototypes.md`, `liquid-glass-godot.md` (measured
  cost, ≤ 6 elements, no glass on glass, dark graphite values, springs). New scripts
  `serve_lan.sh`, `proto_capture.py` (Playwright shots + motion clips), `godot/glass/`
  (`glass.gdshader`, `glass_panel.gd`, `spring.gd`, `sheet_drag.gd`).
- `cozy-lookdev-godot-mobile`: clay pass (measured diagnosis, wide ramps, hemisphere fill, warm
  scatter, sheen, soft shadows, lighter warm outlines, clay micro-detail, mauve LUT) in
  `references/clay-pass.md` with the camera framing study; `toon_light.gdshaderinc` gains the
  clay uniforms (default off); new `clay_surface.gdshaderinc`, `baked_clay.gdshader`,
  `softness_metrics.py`, `camera_fit.py`; Blender props notes (3D select worked, title set
  rejected).
- `game-qa-agents`: graphics QA (QA3 method): `references/graphics-qa.md`,
  `scripts/upscale_audit.py`, `scripts/crop_zoom.py`.
- `godot-android-motion-platform`: `scripts/device_bench.sh` (worktree bench APK, restore the
  normal build), glass on the phone UI is affordable, device etiquette update.
- `using-ai-game-studio`: routing rows for "doesn't look like my reference" / blurry / fake UI,
  clay look, prototypes and Liquid Glass; new single owners.

## 1.0.0 (2026-12-08)

- First release: `using-ai-game-studio` bootstrap + 9 skills distilled from PolyDock / Tennis
  Brothers v0.7.0 (`ai-game-studio-workflow`, `godot-android-motion-platform`,
  `motion-sports-gameplay`, `image-to-3d-characters`, `shared-character-rig-pipeline`,
  `cozy-lookdev-godot-mobile`, `concept-art-to-game-ui`, `procedural-game-audio`,
  `game-qa-agents`).
- Claude Code plugin + marketplace manifest, SessionStart hook that injects the bootstrap,
  `scripts/install.sh` for other agents.
