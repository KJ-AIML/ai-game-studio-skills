# Re-test section template (append to the original report)

```markdown
---

# Re-test (<YYYY-MM-DD>, HEAD `<hash>`, <game> <version>)

Fixes under test: <area> `<hash>`, <area> `<hash>` ("<subject>") · `<test command>` = PASS <N> tests ·
Coverage: <all characters × left/right × near/far; every mode 240 s; win rate 3 seeds × 300 s;
fixed-step locomotion; flow cases; windowed captures>

**Measurement changes:** <e.g. "probe now reads the drawn ball (`ball_view.ball_position()`) because
the fix steers the visual ball into the racket; racket head from AABB agrees with
`avatar.racket_head_world_pos()` within 5 cm">

## Status per bug

| ID | Status | Numbers before → after / evidence |
| --- | --- | --- |
| QA<N>-01 | **fixed** | contact median 0.97 → 0.15 m (p90 0.17) |
| QA<N>-08 | **partially** | no pass-through (min 0.99 m) but partners now block each other → QA<N>-21 |
| QA<N>-16 | **partially / by design?** | <what changed>; owner to decide |
| QA<N>-13 | **fixed** (see QA<N>-20) | <...> |
| QA<N>-xx | **not fixed** | <same numbers> |
| QA<N>-yy | **regressed** | <...> |

Counts: <fixed> fixed, <partial> partial, <not> not fixed, <new> new.

## New bugs

### QA<N>-<next> · <severity> (regression?) · <title>
<bug-entry format; say which fix introduced it if known>

## Side-effect hunt
- <for each fix: the constraint/wait/text it added and what you checked at its edge>

## Regression sweep
- <previous "what works" items re-checked: flow, haptics, line calls, serve sides …>

## Mutation checks
- `<test name>`: reverted `<fix hunk>` → FAIL (<assertion>) → restored → PASS

## Evidence
`<new captures>` · probes updated: `<paths>` (<what changed>)
```
