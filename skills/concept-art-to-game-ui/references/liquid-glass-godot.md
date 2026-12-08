# Liquid Glass (iOS 26 style) in Godot 4.7, Mobile renderer

Use when an owner asks for Apple's Liquid Glass language in a Godot UI (PolyDock platform shell
and phone controller). The owner's request overrides any generic "no glassmorphism" rule; the
work is to make it cheap, legible and restrained. Code: [`../scripts/godot/glass/`](../scripts/godot/glass/).

Sources the PolyDock version followed: Apple "Adopting Liquid Glass", HIG Materials, "Applying
Liquid Glass to custom views", and the shader of `Kyant0/AndroidLiquidGlass` (rounded-rect SDF,
circle-profile bevel → refraction, highlight from dot(normal, light), vibrancy ≈ saturation 1.5).

## Shader approach (one `canvas_item` shader for every glass element)

1. **Backdrop:** `uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;`.
   Godot copies the back buffer **once per frame** at the first item that reads the screen and
   builds a Gaussian mip chain. No SubViewport, no `BackBufferCopy` needed for one layer.
2. **Blur:** `textureLod(screen_tex, uv, lod)` with `lod = log2(blur_px_on_screen * 0.9)`; 4
   jittered taps at ±0.35 blur radius hide mip blocks on small controls, 1 tap half a level
   higher on big sheets (the dark fill hides blocks).
3. **Lens:** rounded-rect SDF in the Control's local px, normal by central difference, convex
   cap `1 - sqrt(1 - (1 - t)²)` inside an 18–20 px bezel, `uv = SCREEN_UV - n * (1 - cap) *
   refraction * uv_per_px`. Convert local px to screen UV with `dFdx/dFdy` so canvas stretch,
   HiDPI and scale tweens all work.
4. **Vibrancy / fill:** saturate 1.5–1.6, multiply brightness 0.8–0.86, then mix the variant's
   fill colour. Clear glass samples mip 6 under itself and goes darker over bright art (adaptive
   dim).
5. **Rim:** 1 px conic highlight strongest toward the light (≤ 42 % white), faint opposite lobe,
   inset top line 16 %, bottom 6 %, a soft sheen spot toward the light, soft drop shadow
   outside the shape (draw rect grown 48 px).
6. **Light direction:** one shared vector for every panel: `Input.get_gravity()` on devices
   (tilt the phone and the rims move), the pointer on desktop. Angles only; never integrate the
   accelerometer.
7. **Morph:** two shapes in one shader with a smooth-min union (`blend_k` peaks mid-way) gives the
   liquid bridge when a tab bar flows into a button; otherwise tween position/size/radius of one
   glass node with a spring and fade its content.

## Cost (measured)

Honor phone, Snapdragon 8 Elite, 1272x2800 (3.56 MP), 120 Hz, bench with the backdrop moving and
a morph running (`viewport_set_measure_render_time`, 1.5 s settle, 4 s window):

| Glass elements | Glass area | GPU avg / p95 | Frame |
| --- | --- | --- | --- |
| 0 | 0 | 1.67 / 1.69 ms | 8.31 ms |
| 2 round buttons | 0.03 MP | 3.36 / 3.70 ms | 8.32 ms |
| 4 (+ pill, chip) | 0.12 MP | 3.51 / 3.88 ms | 8.32 ms |
| 6 (+ tab bar morph, sheet) | 0.88 MP | 2.95 / 3.04 ms | 8.32 ms |

- **The first element pays ~1.3–1.7 ms** (full-screen copy + mip chain); each further element is
  nearly free (< 0.1–0.2 ms, inside DVFS noise). Clear vs regular, and 3-tap dispersion, made no
  measurable difference. 120 FPS held in every case.
- Draw calls grow (each panel has its own material, labels break batches): use one shared
  material per variant + `instance uniform` for size when it matters.
- Not yet measured at tablet resolution (6.8 MP, slower GPU): the fixed cost scales with pixels;
  estimate 3–5 ms, which collides with a 3D match budget. Measure there before using glass over
  gameplay.

## Budget rules

- **≤ 6 glass elements per screen**, total area ≤ ~25 % of the screen, **≤ 3 with lens**.
- **No glass on glass.** The single back-buffer copy means a top element cannot see the one
  under it; a second `BackBufferCopy` layer pays the fixed cost again. Inside sheets use fills,
  not glass. For adjacent buttons use a shape union in one shader.
- **No glass over the running 3D match.** Platform chips over gameplay are fills (no screen
  read). Glass returns on paused overlays (the game viewport is frozen there).
- Fallback tiers: (1) fixed low LOD, no dispersion, no adaptive tap; (2) "static glass": blur
  the (static) background once into a texture when the screen opens and read that instead of
  the screen texture; (3) StyleBox translucent fill + highlight line, no refraction.

## Dark graphite tuning (measured from the owner's refs)

The first glass pass was "too white". The owner sent macOS Control Center and Letterboxd on
iOS 26 as the brightness reference. Measured from the screenshots and applied:

| Ref measurement | Value used |
| --- | --- |
| Control Center tile rgb(47,47,50) on rgb(23,24,26) ≈ rgba(60,60,64,.7) + strong blur | clear controls rgba(38,38,43,.46 → .64 over bright art), blur 10 px; regular rgba(40,40,45,.66), blur 22 px; brightness .78–.86 |
| Rim = thin light line, brighter top-left (+25–30 L ≈ 12 % white), fading around | conic rim max 42 % (was 95 %), 1 px; inset top 16 %, bottom 6 %; sheen 35 % (was 80 %) |
| White only for ON / selected / the one primary button; primary is grey-white with a gradient + soft shadow | primary pill #F6F6F7 → #DADADF + shadow; nothing else has a white fill |
| Secondary buttons = dark glass capsules with icons | rgba(255,255,255,.07) fill + top light line (fill, not glass) |
| Sheets/panels graphite, content colour seeps through | art tint 34 % over graphite rgba(26–34,…,.62–.78), blur 34 px; more opaque when expanded |
| Tab bar / segmented: dark rail, selected slot a brighter glass blob | knob rgba(255,255,255,.13) + light line |

Lesson: when the owner says a colour/brightness is wrong, ask for (or find) a reference product
and **measure pixel values from it**; do not guess a new value.

## Liquid Glass rules that carried over to the build

- Glass is the floating **control/navigation layer**; content (game art) runs edge to edge under
  it. Extend art under sheets with a pre-baked mirrored + blurred band (never blur at runtime).
- Variants: **clear** (small controls over art: back, more, play), **regular** (bars, chips, code
  field, toasts), **sheet** (inset panels, tinted by the art, more opaque when expanded),
  **prominent** (QR, +, special move).
- Concentric shapes: screen radius → sheet inset 8/16 px → sheet radius → rows 22–28; buttons,
  bars and chips are capsules.
- Tab bar floats, shrinks to one capsule on scroll down, grows back on scroll up or tap.
- Accessibility: reduce transparency → opaque fills; increase contrast → thicker rim, more dim;
  reduce motion → no morph, no light-follow.

## Motion ("alive" pass)

| Thing | Value |
| --- | --- |
| Default spring | response 0.45 s, damping 0.8 (iOS-style) |
| Release / pop spring | response 0.4 s, damping 0.62 |
| Press | scale 0.96 + brighten, light haptic; release springs back with ~0.3 % overshoot |
| Stagger | 45 ms between items entering |
| Sheet drag | rubber band past the ends, spring to detents (half / full), release velocity carried in, tap grabber toggles |
| Shared element | library card → detail hero (sheet follows 110 ms later, glass buttons pop in); character card → big idle view; "me" avatar flies lobby → menu → picker → pad |
| Living art | Ken Burns 24 s on hero art; parallax ≤ 9 px from the same light vector as the rims; 3–5 drifting leaves in outdoor scenes only |
| Real game motion | muted trailer autoplays after 1.4 s on the detail screen; character cards play the real model's idle loop |
| Choreography | join = spring pop + one ring pulse; ready tick draws itself; start button breathes when the room is full; room code rolls like an odometer; stats count up; skeleton shimmer 1.3 s while searching |
| Reduced motion | fade only; numbers show final values at once |

Godot mapping: an analytic damped spring (`scripts/godot/glass/spring.gd`) drives Tweens via
`tween_method` so motion is deterministic and testable; sheet drag uses the same spring with the
release velocity (`sheet_drag.gd`). Shared element: reparent a ghost to an overlay `CanvasLayer`
and spring it from `get_global_rect()` of the source to the target. Ken Burns: tween `scale`/
`position` of the hero `TextureRect`. Leaves: `GPUParticles2D` 4–6 particles (`CPUParticles2D` on
weak devices).

## Engine-side gotchas met while building

- CSS line-height with a fallback font: for Thai the fallback face (Plex Looped) sets the line
  box, so split the half-leading (`FontVariation` `SPACING_TOP/BOTTOM`) on both the Latin primary
  and the Thai fallback, or Thai lines sit off-centre in capsules.
- Labels measure with the default font until they are in the tree: compute widths with the real
  font (`font.get_string_size`) before sizing capsules.
- Big sheets: one blurred sample at mip + 0.5 instead of 4 taps (cheaper, no visible blocks
  under the dark fill).
- Count live glass panels (static counter on enter/exit tree) and assert the budget in a test.
