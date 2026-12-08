#!/usr/bin/env python3
"""Fit a gameplay camera to a concept painting's framing (grid search, numpy only).

Measure in the concept where known world points land (normalised screen coords 0..1, y down),
then search camera height / distance / aim / fov so the same points project there. PolyDock used
it to match the 2v2 court framing (far baseline y 0.434, near baseline y 0.870, near baseline
width 0.653, far width 0.349): fov 27.5 → 20, camera (0, 8, 33) → (0, 9, 37.5), aim z −5 → −5.5.

Spec (JSON; the # comments below are explanations, strip them):
{
  "aspect": 1.7778,
  "current": {"pos": [0, 8, 33], "aim": [0, 0, -5], "fov": 27.5},
  "targets": [                                   # world point -> wanted screen value
    {"p": [0, 0, -11.885], "axis": "y", "want": 0.434},
    {"p": [0, 0, 11.885], "axis": "y", "want": 0.870},
    {"span": [[-5.485, 0, 11.885], [5.485, 0, 11.885]], "axis": "x", "want": 0.653},
    {"span": [[-5.485, 0, -11.885], [5.485, 0, -11.885]], "axis": "x", "want": 0.349}
  ],
  "limits": [                                    # constraints (e.g. far heads under the HUD)
    {"p": [0, 1.8, -13.4], "axis": "y", "min": 0.25},
    {"p": [0, 0, 13.4], "axis": "y", "max": 0.95}
  ],
  "search": {"height": [5, 22, 0.5], "dist": [14, 40, 0.5], "aim_z": [-8, 4, 0.5], "fov": [18, 50, 1]}
}
Camera sits at (0, height, dist) looking at (0, 0, aim_z); fov is vertical (Godot Camera3D default).
usage: camera_fit.py spec.json [--top 5]
"""
import argparse
import json

import numpy as np


def project(cam, aim, fov, aspect, p):
    f = np.asarray(aim, float) - cam
    f /= np.linalg.norm(f)
    r = np.cross(f, [0.0, 1.0, 0.0])
    r /= np.linalg.norm(r)
    u = np.cross(r, f)
    d = np.asarray(p, float) - cam
    z, x, y = d @ f, d @ r, d @ u
    t = np.tan(np.radians(fov) / 2)
    return 0.5 + x / (z * t * aspect) / 2, 0.5 - y / (z * t) / 2


def value(cam, aim, fov, aspect, item):
    i = 0 if item["axis"] == "x" else 1
    if "span" in item:
        a, b = item["span"]
        return project(cam, aim, fov, aspect, b)[i] - project(cam, aim, fov, aspect, a)[i]
    return project(cam, aim, fov, aspect, item["p"])[i]


def evaluate(spec, cam, aim, fov):
    """fov may be a numpy array: everything broadcasts over it."""
    a = spec.get("aspect", 16 / 9)
    vals = [value(cam, aim, fov, a, t) for t in spec["targets"]]
    err = sum((v - t["want"]) ** 2 for v, t in zip(vals, spec["targets"]))
    ok = np.ones_like(np.asarray(fov, float), dtype=bool)
    for lim in spec.get("limits", []):
        v = value(cam, aim, fov, a, lim)
        if "min" in lim:
            ok &= v >= lim["min"]
        if "max" in lim:
            ok &= v <= lim["max"]
    return err, vals, ok


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("spec")
    ap.add_argument("--top", type=int, default=5)
    args = ap.parse_args()
    spec = json.load(open(args.spec))
    fmt = lambda xs: " ".join("%.3f" % x for x in xs)
    print("wanted  ", fmt([t["want"] for t in spec["targets"]]))
    if "current" in spec:
        c = spec["current"]
        err, vals, ok = evaluate(spec, np.asarray(c["pos"], float), c["aim"], np.array([c["fov"]], float))
        print("current ", fmt([float(v[0]) for v in vals]), " err %.5f%s" % (err[0], "" if ok[0] else "  (violates limits)"))
    s = spec.get("search", {})
    rng = lambda k, d: np.arange(*s.get(k, d))
    res = []
    for h in rng("height", [5, 22, 0.5]):
        for dist in rng("dist", [14, 40, 0.5]):
            cam = np.array([0.0, h, dist])
            fovs = rng("fov", [18, 50, 1])
            for az in rng("aim_z", [-8, 4, 0.5]):
                err, vals, ok = evaluate(spec, cam, [0.0, 0.0, az], fovs)
                for i in np.nonzero(ok)[0]:
                    res.append((float(err[i]), h, dist, az, float(fovs[i]), [float(v[i]) for v in vals]))
    res.sort(key=lambda r: r[0])
    for err, h, dist, az, fov, vals in res[: args.top]:
        print("pos (0, %.1f, %.1f) aim (0, 0, %.1f) fov %.0f  -> %s  err %.5f" % (h, dist, az, fov, fmt(vals), err))


if __name__ == "__main__":
    main()
