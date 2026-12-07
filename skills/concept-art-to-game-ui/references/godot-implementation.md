# Godot implementation of a sliced concept UI

Godot 4.x (PolyDock used 4.7.2, Mobile renderer). Generic Control/Theme mechanics live in the
`scenario-godot-ui` skill; this file covers the patterns specific to painted, concept-space UI.

## Contents
1. File layout
2. Stage: concept-space canvas fitted to any aspect
3. Sprite button: painted idle, reactive states
4. Text in the painted style (MSDF)
5. Screens, flow and input routing
6. Phone tilt navigation (anchor + hysteresis)
7. Shared screens: who may do what
8. HUD: layout, scale, caching, signs
9. Portraits and per-slot color
10. Results screen
11. Audio and haptics hooks
12. Tests and capture scenes
13. Pitfalls seen in PolyDock

## 1. File layout (PolyDock `app/cartridges/tennis_brothers/`)

```
ui/
  concept_layout.gd     GENERATED manifest (concept px)
  stage.gd              concept canvas + extended background
  sprite_button.gd      painted button with hover/focus/press/disabled
  ui_kit.gd             font(weight), label(), sounds, cartridge audio bus
  toast.gd              "COMING SOON!" plank (9-slice from painted plank)
  main_menu.gd  mode_select.gd  character_select.gd  results.gd
  art/{menu,mode,select,hud,toast}/   generated sprites, *_glow.png, *_bg.jpg
  fonts/Fredoka.ttf (+ OFL.txt)
flow.gd                 screen state machine, routes SDK input to the active screen
logic/tilt_nav.gd       tilt → discrete steps
logic/select_state.gd   pure state for character select (testable without UI)
scenes/hud.gd           match HUD
```

Keep state in pure `RefCounted` classes (`select_state.gd`, `modes.gd`) so tests drive it without
nodes; screens only render state and forward input.

## 2. Stage

```gdscript
extends Control
const Layout := preload("res://.../ui/concept_layout.gd")
var canvas := Control.new()          # children use concept px
var _bg: TextureRect                 # created only when there is a background (QA2-05)

func _init(background: Texture2D) -> void:
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    canvas.size = Layout.CONCEPT_SIZE
    canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
    if background == null:           # overlay stage (HUD, results): canvas only
        add_child(canvas); return
    var fill := ColorRect.new(); fill.color = Color("#2b1c12")   # painting's darkest tone
    fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(fill)
    add_child(canvas)
    _bg = TextureRect.new(); _bg.texture = background
    _bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    _bg.stretch_mode = TextureRect.STRETCH_SCALE
    _bg.position = -Layout.BG_MARGIN
    _bg.size = Layout.CONCEPT_SIZE + Layout.BG_MARGIN * 2.0
    canvas.add_child(_bg)

func _ready() -> void:
    resized.connect(_fit); _fit()

func _fit() -> void:
    var s := minf(size.x / Layout.CONCEPT_SIZE.x, size.y / Layout.CONCEPT_SIZE.y)
    canvas.scale = Vector2(s, s)
    canvas.position = ((size - Layout.CONCEPT_SIZE * s) * 0.5).round()
```

- Fit (min), never fill (max): the painting must stay whole; the margin is extended art.
- Round the canvas position to whole pixels to keep sprite edges crisp.
- Do not create nodes in member initializers that are only conditionally added: PolyDock QA2-05
  leaked one orphan `TextureRect` per `Stage.new(null)` (2 per match).
- Overlays (HUD, results) use `Stage.new(null)` over the 3D view so they share the same
  coordinates as the painting they came from.

### Aspect bands
On 3:2 (2560x1600 class, PolyDock Pad 7 3200x2136) a 16:9 canvas leaves a band of
`(H - W * 9/16) / 2` px top and bottom (≈ 8 % each). Use it for platform chips (connection,
"hold to pause" hint) so they never cover game art; keep game-owned UI inside the 16:9 canvas.

## 3. Sprite button

Contract: `setup(tex, glow_tex, rect, hit, glow_margin, off_tex = null)`, signal `pressed`,
properties `focused`, `disabled`, `sound`, method `activate()` (same path as a click, used by
phone A).

| State | Visual | Numbers (PolyDock `sprite_button.gd`) |
| --- | --- | --- |
| idle | painted sprite, no modulate | scale 1.0 |
| hover / phone focus | scale up, brighten, warm glow pulsing | 1.07, modulate (1.13, 1.13, 1.1), glow alpha 0.62 + 0.28 sin(5t), glow color (1, 0.9, 0.45) |
| pressed | scale slightly, darken | 1.03, modulate 0.92 |
| activate | flash pop then settle | +0.05 over 0.07 s, back over 0.14 s TRANS_BACK |
| disabled | `off_tex` sprite (stone) if provided; on press: deny sound + shake | 4 swings ±7 px, 0.04 s each |
| lit | `z_index = 1` so the glow overlaps neighbours | |

- `pivot_offset = hit.get_center()` so scale grows from the button body, not the sprite bbox
  (leaves stick out).
- `_has_point()` uses the hit rect grown 4 px: transparent leaves must not steal taps.
- Touch has no hover: on release from `DEVICE_ID_EMULATION`, clear hover.
- Tweens: kill the previous tween before starting a new one (`TRANS_BACK`, `EASE_OUT`, 0.12–0.16 s).

## 4. Text in the painted style

- Choose the closest open-license font to the painted lettering and ship its license
  (PolyDock: Fredoka variable, SIL OFL, `ui/fonts/OFL.txt`).
- Import as MSDF so text in a scaled stage stays sharp:
  `multichannel_signed_distance_field=true`, `msdf_pixel_range=32` (≥ 2x the thickest outline
  you draw), `msdf_size=64` in `Fredoka.ttf.import`.
- Variable weights through `FontVariation.variation_opentype = { wght: 600 }`, cached per weight.
- Painted label style: cream `#fff1d6`, outline `#3b2114` 8–12 px, shadow `(0,0,0,0.35)` offset
  (0, 2) with the same outline size. Live (frequently changing) labels skip the shadow: it doubles
  their draw calls.
- `auto_translate_mode = DISABLED` on names and numbers.
- Fit text: step the size down from max to min until `font.get_string_size(...).x + 6 <= width`
  (PolyDock `hud.gd fit_font_size`).
- Readable color on wood: low-saturation team colors (grey bots) fall back to cream; dark colors
  are lightened 35 % (QA1-15 "GAME!" in grey on wood).

## 5. Screens, flow and input routing

`flow.gd` is a small state machine `MENU → MODE → SELECT → MATCH → RESULTS` with one `_view`
at a time in a `CanvasLayer` (layer 5). Each screen implements the same duck-typed interface:

```gdscript
func nav(player_id: int, dir: int) -> void   # tilt step
func press_a(player_id: int) -> void
func press_b(player_id: int) -> void
```

Routing rules:
- Buttons: pressed edge only; A → `press_a`, B → `press_b`.
- Motion: per-player `TiltNav` → `nav()`. Reset all TiltNavs when the view changes
  (`_tilt.clear()`), so the new screen re-anchors.
- **Swings go only to the match.** Never to menus.
- In a finished match, B returns to the menu.
- Use the screen time productively: warm up the 3D court and thread-load the match scene and
  character models during mode select (PolyDock QA2-06: kick-off 316 → 45 ms).

## 6. Phone tilt navigation

PolyDock `logic/tilt_nav.gd`, from the recentered orientation quaternion (Android
GAME_ROTATION_VECTOR, z up):

```gdscript
const ENTER_DEG := 20.0
const EXIT_DEG := 9.0
const FOLLOW_RATE := 0.8                  # anchor follow while idle, fraction per second
const YAW_FADE := Vector2(0.45, 0.75)     # horizontal length of the phone's top vector

static func steer_deg(q_rel: Quaternion) -> float:
    var q := q_rel.normalized()
    var top := q * Vector3(0, 1, 0)
    var right := q * Vector3(1, 0, 0)
    var horiz := Vector2(top.x, top.y).length()
    var w := clampf((horiz - YAW_FADE.x) / (YAW_FADE.y - YAW_FADE.x), 0.0, 1.0)
    var yaw_left := rad_to_deg(atan2(-top.x, top.y)) if horiz > 1e-4 else 0.0
    var roll_right := rad_to_deg(asin(clampf(-right.z, -1.0, 1.0)))
    return -yaw_left * w + roll_right     # summed: the sign never flips mid-gesture

func feed_deg(s: float, now_ms: int) -> int:
    # first sample after reset() becomes the anchor -> no step
    # held: wait until (s - anchor) * held < EXIT_DEG, then re-arm
    # |s - anchor| >= ENTER_DEG -> step ±1 (once; no auto-repeat)
    # otherwise anchor = lerp(anchor, s, FOLLOW_RATE * dt)
```

Bugs this design fixed (independent review of the first front end): drift that scrolled on its
own, auto-repeat while held, yaw/roll axis switching that flipped direction mid-gesture, and
swing-to-browse double steps. Tests: `tests/test_tilt_nav.gd` (signs, sway while hanging, small
wobble never steps, already-tilted screen open does not step).

Remote UX rules:
- First A on a screen only reveals the highlight (focus starts at -1).
- Haptic tap per step (`TAP`, 0.3, 25 ms) and on refusal (0.4, 40 ms).
- On screens where a phone is required, tell the tablet user how: toast "PICK ON YOUR PHONE /
  TILT + A".

## 7. Shared screens: who may do what

- Character select: each human moves only their own frame; A confirms, B un-confirms; B leaves
  the screen only when nobody is confirmed, or when pressed by P1/host. Bots auto-pick a random
  unlocked character and show a BOT tag. READY! glows when all humans are ready; tablet taps act
  only for human slots without a phone.
- Mode select: modes without enough phones are stone cards "NEED N PLAYERS" and refuse with deny
  sound + shake; the best mode for the phone count is preselected.
- Menu: one shared highlight; any player drives it; the actor id gets the haptic.

## 8. HUD

### Layout
- Same concept frame (1376x768) as the painting, fitted 16:9 in the middle; the 3:2 bands stay free.
- Elements at painted positions but scaled `HUD_SCALE = 1.4` around their own pivots for sofa
  distance; banners at 0.8x of the menu sign (less court covered).
- Put each team's meter in the corner the concept shows; if it ends up diagonal from the team
  panel, show the owner's portrait on it (QA1-16) and let the owner decide.

### Caching (≈ 210 → ≈ 5 draw calls)

```gdscript
const TOP_STRIP := Vector2(1376, 312)
const TOP_RES := 2.0                                     # supersample for crisp text
_top_vp = SubViewport.new()
_top_vp.transparent_bg = true
_top_vp.disable_3d = true
_top_vp.size = Vector2i(TOP_STRIP * TOP_RES)
_top_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
add_child(_top_vp)
_top = Control.new(); _top.size = TOP_STRIP; _top.scale = Vector2.ONE * TOP_RES
_top_vp.add_child(_top)                                  # team panels + plaque live here
var shown := TextureRect.new(); shown.texture = _top_vp.get_texture()
shown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; shown.size = TOP_STRIP
_stage.add(shown)

func _redraw_top() -> void:                              # call after any value change
    _top_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
```

- Cache what changes per point, not per frame (names, scores, portraits, plaque). A second cached
  strip holds static meter decorations (slot stripe + small team faces): one draw call instead
  of ~12.
- Animated things (pulsing meter, toss ring, banners) stay live but are drawn in one custom
  `_draw()` item each (`draw_texture_rect_region` from one texture) instead of many nodes.
- Measure: a probe scene compares draw calls with HUD alone, faces off, meter off
  (PolyDock `debug/tennis_menus/hud_drawcalls.gd`, `Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME`).

### Signs and feedback placement (QA1-15)
- Project players with `camera.unproject_position()` and map into canvas space with
  `stage.canvas.get_global_transform().affine_inverse()`.
- Banner top = max(default lane, far players' feet + 10 px); if that overlaps the near players'
  heads (avatar origin + 1.9 m), move it above them; clamp to `[240, 768 - h]`.
- Hit feedback text lives in the lane under the net (PolyDock y ≈ 420), clear of P badges and meters.
- Landing marks (OUT/LONG) draw above the sign (`z_index` 60).

## 9. Portraits and per-slot color

- `portrait_for(animal_id, bot)` with a fallback to a default; every face in HUD rows, mini faces,
  meters and results uses it (QA1-11).
- Small repeated faces come from one atlas region (`portrait_cell(animal, bot)`) so they batch.
- Slot color comes from the platform (`PDPlayer.slot_color(id)`); bots are grey `#9aa2ab`.

## 10. Results screen

- Triggered by a gameplay signal (`match_ended(summary)`), after `RESULTS_DELAY = 2.0 s` of cheering.
  Ignore the signal if the match node changed meanwhile.
- Dim the court (`Color(0.05, 0.03, 0.02, 0.45)`), hide the HUD, pop the painted blank sign
  (scale 0.5 → 1, 0.35 s TRANS_BACK) with "TEAM N WINS!" (70 px, outline 12).
- "FINAL 2 - 0" with the **winner's games first** (`winner_first(final, near_won)`, each set swapped).
- Winners' portraits 150 px with slot-color rings and P/BOT tags (34 px).
- Two planks: PLAY AGAIN (A) / MENU (B); tilt moves focus; any player can press.
- Remove old in-match instructions that no longer apply ("swing to play again", QA1-13).

## 11. Audio and haptics hooks

- UI sound names map to sound-bank ids (`click → ui_move`, `confirm`, `back`, `deny`, `soon`,
  `ready`, `start → countdown_go`), played through the bank so a sound outlives the screen.
- The mute button mutes the cartridge's own bus, never Master.
- Make sure one action plays one sound (QA1-14: `countdown_go` fired twice at kick-off).
- See the `procedural-game-audio` skill if present for the bank and signal-driven match cues.

## 12. Tests and capture scenes

- Unit: tilt nav, select state (move/confirm/cancel/all_ready/bots), winner-first text, mode
  availability by phone count. Write tests against "the unlocked set", not hard-coded ids: roster
  unlocks broke several select/flow tests.
- Flow: `tests/test_front_end_flow.gd` drives `flow.gd` with fake players: tilt steps, A/B,
  "swings never browse", back semantics.
- Captures: scenes under `debug/` that set `content_scale_size = 1920x1080`, run at
  `--resolution 1500x1000` (3:2), drive the flow to each state and save PNGs
  (`menus_capture.gd`, `hud_capture.gd --mode=1v1 --shot=serve|serve_far|second|special|out`).
  Android has no CLI args: expose `static var extra_args` + boot buttons on debug scenes.

## 13. Pitfalls seen in PolyDock

| Symptom | Cause | Fix |
| --- | --- | --- |
| Menu scrolls by itself | tilt anchored to recenter pose; drift | anchor = first sample, idle follow |
| Double steps when someone swings | swings routed to menus | swings only in match |
| B kicks everyone out of select | B = leave | B = undo own choice first; leave only if nobody ready or host |
| Blurry text inside stage | bitmap font scaled | MSDF import |
| All portraits are one animal | only one portrait sliced | slice/compose per character + atlas |
| "CAPYBA" | fixed font size | fit-to-width sizing |
| Banner over players | fixed y | project player positions, place between |
| "FINAL 0 - 2" under "TEAM 2 WINS!" | near team always first | winner first |
| Orphan TextureRect per match | node created in member initializer | create only when used |
| HUD ~210 draw calls | every label/panel live | SubViewport cache, one-item `_draw()` |
