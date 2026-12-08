# Slicing pipeline: painting → sprites, plates and a layout manifest

Reference implementation: `PolyDock: art-src/tennis_brothers/ui_slices/slice_concepts.py`
(733 lines, project-specific). Generic, spec-driven version: `scripts/slice_ui.py`.

> **Use only when the painting has the pixels** (every element ≤ 1.0x on the largest target
> screen). PolyDock's slices from 1376x768 AI concepts were all replaced after QA3: cut legs from
> a single "feet line" mask, floating 90 px heads drawn at 168 px, inpainting ghosts, 9-slice
> centres stretched up to 13x. See [`concept-art-as-reference.md`](concept-art-as-reference.md)
> for the rebuild route; the recipes below still serve high-res art and one-off plates.

## Contents
1. Environment and determinism
2. Measuring rects
3. GrabCut from a rect (buttons, planks, icons)
4. GrabCut with seeds (characters, overlapping subjects)
5. Mask hygiene
6. Sprite crop + feathered alpha
7. Glow / focus sprite
8. Clean plates (remove what code will draw)
9. Text removal on wood, stone, panels
10. Recolor per player slot
11. Building missing assets from the painting
12. Extended background for other aspects
13. The layout manifest
14. Re-slicing when the owner changes the concept

## 1. Environment and determinism

```bash
uv venv /tmp/uivenv
uv pip install --python /tmp/uivenv/bin/python numpy pillow opencv-contrib-python-headless
/tmp/uivenv/bin/python scripts/slice_ui.py spec.json
```

- `opencv-contrib` is needed for `cv2.xphoto.inpaint` (FSR). Plain `opencv-python` works with the
  `telea` fallback.
- Call `cv2.setRNGSeed(7)` once before any GrabCut: masks become identical between runs with the
  same library versions. Write the versions in the script docstring (PolyDock: Python 3.14,
  opencv-contrib-python-headless 5.1.0, numpy 2.5.5, pillow 13.0.0).
- Never edit outputs by hand. If a mask is wrong, fix the spec (rect, seeds, core rect) and re-run.
- Keep scratch outputs in `/tmp`; the harness may block `rm -rf`, so the script overwrites files
  instead of clearing folders.

## 2. Measuring rects

- Open the concept at 100 % in any viewer that shows pixel coordinates; measure in concept px.
- For each interactive element record two rects:
  - **grabcut rect**: generous box containing the whole painted object incl. leaves/ornaments.
  - **core rect** `(x0, y0, x1, y1, r)`: the solid plank/button body with corner radius. It is
    the hit area and the clamp for the mask.
- For repeated elements (roster tiles) measure one and derive the rest from a pitch:
  PolyDock tiles `TILE_CX = 621 + (i - 3) * 137.75`, `TILE_CY = 565`.
- Note per-element exceptions in the spec, not in code branches, where possible
  (PolyDock: the green QUICK MATCH plank keeps its leaves: `mask | core`; others are clamped).

## 3. GrabCut from a rect

```python
mask = np.zeros(img.shape[:2], np.uint8)
bgd = np.zeros((1, 65)); fgd = np.zeros((1, 65))
cv2.grabCut(img, mask, (x0, y0, x1 - x0, y1 - y0), bgd, fgd, 8, cv2.GC_INIT_WITH_RECT)
fg = np.where((mask == 1) | (mask == 3), 255, 0).astype(np.uint8)
```

Clamp against the core so the sprite is never smaller than the button and never grabs the
background next to it:

```python
core = rounded_rect(shape, x0, y0, x1, y1, r)
m = (fg & cv2.dilate(core, np.ones((7, 7), np.uint8))) | core      # clamp
m = clean_mask(m, min_area=300, hole=500)
```

Use `mode: "union"` (`fg | core`) when the painting has ornaments that must come along (leaves
sticking out of a plank).

## 4. GrabCut with seeds

When subjects overlap other painted things (a character standing on a stump in front of a wall),
rect mode bleeds. Initialise a full mask:

```python
mask = np.full((H, W), cv2.GC_BGD, np.uint8)
mask[y0:y1, x0:x1] = cv2.GC_PR_FGD          # probable foreground box
mask[feet_y:, :] = cv2.GC_BGD               # everything under the feet is the stump
cv2.ellipse(mask, (cx, cy), (ax, ay), angle, 0, 360, cv2.GC_FGD, -1)   # head: sure FG
cv2.line(mask, p0, p1, cv2.GC_FGD, 9)       # racket handle: sure FG
cv2.fillPoly(mask, [poly], cv2.GC_BGD)      # gap between arm and body: sure BG
cv2.grabCut(img, mask, None, bgd, fgd, 10, cv2.GC_INIT_WITH_MASK)
```

Then cut at the feet line again, clean, and open with a 3x3 kernel. Record the **feet anchor**
(mean x of the bottom 14 px rows, max y) relative to the sprite so code can stand any character
on any stump: PolyDock `layout["select"]["animals"][id]["feet"]` and `slot_feet`.

Dark legs/tails often fail GrabCut: cover them with an explicit rectangle in the erase mask.

## 5. Mask hygiene (`clean_mask`)

1. Connected components: keep the largest plus any component above `min_area` (300 px typical).
2. Invert, components again: fill holes below `hole` px (400–500 for buttons; 6000 for a tile
   frame where the whole interior must be kept).
3. Optional `MORPH_OPEN` 3x3 to drop hairline bridges.

## 6. Sprite crop + feathered alpha

```python
ys, xs = np.where(mask > 0)
x0, y0 = xs.min() - pad, ys.min() - pad     # pad = 2
a = cv2.GaussianBlur(mask_crop.astype(np.float32), (0, 0), 0.8)
a = np.minimum(a, cv2.dilate(mask_crop, np.ones((3, 3), np.uint8)))   # no halo beyond 1 px
bgra = np.dstack([img_crop, a])
rect = (x0, y0, w, h)                       # concept px -> manifest
```

Feather 0.6–0.8 px for painted outlines; more makes edges look blurry next to the background.

## 7. Glow / focus sprite

White, from the alpha: pad by `m = grow + 3 * blur`, dilate with an ellipse of `2*grow+1`,
Gaussian blur, normalise. PolyDock: grow 10 (8 for small square icons), blur 6.0, margin stored as
`glow_margin`. Tint it at runtime (warm `#ffe673`-ish) and animate alpha; keep the sprite itself
untouched so idle state stays pixel-identical.

## 8. Clean plates

Goal: a background that does not contain what code will draw (characters on stumps, P1/CPU tags,
labels with per-slot text).

Priority order:
1. **Sibling painting of the same room.** AI concept sets often include the same scene with
   different occupants (PolyDock: `character-select.png` 1P vs `character-select-4p.png`). Take
   pixels from the sibling wherever the sibling is not itself occupied
   (`take = erase & ~occupied_in_sibling`).
2. **Inpaint the rest.** `cv2.xphoto.inpaint(img, ~mask, out, INPAINT_FSR_FAST)` (note the inverted
   mask: xphoto wants valid pixels = 255). Fallback `cv2.inpaint(img, mask, 5, cv2.INPAINT_TELEA)`.
3. **Hide the repair.** Blend a sigma-3 blurred copy over the inpainted area with a sigma-4 soft
   mask; blur 1.5 px along the seam between the two paintings (`MORPH_GRADIENT` 5x5).

Erase masks: convex hull of each subject mask dilated 11 px, cut at the floor line.

## 9. Text removal

- Detect lettering: cream text = luminance > 150–175 and saturation < 120, dilated 7x7; add the dark
  outline (luminance < 62) restricted to the band where letters are.
- **Wood/planks:** fill masked pixels with the horizontal average of unmasked ones in a widening
  window (121 → 241 → 481 px, accept where the valid fraction > 0.08), fallback the plank median,
  then blur 0.6 px. Grain direction is horizontal, so the fill looks like wood, not smudge.
- **Panels (HUD plaque):** same with a 81 x 3 box (`_hfill`).
- **Small label swaps** (the painting wrote the animal name where you need "POWER"): inpaint the
  old word, paste a feathered patch of the right word from another slot (feather 4 px).
- **Stretchable plank:** replace the text strip with a resized text-free strip, keep end caps,
  store cap widths for a NinePatchRect (PolyDock toast plank: `caps`, patch margins 30 top/bottom).

## 10. Recolor per player slot

Make one clean frame (the painting's P1 or CPU frame), then produce P1–P4 by matching each slot's
painted color:

```python
hsv_b = cv2.cvtColor(base, cv2.COLOR_BGR2HSV).astype(np.float32)
colored = (alpha > 200) & (hsv_b[..., 1] > 90)                    # only the colored paint
ang_t = circular_mean(target_h[sel]); ang_b = circular_mean(hsv_b[..., 0][colored])
hsv_b[..., 0] = np.where(colored, (hsv_b[..., 0] - ang_b + ang_t) % 180, hsv_b[..., 0])
# S and V: (x - mu_b) / sd_b * sd_t + mu_t on colored pixels
```

Hue is circular (OpenCV H is 0..180): average as angles. If the platform has official slot colors
(PolyDock SDK `PDPlayer.slot_color`), sample those instead of the painting when they disagree, and
tell the owner.

## 11. Building missing assets from the painting

Rule: **never introduce a new visual style for a missing state**; compose it from painted parts.

| Need | PolyDock recipe |
| --- | --- |
| Locked tile | the painted stone tile + padlock cut from the painted rabbit tile |
| Unlocked tile for a character painted as locked | painted wood tile from the 1P image + face crop |
| Mode cards | roster tiles enlarged, interior flattened to the ring's median color, shade gradient |
| Title for a new screen ("SELECT MODE!") | the vine title sign with lettering removed (`title_blank.png`) |
| "Coming soon" toast | blank 4P VERSUS plank (9-slice) + READY! plank leaf clusters (green-only alpha) |
| Portraits of characters the HUD painting lacks | roster head (GrabCut on tile) on the HUD disc's slate color; `_bot` = S x0.12, V x0.85 + 10 |
| Portrait batching | `portraits_atlas.png`, row 0 normal, row 1 bot, cell 92 px |
| Stat bar track/fill, paw, star icons | cropped from one slot, alpha from red-channel thresholds |
| Out-of-focus room behind cards | the clean plate blurred sigma 7, x0.72 |

## 12. Extended background

```python
refl = cv2.copyMakeBorder(img, MY, MY, MX, MX, cv2.BORDER_REPLICATE).astype(np.float32)
d = distance_outside_painting(refl.shape)           # 0 inside
out = refl.copy()
for sigma, start in ((5, 0), (12, 10), (26, 32), (45, 75)):
    t = clip((d - start) / (start * 0.8 + 6), 0, 1)
    out = out * (1 - t) + blur(refl, sigma) * t
out *= 1 - clip((d - 40) / 300, 0, 1) * 0.22         # gentle vignette
out[MY:MY + H, MX:MX + W] = img                      # original pixels untouched
```

- Use `BORDER_REPLICATE`: mirroring copies painted buttons into the margin as ghosts.
- Margins: enough for the widest/tallest target. 1376x768 on 3:2 needs ≈ 80 concept px top and
  bottom; PolyDock used 240 x 200 to cover 4:3 and ultrawide too.
- Save backgrounds as JPG (quality 92+); sprites as PNG with alpha. Enable VRAM compression on
  imports for mobile (done in the PolyDock review fixes).

## 13. The layout manifest

Every coordinate the code needs is written by the generator, in concept px:

```gdscript
extends RefCounted
## GENERATED by art-src/.../slice_concepts.py — do not edit by hand.
const CONCEPT_SIZE := Vector2(1376, 768)
const BG_MARGIN := Vector2(240, 200)
const MENU := {"quick": {"rect": Rect2(...), "glow_margin": 28, "hit": Rect2(...)}, ...}
const SELECT := {...}
const HUD := {"portrait_cell": 92, "portrait_order": [...], "plaque": {...}, "meter": {...}}
```

`scripts/slice_ui.py` writes JSON plus an optional GDScript const file with the same shape
(tuples of 4 ints → `Rect2`, of 2 → `Vector2`). Code never contains a magic coordinate that the
painting defines; hand-tuned runtime positions (toast anchor, HUD lanes) are named constants
with a comment pointing at the QA item that set them.

## 14. Re-slicing when the concept changes

1. Drop the new image next to the old one in the dated concept folder (keep the old).
2. Re-measure only elements whose position moved (overlay old and new at 50 % to see).
3. Re-run the generator; diff the manifest (`git diff` on the generated file is the change list).
4. Re-run captures + `compare_ui.py`; send to the reviewer with the new concept.
