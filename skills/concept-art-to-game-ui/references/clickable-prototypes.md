# Clickable prototypes the owner tries on their own phone

Static concept PNGs were not enough for platform UI. PolyDock spent rounds E2 → E8 refining
static pages by reviewer rules, and the owner rejected the result: "it doesn't look like the
reference UI I gave you at all". The process that worked the same afternoon:

```
save the owner's refs (docs/design/references/<surface>/ + README with what each shows)
  -> 2-3 OPTIONS as clickable HTML prototypes, same flows, different looks (A, B, C)
  -> serve over the home LAN; owner opens them on the real phone and tablet
  -> owner picks + gives a direction (one sentence or a new ref)
  -> iterate the pick in NEW folders: A -> A·Glass -> A·Glass Alive -> A·Glass Alive v2
  -> owner approves one folder = the spec; record it in the refs README
  -> build in the engine 1:1 against that folder, side-by-side captures vs prototype shots
```

PolyDock folders (`docs/design/onboarding-prototypes/`): `a-dark-library`, `b-store`,
`c-cozy-library`, `a-liquid-glass`, `a-liquid-glass-alive`, `a-liquid-glass-alive-v2` + an
`index.html` linking them. Each iteration answered one owner sentence:

| Round | Owner said | Change |
| --- | --- | --- |
| A / B / C | (picks) "A, but in Apple's iOS Liquid Glass language" + two links | A·Glass: same layout and flow, control/navigation layer re-skinned as glass |
| A·Glass | "OK but a bit stiff; I want it smooth and alive" | A·Glass Alive: motion + life pass (springs, shared elements, Ken Burns, real trailer, idle loops) |
| A·Glass Alive | "Is it really that bright white?" + 2 new refs (macOS Control Center, Letterboxd on iOS 26) | v2: every glass element dark graphite, values measured from the refs |
| v2 | approved | engine build of tablet shell + phone app |

## What a prototype folder contains

- `index.html` (+ `app.js`, `style.css` if large). Relative paths only, fonts and art inside the
  folder (`fonts/`, `assets/`), so it works over LAN and offline. Art cut from the game's own
  images, never stock.
- **One file, both devices:** width < 700 px = phone flow full-screen; wider = tablet flow on a
  fixed stage (PolyDock tablet stage 1500x1000 for 3:2, phone 390x844). On desktop a corner
  switcher: tablet / phone / reset / accessibility toggle.
- **Deep links** to any screen and state, so reviewers, captures and the owner can jump:
  `?view=phone&s=c5b`, `?view=tablet&s=t2`, `&state=expanded|mini|video`, `&lens=0|1`,
  `&rt=1` (reduce transparency), `&clean=1` (no frame or demo buttons, for videos).
- **Every flow clickable end to end**, with the real rules: room code (4827), hold-to-recenter
  1.5 s, name ≤ 10 visible characters, players joining over time, pause → confirm, results,
  profile. Fake other players with **demo controls** (buttons that make "Dad join", "a phone
  drop", "everyone ready") so the owner can see states alone.
- `README.md`: what the option is, which refs it follows, status (waiting / approved), how to
  open, the full screen list per device, what is real vs faked, browser support, performance
  notes, engine mapping.
- `shots/`: every screen as PNG (phone 390x844, tablet 1500x1000), a `vs-refs.png` (ref left,
  prototype right) and, for motion, short `motion-*.mp4` clips.

## Serving over the home LAN

```bash
scripts/serve_lan.sh docs/design/onboarding-prototypes 8765
# prints http://<lan-ip>:8765/ ; owner opens it on phone and tablet (same Wi-Fi)
```

- `python3 -m http.server --bind 0.0.0.0` is enough; keep it running in the background while
  the owner tests and stop it after.
- Android Chrome sends `deviceorientation` only over HTTPS: over plain LAN http, tilt-driven
  effects fall back to the finger/pointer position. iOS needs a tap to grant motion permission.
- `navigator.vibrate` works on Android Chrome only (PolyDock: press 8 ms, confirm 14 ms, sheet
  detent 10 ms); iOS has none.
- Do not put the LAN IP in committed docs; print it at serve time.

## Shots and motion clips (headless Chrome)

`scripts/proto_capture.py` (Playwright, Chromium):

```bash
uv run --with playwright python scripts/proto_capture.py shots \
    --base http://localhost:8765/a-glass/ --out shots \
    --phone c1,c2,c5b,c6 --tablet t0,t1,t2,t3
uv run --with playwright python scripts/proto_capture.py video \
    --url 'http://localhost:8765/a-glass/?view=tablet&s=t1&clean=1' \
    --size 1500x1000 --steps 'wait:800,click:.card >> nth=0,wait:1500' --out motion-library-to-detail.mp4
```

Clips: 3 per round is enough (navigation shared element, a lobby join, a sheet/morph). Commit
them under `shots/`; the owner watches them before opening the link.

## Measuring before the owner sees it

- **Contrast with text removed:** hide the text, screenshot, read the background luminance under
  each label at percentile 95 (the brightest spot behind glass) and compute WCAG contrast. All UI
  text ≥ 4.5:1; list exceptions explicitly (fake status bar, 14 px badges).
- **Main-thread time:** Chrome headless + CPU throttle 4x: p95 per frame (PolyDock A·Glass Alive:
  phone 1.5 ms, tablet 4.1 ms of a 16.7 ms budget with trailer, idle loops and Ken Burns
  playing). GPU/compositor cost of `backdrop-filter` is NOT measured there; check on a real
  mid-range phone with remote devtools, and cut Ken Burns under sheets first if it drops frames.
- `prefers-reduced-motion` and `prefers-reduced-transparency` paths exist and were clicked.

## Engine hand-off

- The approved folder is the spec; the engine build is reviewed side by side against its
  `shots/` at the same stage size (PolyDock `docs/design/art-tests/*_vs_prototype*.png`).
- Keep the prototype's numbers as tokens in one engine file (PolyDock `CoreGlassTokens`).
- Game art and tints shown in the shell come from the game's manifest (optional keys like
  `poster`, `backdrop`, `tints`, `gallery`), so the shell never hard-codes a game.
- Idle-loop videos rendered for the prototype become live `SubViewport` renders of the real model
  in the engine (`UPDATE_WHEN_VISIBLE`).
