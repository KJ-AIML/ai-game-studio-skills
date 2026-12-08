# AI-generated concept art: reference, not assets

The 1.0 version of this skill said "make the painting the UI: slice it". That works only when the
painting has more pixels than the screen will show. PolyDock's concepts were AI images at
1376x768; the target tablet is 3200x2136. QA3 (graphics audit, `game-qa-agents`
`references/graphics-qa.md`) found the sliced front end broken at every resolution. Rule since:

> **Concept paintings are the look spec. Ship them as pixels only when every element shows at
> ≤ 1.0x upscale on the largest target screen. Otherwise rebuild UI crisp in code, and get
> purpose-made high-res plates for backgrounds.**

## What slicing an AI painting actually produced (PolyDock QA3, 21 findings, 2 blockers)

| Problem | Cause | Numbers |
| --- | --- | --- |
| Every character in select had a cut leg or foot | the slicer zeroed every pixel under one "feet line" (`mask[feet:, :] = 0`); two feet sit at different heights, and GrabCut read brown legs as the brown stump | 4/4 animals |
| Locked characters = floating heads | no full-body art existed, so a 90 px head was drawn at 168 px over the stump | 2.6x at 1080p, 3.5x at 2560, 4.3x on the tablet |
| Ghosted clean plates | inpainting left a blurred silhouette of the removed character | every select plate |
| Whole front end blurred | stage scale `S = min(W/1376, H/768)` | 1.40x @1920x1080, 1.86x @2560x1600, 2.33x @3200x2136, 2.79x @4K |
| 9-slice cards and planks smeared | a 61x50 centre stretched to a 236x420 card | 7x vertical in concept px, 13x on screen at 2560 |
| Two styles on one screen | blurred painting under crisp MSDF text | — |
| Fake UI | 4 of 7 title buttons were "COMING SOON!", POWER/SPEED/SKILL bars had no gameplay effect, 4 arrows did nothing with phones | QA3-08/09/10 |

There was no higher-resolution source for any element, so "re-export at 2x" was not an option.

## Decision table: what to do with each element of a concept

| Element | Do | PolyDock result |
| --- | --- | --- |
| Boards, signs, planks, buttons, cards, toasts, meters, frames | Rebuild in code: one SDF board shader (rounded rect, bevel, sheen, speckle, outline, soft shadow) + vector leaves/icons drawn with `_draw()`/polygons, static font | `ui/kit/` (sign, plank, button, card, leaves, icons, panel.gdshader); crisp at 1080p, 1600p, tablet and 4K; HUD draw calls 6 → 4 |
| Portraits | Render from the real rigged 3D models (offscreen viewport, transparent background) at ≥ the largest display size | `ui/kit/portraits/` |
| Characters on a select screen | Real 3D: the game's rigged characters idling on a 3D set, one camera solved from the painting's pixel positions | 0.9.0: feet whole, hop/cheer/head-shake states, locked = empty stump + padlock sign |
| Backgrounds (title, mode select) | **Owner-generated, purpose-made painted plates** (no UI baked in), upscaled with Real-ESRGAN 4x to ≥ the largest screen, VRAM-compressed + mipmaps, cover-fit per aspect | 2720x1530 → 3840x2160, ≤ 1.0x on 2560 and 4K, ~11 MB each |
| Background as a scripted Blender set | **Rejected by the owner** ("looks like a PS2 game") for the title; kept parked, not shipped | 0.9.3 |
| Buttons that do nothing yet | Hide them (no "COMING SOON") | title: 7 → 3 items |
| Stats with no gameplay effect | Remove, or make them real | POWER/SPEED/SKILL removed |

What decided 3D vs painted: a 3D set worked where the **characters are the subject** and must
match the in-game models (character select, with a clay look pass; see
`cozy-lookdev-godot-mobile`). For pure backdrops the owner preferred the painterly generated look
over a low-poly scripted set. Ask the owner for a purpose-made plate before modelling a backdrop.

## Making painted plates feel alive (cheap)

PolyDock 0.9.4, `ui/kit/ambient.gd` + `backdrop.gd`, 2 draw calls total:
- Ken Burns drift: 3 % zoom over 10 s, ping-pong.
- One or two light sources that breathe/flicker (porch lamp, lanterns) as additive sprites placed
  in picture coordinates (map picture → screen through the same cover-fit transform).
- A few drifting leaves or dust motes in window light; soft vignette.
- Cover-fit choice per aspect: decide the crop anchor so the subjects stay whole on 3:2
  (title crops from the left; all four animals stay in frame).

## Asking the owner for plates

- One plate per screen, painted for that screen: **no text, no buttons, no characters that code
  will draw**, empty space where UI goes, same style as the concepts.
- Target ≥ 2560 px wide from the generator, then Real-ESRGAN 4x (`realesrgan-ncnn-vulkan -s 4`,
  or the Python package) and downscale to the largest screen; keep the original under
  `art-src/<game>/.../bg_src/`.
- Save the owner's file in `docs/design/references/` or `concept-art/` the same hour, and in the
  game folder if shipped.

## Checklist before shipping any image-derived UI art

- [ ] Upscale factor of every element ≤ 1.0x at the largest target resolution (compute it; see
      `game-qa-agents` `scripts/upscale_audit.py`).
- [ ] No element cut from a painting with a mask you have not inspected at 200 % on magenta.
- [ ] No 9-slice centre stretched > 2x.
- [ ] No inpainted plate where a removed subject left a ghost.
- [ ] Every visible control works; nothing says "coming soon".
