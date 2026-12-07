# Asset sourcing and license due diligence

Any third-party model, animation, texture, font, shader or sound that ends up in the repo or the
build needs a recorded license before it is committed. PolyDock's research pass
(`docs/research/2026-12-07-assets-tools.md` in the PolyDock repo) is the worked example.

## Decision table

| Source type | Typical license | OK to commit to a (possibly public) repo? | Notes |
| --- | --- | --- | --- |
| KayKit packs (Adventurers, Character Animations, Forest Nature) | CC0 1.0 (LICENSE.txt in the GitHub repo) | Yes | Rig/animation donor and environment source; fantasy faces/outfits are recognisably "KayKit": repaint and re-outfit. The GitHub repos are scriptable (`gh repo clone`); itch.io needs a browser |
| Kenney | CC0 | Yes | Very low poly, blocky; downloads need a browser session |
| Quaternius (Universal Base Characters, Animation Library, Nature MegaKit) | Pack pages say CC0, but the site-wide **Quaternius Asset License (QAL) v1.0 since 2026-08-28**: free commercial use, **no redistribution as assets, even modified** | **No** for new downloads (committing .blend/.glb to a public repo can count as redistribution) | Not retroactive for copies obtained earlier under CC0 (keep proof: date, archive). Older OpenGameArt copies carry CC0 |
| Poly Pizza | Per model: CC0 or CC-BY | CC0 yes; CC-BY yes with attribution | Check every model; CC-BY needs a credits line in the game |
| godotshaders.com | Per shader, often CC0/MIT **for the code only** | Code yes | Preview textures are not covered |
| Fonts (Google Fonts etc.) | OFL 1.1 | Yes, with `OFL.txt` next to the font | PolyDock: `app/cartridges/tennis_brothers/ui/fonts/OFL.txt` |
| AI-generated meshes (Hunyuan3D-2) | Tencent Hunyuan 3D 2.0 Community License (outputs included) | Yes, with LICENSE + NOTICE | No EU/UK/South Korea use; > 1 M MAU needs a separate license (SKILL.md §7) |
| Hosted generators (Meshy, Rodin, Scenario) | Commercial terms of your plan | Per terms | Needs the owner's login and credits |
| Synthesized audio / procedural art made in the repo | The project's own license | Yes | Say so in a `CREDITS.md` (see `procedural-game-audio`) |

## Checklist per imported asset

- [ ] Read the license **on the day of download** from the pack's own LICENSE file, not a
      marketplace tag; licenses drift (Quaternius changed site-wide in 2026).
- [ ] Save the license text next to the asset (`LICENSE-<pack>.txt`) or in the game's credits.
- [ ] Add a row to a `CREDITS.md` in the asset folder: file(s), source URL, author, license,
      download date, modifications. Attribution licenses (CC-BY) also need an in-game credits line.
- [ ] Non-redistributable sources (QAL, paid packs without source redistribution rights): keep the
      raw files out of the repo (gitignored `art-src/**/work/` or a private store) and commit only
      what the license allows, or don't use them.
- [ ] Record pack choices that shape the art direction in an ADR (which packs, which license, why).
- [ ] Re-check before every public release that nothing new arrived without a credits row.
