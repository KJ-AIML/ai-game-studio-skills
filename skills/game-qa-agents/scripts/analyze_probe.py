#!/usr/bin/env python3
"""Engine-agnostic analysis of a gameplay probe log (JSON Lines). Generalised from PolyDock's
/tmp/qa1/analyze.py, feet.py, rules.py (QA1 Tennis Brothers).

Usage:
  python3 -I analyze_probe.py <log.jsonl> [more.jsonl ...] [--only contact,slide,glide,sep,sounds,winrate,haptics]
         [--expect-sfx ball_hit=hit,ball_bounced=bounce] [--sep-min 0.9] [--glide-speed 1.0]
         [--contact-ok 0.3] [--json]

Schema (one JSON object per line; any engine can emit it, see references/probe-patterns.md):
  {"ev":"setup","t":0,"humans":[1,2],"teams":{"1":0,"2":1,"3":0,"4":1}}
  {"ev":"frame","t":1.234,"f":74,"actors":{"1":{"p":[x,y,z],"v":[vx,vy,vz],"stepping":true,
       "foot_l":[x,y,z],"foot_r":[x,y,z],"anim":"Run_Forward"}}, "ball":[x,y,z]}
  {"ev":"contact","t":..,"actor":"1","tool":[x,y,z],"ball":[x,y,z],"anim":"Forehand","bot":false}
       (logged at the animation's contact frame, NOT at the gameplay hit event)
  {"ev":"event","t":..,"name":"ball_hit","actor":"1"}      gameplay signals
  {"ev":"sfx","t":..,"id":"hit_flat"}                        every sound play request
  {"ev":"haptic","t":..,"pid":1,"pattern":"hit"}            every haptic request
  {"ev":"point","t":..,"winner_team":0,"reason":"winner"}   end of each point
Missing fields just skip the metric. Distances in metres, times in seconds.
"""
from __future__ import annotations

import argparse
import json
import math
import statistics as st
import sys
from collections import Counter, defaultdict


def load(paths):
    rows = []
    for p in paths:
        with open(p, encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if line.startswith("{"):
                    try:
                        rows.append(json.loads(line))
                    except json.JSONDecodeError:
                        pass
    return rows


def dist(a, b):
    return math.dist(a, b)


def hlen(v):
    return math.hypot(v[0], v[2])


def pct(xs, q):
    if not xs:
        return float("nan")
    s = sorted(xs)
    return s[min(len(s) - 1, max(0, round(q * (len(s) - 1))))]


def summary(xs):
    return {"n": len(xs), "median": round(st.median(xs), 3) if xs else None,
            "p10": round(pct(xs, 0.1), 3) if xs else None, "p90": round(pct(xs, 0.9), 3) if xs else None,
            "max": round(max(xs), 3) if xs else None}


def m_contact(rows, ok):
    """Tool (racket/sword/foot) to ball distance at the animation's contact frame."""
    groups = defaultdict(list)
    for r in rows:
        if r.get("ev") == "contact" and "tool" in r and "ball" in r:
            key = f"{'bot' if r.get('bot') else 'human'}:{r.get('anim', '?')}"
            groups[key].append(dist(r["tool"], r["ball"]))
    out = {k: summary(v) | {"over_ok": sum(d > ok for d in v)} for k, v in sorted(groups.items())}
    return out


def m_slide(rows, planted_eps=0.015):
    """Planted-foot horizontal speed as % of body speed, per actor, while the body moves > 0.5 m/s."""
    frames = [r for r in rows if r.get("ev") == "frame" and "actors" in r]
    per = defaultdict(list)
    prev = {}
    lo = defaultdict(lambda: 1e9)
    for r in frames:
        for aid, a in r["actors"].items():
            if "foot_l" in a and "foot_r" in a:
                lo[aid] = min(lo[aid], a["foot_l"][1], a["foot_r"][1])
    for r in frames:
        for aid, a in r["actors"].items():
            if "foot_l" not in a or "foot_r" not in a or "v" not in a:
                continue
            p = prev.get(aid)
            prev[aid] = (r["t"], a)
            if p is None or r["t"] <= p[0]:
                continue
            body = hlen(a["v"])
            if body < 0.5:
                continue
            key = "foot_l" if a["foot_l"][1] <= a["foot_r"][1] else "foot_r"
            # planted in BOTH frames, otherwise a foot switch reads as a huge slide
            if key not in p[1] or a[key][1] > lo[aid] + planted_eps or p[1][key][1] > lo[aid] + planted_eps:
                continue
            dt = r["t"] - p[0]
            fv = [(a[key][i] - p[1][key][i]) / dt for i in range(3)]
            per[aid].append(100.0 * hlen(fv) / body)
    return {aid: summary(v) for aid, v in sorted(per.items())}


def m_glide(rows, speed):
    """Frames where an actor moves faster than `speed` m/s but is not stepping (sliding in a pose)."""
    moving = Counter()
    glide = Counter()
    anims = defaultdict(Counter)
    for r in rows:
        if r.get("ev") != "frame":
            continue
        for aid, a in r.get("actors", {}).items():
            if "v" in a and "stepping" in a and hlen(a["v"]) > speed:
                moving[aid] += 1
                if not a["stepping"]:
                    glide[aid] += 1
                    anims[aid][a.get("anim", "?")] += 1
    return {aid: {"moving_frames": moving[aid], "gliding_frames": glide[aid],
                  "pct": round(100.0 * glide[aid] / moving[aid], 1) if moving[aid] else 0.0,
                  "top_anims": anims[aid].most_common(3)} for aid in sorted(moving)}


def m_sep(rows, min_sep):
    """Teammate separation: minimum distance and number of distinct approaches below min_sep."""
    teams = {}
    for r in rows:
        if r.get("ev") == "setup":
            teams = {str(k): v for k, v in r.get("teams", {}).items()}
    out = {}
    inside = defaultdict(bool)
    for r in rows:
        if r.get("ev") != "frame":
            continue
        acts = r.get("actors", {})
        ids = sorted(acts)
        for i, a in enumerate(ids):
            for b in ids[i + 1:]:
                if teams and teams.get(a) != teams.get(b):
                    continue
                d = hlen([acts[a]["p"][k] - acts[b]["p"][k] for k in range(3)])
                key = f"{a}-{b}"
                o = out.setdefault(key, {"min": 1e9, "approaches": 0, "frames_below": 0})
                o["min"] = round(min(o["min"], d), 3)
                if d < min_sep:
                    o["frames_below"] += 1
                    if not inside[key]:
                        o["approaches"] += 1
                    inside[key] = True
                else:
                    inside[key] = False
    return out


def m_sounds(rows, expect, window=0.12):
    """For each gameplay event with an expected sound prefix: count events with 0 or >1 matches."""
    sfx = [(r["t"], r.get("id", "")) for r in rows if r.get("ev") == "sfx"]
    out = {}
    for name, prefix in expect.items():
        evs = [r["t"] for r in rows if r.get("ev") == "event" and r.get("name") == name]
        missing = dup = 0
        for t in evs:
            n = sum(1 for (ts, sid) in sfx if t - 0.02 <= ts <= t + window and sid.startswith(prefix))
            missing += n == 0
            dup += n > 1
        out[name] = {"events": len(evs), "missing_sound": missing, "duplicate_sound": dup}
    out["_sfx_totals"] = dict(Counter(sid for _, sid in sfx).most_common(30))
    return out


def m_haptics(rows):
    """Haptic routing: which player ids received which patterns; flags ids that are not humans."""
    humans = set()
    for r in rows:
        if r.get("ev") == "setup":
            humans = {int(h) for h in r.get("humans", [])}
    per = defaultdict(Counter)
    for r in rows:
        if r.get("ev") == "haptic":
            per[int(r.get("pid", -1))][r.get("pattern", "?")] += 1
    return {"by_player": {k: dict(v) for k, v in sorted(per.items())},
            "to_non_humans": sorted(k for k in per if humans and k not in humans and k != 0)}


def m_winrate(rows):
    """Points won per team and per reason (bot difficulty acceptance)."""
    by_team = Counter()
    reasons = defaultdict(Counter)
    for r in rows:
        if r.get("ev") == "point":
            t = r.get("winner_team")
            by_team[t] += 1
            reasons[t][r.get("reason", "?")] += 1
    total = sum(by_team.values())
    return {"points": total, "by_team": {str(k): {"won": v, "pct": round(100.0 * v / total, 1)} for k, v in by_team.items()},
            "reasons": {str(k): dict(v) for k, v in reasons.items()}}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("logs", nargs="+")
    ap.add_argument("--only", default="contact,slide,glide,sep,sounds,winrate,haptics")
    ap.add_argument("--expect-sfx", default="")
    ap.add_argument("--sep-min", type=float, default=0.9)
    ap.add_argument("--glide-speed", type=float, default=1.0)
    ap.add_argument("--contact-ok", type=float, default=0.3)
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    rows = load(a.logs)
    expect = dict(kv.split("=", 1) for kv in a.expect_sfx.split(",") if "=" in kv)
    want = set(a.only.split(","))
    res = {}
    if "contact" in want:
        res["contact_distance_m"] = m_contact(rows, a.contact_ok)
    if "slide" in want:
        res["foot_slide_pct_of_speed"] = m_slide(rows)
    if "glide" in want:
        res["gliding"] = m_glide(rows, a.glide_speed)
    if "sep" in want:
        res["teammate_separation"] = m_sep(rows, a.sep_min)
    if "sounds" in want and expect:
        res["sounds_per_event"] = m_sounds(rows, expect)
    if "haptics" in want:
        res["haptics"] = m_haptics(rows)
    if "winrate" in want:
        res["winrate"] = m_winrate(rows)
    if a.json:
        print(json.dumps(res, indent=1, default=str))
        return 0
    for k, v in res.items():
        print(f"== {k}")
        if isinstance(v, dict):
            for kk, vv in v.items():
                print(f"  {kk}: {vv}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
