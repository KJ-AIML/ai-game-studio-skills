# Graphics QA: asset inventory, upscale factors, 200 % crops, fake-UI audit

Use when the owner says the UI or art "looks blurry", "cut out", "fake", or before shipping any
screen built from concept paintings. Worked example: PolyDock QA3
(`docs/qa/2026-12-08-qa3-graphics.md`, Tennis Brothers 0.8.2): 21 findings (2 blockers, 9
major), which drove a full crisp rebuild of the 2D UI and a 3D character select.

The QA agent does not build the UI and does not edit game code. It writes throwaway capture
scenes under the debug folder (do not commit them) and a report under `docs/qa/`.

## 1. Captures

- Run windowed (headless has no GPU) at **1920x1080 and 2560x1600**, plus the real device once.
  Compute 3200x2136 (tablet) and 3840x2160 (4K) from code when the screen is larger than the
  Mac's. Warn the owner first: windows will pop up on their screen.
- Capture every screen and every state: title, toasts, each player count of a select screen,
  locked items, every HUD call, results. Use the existing capture scenes; add throwaway ones
  for states they miss (and report capture-tool bugs as Info findings).
- Evidence layout: `docs/qa/<date>-qa<N>-graphics/r1920/`, `r2560/` (JPG q84 for full screens),
  `crops/` (PNG, lossless).

## 2. Asset inventory with upscale factors

One table row per visible asset, per screen:

| Column | How |
| --- | --- |
| asset path | from the scene/scripts |
| method | **S** sliced from a painting, **P** painted plate (inpainted), **G** generated from a painting (9-slice, hue shift), **3D** mesh/shader, **C** drawn in code, **F** font (MSDF) |
| source px | the texture's pixel size |
| drawn size | in design/concept px (read the code: scale constants, 9-slice margins, `HUD_SCALE`) |
| upscale per resolution | `S x drawn / source`, `S = min(W / design_w, H / design_h)` for a stretched stage; also note `scaling_3d_scale` for 3D (0.67 → 1.49x bilinear for the whole 3D image) |

`scripts/upscale_audit.py spec.json` prints the table with SOFT (> 1.0x) and BROKEN (> 1.5x)
marks. PolyDock numbers: stage S = 1.395 / 1.860 / 2.326 / 2.791 at 1080p / 2560x1600 /
3200x2136 / 4K; every sliced element ≥ 1.40x even at 1080p; locked heads 2.60–5.21x; HUD plaque
1.95–3.91x; 9-slice card centre up to 13x vertical at 2560. Code-drawn UI and MSDF text: sharp
everywhere. Note whether a higher-res source exists; for AI concepts it usually does not, which
rules out "re-export at 2x" and leaves rebuild (code / 3D) or new plates.

Also record downscale aliasing (texture drawn < 0.5x without mipmaps) and textures that nothing
references (delete candidates).

## 3. 200 % crops

`scripts/crop_zoom.py src out x y w h 2` (nearest-neighbour, shows real pixels). Crop where
problems hide: feet and contact with the ground, edges of cut-outs over a contrasting plate,
9-slice centres and seams, small icons, text over art, the boundary between a painted plate and
code-drawn UI. Inspect sliced sprites on **magenta** at 4x to see missing limbs and halos.

Findings these crops produced in PolyDock: every select animal missing a leg or foot (a single
"feet line" mask), stump wood between legs, locked animals as floating heads, inpainting ghosts
of removed characters in the plates, leaf clusters cut straight with holes, MSDF spikes in
digits, a meter frame with pieces of the court painted inside it.

## 4. Fake-UI audit

Press every visible control on every screen, with touch and with the remote (phones):

- Buttons that only toast "COMING SOON" (PolyDock: 4 of 7 on the title).
- Stats or bars that no gameplay code reads (grep the variable: POWER/SPEED/SKILL were display
  only).
- Controls that do nothing in some input mode (select arrows inert when every player uses a
  phone).
- Placeholder text ("Team vs Team"), stale instructions, mixed sources (sprites from two
  paintings with different scale and light on one screen), bots in a colour that reads as a
  player.
- UI covering the characters at key moments (countdown signs over faces, results over the
  winners).

Each is a finding with a recommendation: hide until real, make it real, or remove.

## 5. Report

Findings use the normal entry format (ID, severity, screen, owner, evidence, cause, fix,
effort S/M/L). End with a routing table and a **rebuild vs keep** section:

- Rebuild in 3D: screens whose subject is the game's 3D characters (select, results, title if the
  owner wants 3D).
- Redraw in code (vector / SDF / 9-slice authored ≥ 3x): boards, signs, planks, cards, toasts,
  meters, frames, icons.
- Hide now: fake buttons and stats.
- Keep: real 3D, code-drawn UI, fonts after fixes, key art shown near its source size.
- "Not tested": device captures, 4K, motion (stills only), screens outside the scope.

After the rebuild, the re-test repeats the same captures and crops at the same resolutions and
puts old and new side by side.
