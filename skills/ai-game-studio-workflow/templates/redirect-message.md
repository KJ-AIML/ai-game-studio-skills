# Redirect / pivot / resume messages

Send with SendMessage to a running agent (keeps its context). Use TaskStop for agents whose whole
goal became obsolete. Record the decision as an ADR in the same hour.

## Redirect (owner pivot)

```text
Owner decision just now (supersedes part of your brief): <decision in one sentence>.
Reference: <new concept path / ADR path>.

Keep: <work that still applies, by path>.
Drop: <work that no longer applies>; do not polish it further. Leave files in place unless they now
break the build; list them in your report.
Change: <what to do instead, with the new acceptance numbers>.
Ownership is unchanged except: <path now owned by you / no longer yours>.
Report when the redirected work is done, same report format as before.
```

PolyDock example (far-side controls, ADR 0009):

```text
Owner chose MIRROR controls for far-side players (ADR 0009): player's right = screen right; the
far character is shown mirrored and holds the racket on screen-right; spin from sign(yaw_rate);
aim in screen coordinates. This replaces the v0.4.0 puppet mapping in shot_logic.gd / main.gd.
Keep your mode/flow work. Replace the puppet mapping and its tests. Report with captures of a
right-handed far player hitting a forehand.
```

## Stop (obsolete work)

Stop with TaskStop, then tell the owner in one line what was stopped and why. If the agent had
uncommitted files, list them with `git status --short <paths>` and decide: keep for reference
(commit under `docs/` or `art-tests/`), or leave for the next agent to overwrite.

## Heads-up (two agents, one file)

```text
Heads-up: agent <other> will also edit <file>. You change only <function A / lines>; they change
only <function B>. Do not reformat the file. When done, report the exact functions you touched; I
will commit <file> once with both changes.
```

## Resume after rate limit / session end

```text
You were interrupted (rate limit/session end). Your partial work is still in the tree:
<paths from git status>. Re-read your brief, check each file against it, run <tests>, finish the
remaining items, and report in the usual format. Other agents may have edited <shared paths> since;
re-read them before changing anything there.
```

## Review findings back to builder

```text
Independent review round <N>: <score>/10 (previous <score>). Findings to address, in order:
1. <finding verbatim from reviewer + fix>
2. ...
Not required this round: <findings you are deferring and why>.
Re-capture side-by-side vs <concept> when done.
```
