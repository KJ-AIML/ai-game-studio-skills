# Bug entry template

```markdown
### QA<N>-<nn> · <major|minor|cosmetic> (or High|Medium|Low|Info) · <short title with the key number>
- **Repro:** `<command with every flag and --seed>` · <variant commands> · reproduced <k/k> times
  (<which seeds/characters/sides>)
- **Expected:** <what should happen, citing the spec: "character-spec: contact frame defined";
  "2v2-plan: partners keep to their half">
- **Actual:** <measured; median (p10–p90), n; table if grouped>
- **Evidence:** `<docs/qa/captures/qaN_topic.jpg>` (<what to look at>), `<log path>`
- **Suspected cause:** `<file>` `<function>()` <constant = value> — <one-sentence mechanism>
- **Owner:** <area / agent>; <second area if shared, who leads>
- **Static?** <"read from code, needs device confirmation" if not executed>
```

Severity guide:

| Severity | Use when | PolyDock examples |
| --- | --- | --- |
| major / High | core loop visibly broken, unwinnable/unlosable, players stranded, data loss, crash | racket ~1 m from ball (QA1-01); bots never miss (QA1-09); sensors dead after screen off (QA2-01) |
| minor / Medium | wrong but playable; recovery exists but is slow or confusing | double "go" sound (QA1-14); restarted phone gets a new slot (QA2-03) |
| cosmetic / Low | polish, small leak, overlap | banner covers a player (QA1-15); 2 orphan nodes per match (QA2-05) |
| Info | measured behaviour or design question, not a defect | Wi-Fi ≥ 30 % loss join times (QA2-08); keep playing with all bots when everyone leaves? (QA2-10) |

Good actual-results lines (copy the style):
- "planted foot +1.83 m/s along the run direction at 4 m/s (red panda, near, scale 1.2) → ~10–18 cm
  slide per step"
- "`joined after 31589 ms (7 failed 4 s attempts)`, 3/3 runs with 10 aborts, 2/2 with 5; 3–4
  aborts still join in 20 ms"
- "`match_win` 0 times in 7 finished matches + 2 flow cases (0.6.1 played it once per match)"
