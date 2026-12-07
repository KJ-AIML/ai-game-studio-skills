"""Acceptance gate for a build_character.py report (<id>_report.json). Exit 1 on failure.

    python3 check_rig_report.py out/otter_report.json [--max-tris 10000] [--bones 31] [--deform 29]

Checks (PolyDock thresholds): skeleton size, 0 unweighted verts, <= 4 influences, weights sum to 1,
canonical rest exactly reached, tri budget, run stance ankle height constant (IK grounded), a
positive no-slide run speed, contact frames recorded for the strokes, the bx_audit game gate.
Foot slip in engine (<= 10 % of ground speed) and racket-to-ball distance at contact (<= 0.15 m)
are measured in Godot (game-qa-agents foot_slide.gd, test_avatar_reference.gd), not here.
"""
import json
import sys

STROKES = {"Swing_Forehand", "Swing_Backhand", "Serve_Jump"}
CLIPS = {"Idle_Court", "Ready_Stance", "Run_Forward", "Victory_Cheer", "Miss_Sad"} | STROKES


def main(argv):
    path = argv[1]
    opt = {"--max-tris": 10000, "--bones": 31, "--deform": 29}
    for i, a in enumerate(argv):
        if a in opt:
            opt[a] = int(argv[i + 1])
    r = json.load(open(path))
    fails, notes = [], []

    def check(ok, msg):
        (notes if ok else fails).append(("PASS " if ok else "FAIL ") + msg)

    check(r.get("bones") == opt["--bones"], f"bones {r.get('bones')} == {opt['--bones']}")
    check(r.get("deform_bones") == opt["--deform"], f"deform bones {r.get('deform_bones')} == {opt['--deform']}")
    for part, w in (r.get("weights") or {}).items():
        check(w.get("unweighted") == 0, f"{part}: unweighted verts {w.get('unweighted')} == 0")
        check((w.get("max_influences") or 0) <= 4 and w.get("over4", 0) == 0,
              f"{part}: max influences {w.get('max_influences')} <= 4 (over4 {w.get('over4')})")
        check(abs(w.get("sum_dev") or 0) < 1e-3, f"{part}: weight sum deviation {w.get('sum_dev')} ~ 0")
    off = r.get("rest_deg_off") or {}
    check(off and max(off.values()) < 0.5, f"canonical rest reached (max {max(off.values()) if off else None} deg)")
    tris = r.get("body_tris") or 0
    check(0 < tris <= opt["--max-tris"], f"body tris {tris} <= {opt['--max-tris']} (face decal {r.get('face_tris')} extra)")
    check(0 < (r.get("face_tris") or 0) <= 800, f"face decal tris {r.get('face_tris')} <= 800 (only around eyes/mouth)")
    zs = r.get("run_stance_ankle_z") or []
    check(len(zs) > 1 and max(zs) - min(zs) < 0.003, f"run stance ankle z constant {zs}")
    check((r.get("run_no_slide_speed_mps") or 0) > 0, f"run no-slide speed {r.get('run_no_slide_speed_mps')} m/s > 0")
    acts = r.get("actions") or {}
    missing = CLIPS - set(acts)
    check(not missing, f"clips present (missing {sorted(missing)})")
    for s in STROKES & set(acts):
        a = acts[s]
        check(a.get("contact") is not None and 0 < a["contact"] < a["frames"], f"{s}: contact frame {a.get('contact')} inside {a.get('frames')} f")
    gate = r.get("gate_body") or {}
    check(gate.get("pass") is True, f"bx_audit game gate {gate.get('errors')}")
    if "tint_texels" in r:
        check(r["tint_texels"] > 0, f"slot tint texels {r['tint_texels']} > 0")
    print("\n".join(notes + fails))
    print("RIG_GATE", "PASS" if not fails else f"FAIL ({len(fails)})")
    return 0 if not fails else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
