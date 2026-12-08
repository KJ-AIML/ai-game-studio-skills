---
name: using-ai-game-studio
description: "Use at the start of any game or interactive-app work (new project, feature, art, UI, audio, QA, release) to decide which AI Game Studio skills to load before acting. Routes by phase or symptom to the nine studio skills, says when loading is mandatory, and how to pass skills to sub-agents."
license: MIT
---

# Using the AI Game Studio skills

This is the bootstrap for the skill set. It is short on purpose: read it, pick the skills that match,
load them, then work. The skills were distilled from building PolyDock / Tennis Brothers (an
idea document to a released Android party game in about 24 hours, run by one coordinating agent and
parallel sub-agents). Every rule in them was paid for by a real mistake.

## The rule

**Before you act on game or interactive-app work, check the table below. If a row matches, load
that skill first, even when the task looks small.** Skills hold the numbers, scripts and failure
modes you would otherwise rediscover. If you load one, say which in one line ("Loading
`motion-sports-gameplay` for the swing timing") so the human can follow.

- Several rows match → load the process skill first (`ai-game-studio-workflow`), then the domain
  skills.
- Nothing matches → work normally; don't force a skill.
- The human's instructions always win over a skill. A skill says *how*; the human says *what*.
- Owner-supplied concept art or reference images are the spec, 1:1, in every skill. Save them
  in the repo the hour they arrive; generic taste rules (anti-slop, "quiet chrome") never
  override them.

## Route by phase or symptom

| Phase / symptom | Load | Optional companions |
| --- | --- | --- |
| Starting a project, reviewing a design doc, repo foundation, briefing builders, independent review loops, owner pivots, ADRs, commit hygiene with many agents, releases, status updates to a non-technical owner | `ai-game-studio-workflow` | — |
| Android toolchain/export, Kotlin sensor + haptics plugin, phones can't see the room, ENet drops/timeouts/reconnect, core/SDK/cartridge boundaries, Wi-Fi ADB, release keystore / versionCode / AAB | `godot-android-motion-platform` | `scenario-godot-expert`, `scenario-godot-performance-export` |
| Swing detection, timing as aim, ball not leaving the racket, serves/faults/line calls, scoring, bots and win rates, doubles overlap/deadlock, gameplay flow tests | `motion-sports-gameplay` | `scenario-godot-expert` |
| Owner's turnaround drawing → game-ready 3D character; "looks blobby"; Hunyuan3D on a Mac; hosted fallbacks; asset-pack license checks | `image-to-3d-characters` | `scenario-blender-expert`, `scenario-blender-retopology`, `scenario-blender-uv-baking`, `scenario-blender-export` |
| Many characters on one skeleton and clip set, weights failing on AI meshes, foot sliding, racket missing the ball, painted face expressions, GLB → Godot | `shared-character-rig-pipeline` | `scenario-blender-rigging`, `scenario-blender-animation`, `scenario-blender-export`, `scenario-godot-animation` |
| Painterly/cozy 3D look on a mobile GPU, toon ramp/outline/foliage shaders, "looks hard, not soft like clay", camera framing vs the painting, scripted Blender props, draw calls, compile hitches, quality tiers, on-device perf probe | `cozy-lookdev-godot-mobile` | `scenario-godot-shaders`, `scenario-godot-rendering-lighting`, `scenario-godot-performance-export` |
| Painted UI concepts that must match 1:1 (menus, select, HUD, results); slice vs rebuild crisp vs painted plates; platform/onboarding UI from the owner's screenshots as clickable prototypes on their phone; Liquid Glass / spring motion in Godot; sofa-distance readability; phones as remotes | `concept-art-to-game-ui` | `scenario-godot-ui`, `kill-ai-slop` (never over an owner ref), `better-interface` |
| Owner says "doesn't look like my reference", UI looks blurry, cut out or fake, or a reviewer is de-slopping away from the refs | `ai-game-studio-workflow` §4 + `concept-art-to-game-ui` | `game-qa-agents` (graphics QA) |
| Original SFX/music without sample packs, loudness, sound bank, cues driven by gameplay signals, a sound that went silent or plays twice | `procedural-game-audio` | — |
| QA rounds run by agents: probe scenes, contact/foot-slide metrics, soak, network stress, device soak, graphics audit (upscale factors, 200 % crops, fake UI), QA reports and re-tests | `game-qa-agents` | the skill that owns the area under test |

"Optional companions" are separate skill packs (Scenario Labs `scenario-blender-*` /
`scenario-godot-*`, and UI anti-slop skills). Load them when installed. The method in every studio
skill works without them, with one exception: the Blender scripts of `image-to-3d-characters` and
`shared-character-rig-pipeline` import the `bx_*` modules of the `scenario-blender-*` skills, found
in `$STUDIO_COMPANION_SKILLS` (default `~/.claude/skills`).

## Engine and scope

The worked example is Godot 4 (GDScript, Mobile renderer) on Android with Kotlin plugins, Blender
for art and Python for tooling. The process skill (`ai-game-studio-workflow`) and `game-qa-agents`
are engine-agnostic. The domain skills state their engine assumptions at the top; translate the
numbers and scripts when you work in another engine rather than skipping the skill.

## Sub-agents

Sub-agents do not inherit what you loaded. In every builder, reviewer or QA brief:

1. Name the skill(s) the agent must load, by name (with the plugin prefix when installed as a
   plugin, e.g. `ai-game-studio:motion-sports-gameplay`).
2. Give the reference images and files, not your conclusions (reviewers must stay unanchored).
3. Use the brief templates in `ai-game-studio-workflow/templates/`.

## Single owners (don't duplicate across skills)

| Artifact | Owner |
| --- | --- |
| Boundary checker + example config | `ai-game-studio-workflow/scripts/check_boundaries.py`, `boundaries.example.json` |
| Toon shaders (`toon_light`, `soft_toon`, `outline`, ground/court) | `cozy-lookdev-godot-mobile/scripts/shaders/` (the rig skill keeps only `toon_cutout`) |
| On-device render perf runbook | `cozy-lookdev-godot-mobile/references/perf-mobile.md` |
| Foot-slide probe | `game-qa-agents/scripts/godot/foot_slide.gd` |
| Device etiquette, commit/test discipline, version assignment | `ai-game-studio-workflow` §9 and §12 |
| Liquid Glass shader + spring motion kit | `concept-art-to-game-ui/scripts/godot/glass/` |
| Device bench via worktree APK | `godot-android-motion-platform/scripts/device_bench.sh` |
| Upscale audit, evidence crops | `game-qa-agents/scripts/upscale_audit.py`, `crop_zoom.py` |

When a skill's scripts are copied into a project, copy them from the owner listed here.
