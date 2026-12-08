#!/usr/bin/env python3
"""Screenshots and motion clips of clickable HTML prototypes with headless Chromium (Playwright).

Assumes the prototype supports deep links `?view=phone|tablet&s=<screen-id>` (see
references/clickable-prototypes.md). Serve it first (scripts/serve_lan.sh) or use file:// URLs.

  # every listed screen as PNG (phone 390x844 @3x, tablet 1500x1000 @1x by default)
  uv run --with playwright python proto_capture.py shots --base http://localhost:8765/a/ \
      --out shots --phone c1,c2,c5b --tablet t0,t1,t2 [--extra '&clean=1']

  # a motion clip: open a URL, run steps, record, convert to H.264 mp4 (needs ffmpeg)
  uv run --with playwright python proto_capture.py video \
      --url 'http://localhost:8765/a/?view=tablet&s=t1&clean=1' --size 1500x1000 \
      --steps 'wait:800,click:.card >> nth=0,wait:1600,click:#back,wait:1200' --out motion-nav.mp4

Steps: wait:<ms> | click:<selector> | tap:<x>x<y> | key:<Key> | drag:<x1>x<y1>-<x2>x<y2> | eval:<js>
First run: `uv run --with playwright playwright install chromium` (or pip install playwright).
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile

from playwright.sync_api import sync_playwright


def parse_size(s):
    w, h = s.lower().split("x")
    return int(w), int(h)


def shots(args):
    os.makedirs(args.out, exist_ok=True)
    jobs = [("phone", s, parse_size(args.phone_size), args.phone_scale) for s in filter(None, args.phone.split(","))]
    jobs += [("tablet", s, parse_size(args.tablet_size), args.tablet_scale) for s in filter(None, args.tablet.split(","))]
    with sync_playwright() as p:
        browser = p.chromium.launch()
        for view, sid, (w, h), scale in jobs:
            ctx = browser.new_context(viewport={"width": w, "height": h}, device_scale_factor=scale,
                                      is_mobile=(view == "phone"), has_touch=(view == "phone"))
            page = ctx.new_page()
            sep = "&" if "?" in args.base else "?"
            page.goto(f"{args.base}{sep}view={view}&s={sid}{args.extra}", wait_until="networkidle")
            page.wait_for_timeout(args.settle)
            path = os.path.join(args.out, f"{view}-{sid}.png")
            page.screenshot(path=path)
            print(path)
            ctx.close()
        browser.close()


def run_steps(page, steps):
    for step in filter(None, (s.strip() for s in steps.split(","))):
        kind, _, arg = step.partition(":")
        if kind == "wait":
            page.wait_for_timeout(int(arg))
        elif kind == "click":
            page.locator(arg).first.click()
        elif kind == "tap":
            x, y = parse_size(arg)
            page.mouse.click(x, y)
        elif kind == "key":
            page.keyboard.press(arg)
        elif kind == "drag":
            a, b = arg.split("-")
            (x1, y1), (x2, y2) = parse_size(a), parse_size(b)
            page.mouse.move(x1, y1)
            page.mouse.down()
            for i in range(1, 21):
                page.mouse.move(x1 + (x2 - x1) * i / 20, y1 + (y2 - y1) * i / 20)
                page.wait_for_timeout(16)
            page.mouse.up()
        elif kind == "eval":
            page.evaluate(arg)
        else:
            sys.exit(f"unknown step {step!r}")


def video(args):
    w, h = parse_size(args.size)
    tmp = tempfile.mkdtemp(prefix="proto_video_")
    with sync_playwright() as p:
        browser = p.chromium.launch()
        ctx = browser.new_context(viewport={"width": w, "height": h},
                                  record_video_dir=tmp, record_video_size={"width": w, "height": h})
        page = ctx.new_page()
        page.goto(args.url, wait_until="networkidle")
        run_steps(page, args.steps)
        page.wait_for_timeout(300)
        webm = page.video.path()
        ctx.close()
        browser.close()
    if args.out.endswith(".webm") or not shutil.which("ffmpeg"):
        out = args.out if args.out.endswith(".webm") else os.path.splitext(args.out)[0] + ".webm"
        shutil.move(webm, out)
    else:
        out = args.out
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", webm, "-c:v", "libx264", "-pix_fmt", "yuv420p",
                        "-crf", str(args.crf), "-movflags", "+faststart", out], check=True)
    shutil.rmtree(tmp, ignore_errors=True)
    print(out)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("shots")
    s.add_argument("--base", required=True, help="prototype URL (index.html or folder)")
    s.add_argument("--out", default="shots")
    s.add_argument("--phone", default="")
    s.add_argument("--tablet", default="")
    s.add_argument("--phone-size", default="390x844")
    s.add_argument("--tablet-size", default="1500x1000")
    s.add_argument("--phone-scale", type=float, default=3)
    s.add_argument("--tablet-scale", type=float, default=1)
    s.add_argument("--extra", default="", help="extra query string, e.g. '&state=expanded'")
    s.add_argument("--settle", type=int, default=900, help="ms to wait after load (entrance motion)")
    v = sub.add_parser("video")
    v.add_argument("--url", required=True)
    v.add_argument("--size", default="1500x1000")
    v.add_argument("--steps", default="wait:2000")
    v.add_argument("--out", default="motion.mp4")
    v.add_argument("--crf", type=int, default=23)
    a = ap.parse_args()
    shots(a) if a.cmd == "shots" else video(a)


if __name__ == "__main__":
    main()
