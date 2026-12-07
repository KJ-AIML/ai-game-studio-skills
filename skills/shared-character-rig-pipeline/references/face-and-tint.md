# Painted-face expressions and slot-colour tint

## Face sprite sheet (Method A from the owner spec)

Layout: 4×4 cells (512 px each → 2048 sheet for painted faces; 256 px for drawn faces). Cell index
`i` = column `i % 4`, row `i // 4` from the top-left: 0 Neutral, 1 Blink, 2 Happy, 3 Determined,
4 Surprised (11 cells spare for more). Godot: `uv_offset = Vector2(i & 3, i >> 2) * 0.25`.

`make_face_sheet.py animals/<id>.json out/<id>_face.png`, `face.mode = "painted"`:
- Crop `face.rect` (albedo pixels, y down; start from `face_island.json` →
  `face_rect_px_2048_ydown`, tighten around eyes + mouth).
- Feature ellipses from `eye_L/eye_R/eye_size/mouth/mouth_w/mouth_h`. **image left = character's
  right** (`eye_R` has the smaller x).
- `clean` = features inpainted (ring-colour seed + 60 Gaussian diffusion passes).
- Neutral = original pixels. Blink = arcs. Happy = closed-eye arcs + open mouth (`mouth_in`,
  `tongue`). Determined = slanted brows + flat mouth, or `determined_style: "squint"` (> < eyes,
  pursed mouth: the otter/fox sheets showed Curiosity/Focused). Surprised = painted eyes scaled 1.18 +
  small O mouth + raised brows, or `surprised_eyes: "drawn"` (round white eyes with pupils) for
  slit-eyed animals (capybara). `neutral_for: ["Determined"]` reuses Neutral when the turnaround has
  no such expression.
- All strokes in the painting's own `ink` colour, supersampled 3× then downsampled and blurred 1 px
  so they match the brush softness.
- Alpha = feathered feature mask (7 px): the decal only covers eyes, brows and mouth; the rest of the
  face is the body albedo. Transparent texels carry the ink colour so mip/bilinear never darkens.

Decal mesh (`build_character.py`): faces whose UV centre lies in `face.rect`, normal.y < −0.2 and
near a feature ellipse (less overdraw), offset 1.5 mm, UVs remapped into cell 0
(`(px − x0)/(x1 − x0) × 0.25`), body weights copied. Separate material = face sheet.
PolyDock face decals: 196–499 tris.

Godot: `toon_cutout.gdshader` (alpha scissor 0.5, **no mipmaps on the alpha**, or the eyes fade below
the cut at distance; double-sided), shadows off. Blink every 2.2–5 s for 0.12 s; Determined during
swings (0.5 s), Happy for Victory, Surprised for 0.6 s on a miss.

## Slot tint (one garment takes the player colour)

Owner rule: several players may pick the same animal, so one identifying garment shows the slot
colour (PolyDock: red panda headband + bandana, capybara cap, otter neckerchief, fox hoodie). The
mask is the product of two cheap signals:

1. **Region** (geometry): vertex colour R = 1 inside `tint_regions` boxes
   `[x0, x1, y0, y1, z0, z1]` (world, rest pose), minus `tint_exclude` boxes (capybara ears, fox
   mittens). Separate garment objects listed in `tint_objects` / headband / scarf are 1 everywhere.
2. **Cloth texels** (paint): albedo alpha = 1 − cloth, from a hue gate on the albedo:
   - `tint_hue_rg: [lo, hi]` → cloth where R/G ∈ [lo, hi] and R > 0.25 (red panda 2.05–2.45,
     capybara 1.45–1.62). Good for red/orange cloth on warm fur.
   - `tint_hsv: [h0, h1, s_min]` → soft hue window (±4°) × saturation ≥ s_min × value > 0.2
     (otter 26–58° / 0.36, fox 196–226° / 0.33). Needed when an R/G ratio can't separate cloth
     from fur (yellow vs brown) or for blue.

Shader (`soft_toon.gdshader` from `cozy-lookdev-godot-mobile`, `use_tint_mask` true only if the mesh has a colour array):
```glsl
float m = clamp(COLOR.r, 0.0, 1.0) * (1.0 - tex.a);
float luma = dot(base, vec3(0.2126, 0.7152, 0.0722));
vec3 tinted = tint_color.rgb * clamp(luma / tint_ref_luma, 0.35, 1.6);   // tint_ref_luma 0.19
base = mix(base, tinted, m);
```
Painted folds/AO survive because the tint is scaled by the painted luma. **Link the image alpha to
the BSDF Alpha** in Blender or the glTF exporter writes an RGB texture and the mask is lost.
Verify with a four-slot render (`docs/design/art-tests/<id>_ingame_four_slots.png`).

`paint_out: [{box, max_luma, color}]` repaints texels darker than `max_luma` on faces fully inside
the box: baked tail shadow between the otter's legs (`#5E3A2C`), dark tail streaks behind the fox's
legs (`#DDE6EE`). `face.erase` ellipses do a harmonic (Jacobi, 900 iterations) fill for painted
features that must disappear (drawn-face mode).
