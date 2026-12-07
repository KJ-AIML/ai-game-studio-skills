# QA<N> — <Game> <topic> (<YYYY-MM-DD>)

<!-- Write in the project's docs language (PolyDock: Thai with English terms). Keep IDs, commands,
numbers and file paths verbatim. Save to docs/qa/<date>-qa<N>-<topic>.md; evidence to
docs/qa/captures/qa<N>_*. -->

- **Build:** <game> `<version>`, commit `<hash>` (moved to `<hash>` during testing because <...>;
  every bug below re-checked on `<hash>`)
- **Dirty files during the run** (other agents editing): `<paths>` (bugs below are in files nobody
  was editing / re-verified after their commit)
- **Tester:** QA agent (did not modify game code) · `<test command>` = <PASS N tests>
- **Platforms:** <desktop OS/GPU/renderer>, <devices + OS> (or "devices blocked: <reason>")
- **Tools (debug only):** `<debug/qaN/probe.tscn>` (<what it logs, flags>), `<other drivers>`,
  analysis `<scripts>`
- **Definitions:** <e.g. "contact frame" = first frame after `ball_hit` where the clip reaches its
  contact time; > 0.3 m = visible miss>

> **Summary:** <3–5 lines: overall stability, the worst problems, what is not tested yet>

## Summary table

| ID | Severity | Area (owner) | Title |
| --- | --- | --- | --- |
| QA<N>-01 | major | <avatar/rig + gameplay> | <one line with the key number> |
| QA<N>-02 | minor | <HUD> | <...> |

## Details

<!-- One block per bug, see bug-entry.md -->

### QA<N>-01 · <severity> · <title>
- **Repro:** `<exact command with --seed>` (<k/k runs>)
- **Expected:** <behaviour + spec citation>
- **Actual:** <numbers; small table of distributions if useful>
- **Evidence:** `<capture/log paths>`
- **Suspected cause:** `<file>:<function>` <constant/line> · **owner:** <area>

## Measurements (stability rounds)

<!-- e.g. memory at each return to menu; per-window FPS/p95/hitches; network scenarios table
| id | scenario | result | -->

## What works (verified)

- <area>: <what was checked, sample size, result> (e.g. "line calls vs ITF geometry + ball radius:
  ~500 bounces, 100 % agree")

## Not tested / limits

- <what, why (blocked device, not reproducible in N tries), exact commands to run later>

## Top risks before giving the build to players

1. <risk, linked IDs>
2. <...>
