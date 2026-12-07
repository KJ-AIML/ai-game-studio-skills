# ADR template

File: `docs/decisions/NNNN-kebab-title.md`, next free number, add a row to
`docs/decisions/README.md`. One decision per file. Start as **Proposed**; switch to **Accepted**
only when the review/QA of its implementation has closed. Amend only while Proposed; never edit an
Accepted ADR's decision, write a new one that says "Supersedes NNNN" (PolyDock's ADR 0011 was
Accepted, then edited in place by `6aa84a2`: the anti-example). Write in the docs language (PolyDock: Thai + English terms).

```markdown
# NNNN — <decision as a short statement>

- **Status:** Proposed | Accepted (YYYY-MM-DD[, owner's choice]) | Superseded by NNNN
- **Supersedes:** NNNN (if any)

## Context
<What forced a decision: owner feedback, QA finding (link report + IDs), platform limit, reviewer
finding. Include the numbers that made it urgent.>

## Decision
<What we do now, concrete enough that an agent can implement and a reviewer can check it.
Name files, constants, protocol values.>

## Rationale
- <why this over the alternatives (list alternatives briefly)>

## Consequences
- <what changes for other areas; what is now forbidden; known costs/risks accepted>
- <follow-ups: SDK minor bump, tests to update, docs to sync>
```

Triggers that should produce an ADR (PolyDock examples):

| Trigger | ADR |
| --- | --- |
| Stack/engine choice | 0001 Godot + GDScript |
| Platform limit forces native code | 0003 Kotlin Android plugin |
| Repo/module structure | 0004 single project, cartridge folders |
| Owner picks a style or interaction | 0006 UI style, 0009 mirror controls |
| Ownership of a concept between modules | 0007 game owns characters, 0008 game menu picks mode |
| Duplicate code needs a single home | 0010 render kit in the game until a second user |
| QA finding changes protocol/timeouts | 0011 device-id takeover + auto-reconnect |
