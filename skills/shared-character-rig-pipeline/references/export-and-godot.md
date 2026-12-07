# Export, import and the Godot avatar

## Blender export (`build_character.py`)

Before export: Triangulate modifier (`keep_custom_normals=True`), armature modifier first, every part
parented to the rig, `bx_audit.deliverable([body], "game")`.

```python
GLB_KW = dict(export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
              export_tangents=True, export_animations=True, export_animation_mode="ACTIONS",
              export_skins=True, export_def_bones=False, export_optimize_animation_size=False,
              export_force_sampling=True, export_frame_step=1, export_anim_single_armature=True,
              export_reset_pose_bones=True, export_morph=False,
              export_vertex_color="ACTIVE", export_all_vertex_colors=False)
```
- `ACTIONS` exports every action (fake users) as a separate animation.
- `export_def_bones=False`: keep `Root` and `Racket_Socket_R` (non-deform) in the skeleton.
- Force sampling + no size optimisation: every frame keyed, so FK sampling in Godot is exact.
- Active vertex colour = the tint region mask. Racket: same options without animations, skins and
  vertex colours, exported once (`racket.export_shared`).

## Godot import (`.glb.import`)

`animation/fps=30`, `animation/remove_immutable_tracks=true` (drops constant tracks; bones a clip
doesn't move fall back to RESET because `AnimationPlayer.deterministic = true`),
`animation/trimming=false`, `animation/import_rest_as_RESET=false`, `meshes/ensure_tangents=true`,
`meshes/generate_lods=true`, `gltf/embedded_image_handling=1` (extract textures). Extracted textures
(`<id>_<id>_albedo.png`, `<id>_<id>_face.png`): `compress/mode=2` (VRAM compressed), mipmaps on,
`detect_3d/compress_to=1`. No per-clip import slices: loop modes are set in code.

## Avatar node structure (`scripts/godot/avatar_reference.gd`, read-only reference)

```
Avatar (Node3D, rotated 180° on the far side)
  Yaw (Node3D, turns into the run, scaled by display scale)
    <glb root> (rotated PI: glTF faces +Z, avatar forward is -Z; scale.x < 0 for left-handed)
      Skeleton3D
        Body (soft_toon + next_pass outline)   Face (toon_cutout, uv_offset per expression)
        RacketSocket (BoneAttachment3D: Racket_Socket_R) → racket.glb
        LegLayer (SkeletonModifier3D)
      AnimationPlayer
  Marker (world-aligned ring + badge in slot colour)
```

Load: `var path := CHAR_DIR + animal_id + ".glb"`; `ResourceLoader.exists(path)` → instantiate,
require `Body`, `Skeleton3D`, `AnimationPlayer`, else `push_warning` + capsule fallback. Model scale
= `DISPLAY_HEIGHT (1.8) / body AABB height` (characters are authored 1.0–1.2 m, drawn larger than life
for a broadcast camera ~27 m away). Left-handed = negative x scale + forehand/backhand swap.

On load: `playback_default_blend_time = 0.12`, `deterministic = true`, `LOOPS` clips →
`LOOP_LINEAR`, random seek in Idle so players don't bob in sync.

## Materials

`_toon(src, cutout)` builds a `ShaderMaterial` from the imported albedo:
`light_ramp` (GradientTexture1D 0.0→0.74, 0.42→0.74, 0.55→0.95, 1.0→1.0: a soft second tone only,
the painting already contains its shading), `paint_noise` 0.05, `rim_strength 0.6`,
`rim_width 0.3`, `shadow_tint (0.95, 0.62, 0.60)` at 0.15, `albedo_variation 0`,
`exposure 1.2`, `fill 0.75` (unlit share so shadow sides stay readable, darkest tones ~80 luma like
the concept). Files: `soft_toon.gdshader` (character block on), `toon_light.gdshaderinc` (custom
`light()` ramp; Mobile + Forward+) and `outline.gdshader` (inverted hull, width per view depth,
`cull_front`, needs smooth normals) from `cozy-lookdev-godot-mobile/scripts/shaders/`; this skill's
`scripts/godot/toon_cutout.gdshader` for face and strings. All assume `res://render/shaders/`.

Outline policy: `next_pass` on the body only (face decal and racket stay clean). On tablet tiers only
near avatars get the hull; far ones set `ink_rim 0.9` in the body shader (silhouette darkening in the
same pass). 232k → 194k primitives in the 2v2 scene. Shadows can be switched off per avatar.

## Run rate (no foot slide at any size)

```gdscript
func _run_rate(speed: float) -> float:
    var sc := absf(_skel.global_transform.basis.get_scale().y)    # display x far-side x model scale
    return clampf(speed / maxf(_stride * sc, 0.05), 0.5, RUN_MAX_TIMESCALE)   # 4.4
```
`_stride` = planted-foot speed of Run_Forward in skeleton units/s, measured once per animal by FK
(`_fk(anim, t, bone)` composes rest + track interpolation up the parent chain, no AnimationMixer,
works headless): sample 72 steps, planted = the lower foot within 4 mm of the minimum height, take
the median of its z speed. Backpedal plays the run reversed (negative rate) while facing the net.
The first bug was `RUN_CLIP_SPEED × model_scale` ignoring the display scale: always use the skeleton's
world scale.

## Layered legs (`LegLayer extends SkeletonModifier3D`)

While moving and a swing/emote plays, the layer writes Run_Forward Thigh/Shin/Foot rotations at its
own clock (`time += delta * rate`), blended by `influence` (ramps at 30/s). `leg_yaw` turns the legs
toward the motion line (±100°); for strokes `own_pelvis = true` keeps the clip's pelvis (hip turn
and height define the racket path) and measures the yaw against it; for emotes the run's pelvis bob is
used and the spine counter-rotates. When a stroke ends while still running, hand the layer's time
back to the main player so the cycle phase doesn't jump. Jump smash: no leg layer.

## Swing timing and the contact API

- `CONTACT_S` = {Forehand 6/30, Backhand 6/30, Serve_Jump 20/30}; `LOADED_S` = {3/30, 3/30, 12/30}.
- `expect_ball(side, eta, contact)` starts the windup `WINDUP_S 0.28 s` before contact
  (`play_section(clip, 0, load_t, blend, load_t / WINDUP_S)`) and holds the loaded pose;
  `contact.y ≥ 1.55 m` → jump smash.
- `play_swing(side, power, smash)` is called when the hit is decided: start at
  `contact − SWING_LEAD_S (1/30)` at speed `1 + 0.3·power`; smash: start from the loaded frame (if
  held) or the crouch (6/30) at `rush = (contact − start) / SMASH_RUSH_S (0.16)`, back to normal speed
  after contact. Blend time `min(0.06, 0.5 × time-to-contact)` or the contact frame is still part
  idle. `reset_section()` before `play()` or a running windup section swallows it. After `seek()` the
  player doesn't advance for one frame: add that frame back next tick (`_seek_catchup`).
- The body turns to face the net by the contact frame (contact offsets assume it); steering resumes
  after contact.
- Gameplay API: `contact_offset(side, smash)` (racket head at contact, model space from FK, ×
  current transform), `stand_point_for(contact, side)` = contact − offset, `contact_delay(power,
  smash)` (seconds until contact: `SWING_LEAD_S / (1 + 0.3 power)` or `SMASH_RUSH_S`),
  `racket_head_world_pos()` (`RACKET_HEAD = (0, 0.28, 0)` in socket space) so the ball is launched
  from the actual head, `is_stepping()` for QA.
- Only a high ball or an explicit special jumps; full power on a low ball stays a groundstroke.
