#!/usr/bin/env python3
"""Generic module-boundary checker for multi-agent repos (generalised from PolyDock's
tools/check_boundaries.py). Copy into <repo>/tools/, write a boundaries.json, wire a pre-commit hook.

Usage:
  python3 tools/check_boundaries.py [--config tools/boundaries.json] [--root .]
Exit 0 = OK, 1 = violations (printed as file:line: reason), 2 = bad config.

Config (JSON): the canonical, commented-by-example config is boundaries.example.json next to this
script (it reproduces PolyDock's rules and passes on its tree). Schema, paths relative to "src":
  src                  project folder to scan (Godot: the folder holding project.godot)
  scan_ext             file suffixes to scan (Godot: .gd .tscn .tres .gdshader .gdshaderinc .json .cfg)
  skip_dirs            top-level folders under src never scanned (.godot, android, addons)
  ref_pattern          regex for one reference in a line (Godot: res:// paths)
  ref_prefix           stripped from a reference before matching allow/deny prefixes ("res://")
  areas[]              {name, path, allow[], deny[], exceptions{subpath: [targets]},
                        forbid_identifiers (regex), forbid_global_names (bool)};
                        "path" may contain "{id}" to capture a module id ("cartridges/{id}/"),
                        first matching area wins, files outside every area are unchecked
  global_name_pattern  regex capturing declared global names (Godot: class_name)
  name_prefix          {area name: required global-name prefix}, e.g. {"sdk": "PD", "core": "Core"}
  manifests            {dir, file, required_keys[], entry_key, statuses[] (optional allowed values)}
Rules: a reference is allowed if it matches an "allow" prefix (or "*"), is not in "deny", or is
covered by an "exceptions" entry for the file's sub-path.
Other engines: Unity -> ref_pattern on `using X.Y` / asmdef names; web -> import specifiers.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

SEMVER = re.compile(r"^\d+\.\d+\.\d+$")


def compile_area(a: dict) -> dict:
    pat = re.escape(a["path"]).replace(re.escape("{id}"), r"(?P<id>[^/]+)")
    a = dict(a)
    a["_re"] = re.compile("^" + pat)
    a["_ident"] = re.compile(a["forbid_identifiers"]) if a.get("forbid_identifiers") else None
    return a


def match_area(areas: list[dict], rel: str) -> tuple[dict | None, str | None]:
    for a in areas:
        m = a["_re"].match(rel)
        if m:
            return a, m.groupdict().get("id")
    return None, None


def fill(p: str, mid: str | None) -> str:
    return p.replace("{id}", mid or "\0")


def allowed(area: dict, mid: str | None, rel: str, target: str) -> bool:
    for sub, extra in area.get("exceptions", {}).items():
        if rel.startswith(fill(sub, mid)) and any(target.startswith(fill(x, mid)) for x in extra):
            return True
    if any(target.startswith(fill(d, mid)) for d in area.get("deny", [])):
        return False
    allow = area.get("allow", ["*"])
    return "*" in allow or any(target.startswith(fill(x, mid)) for x in allow)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=str(Path(__file__).resolve().parent.parent))
    ap.add_argument("--config", default=None)
    args = ap.parse_args()
    root = Path(args.root).resolve()
    cfg_path = Path(args.config) if args.config else root / "tools" / "boundaries.json"
    try:
        cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"config error ({cfg_path}): {exc}")
        return 2
    src = root / cfg.get("src", ".")
    exts = set(cfg.get("scan_ext", []))
    skip = set(cfg.get("skip_dirs", []))
    ref_re = re.compile(cfg["ref_pattern"])
    prefix = cfg.get("ref_prefix", "")
    gname_re = re.compile(cfg["global_name_pattern"], re.MULTILINE) if cfg.get("global_name_pattern") else None
    name_prefix = cfg.get("name_prefix", {})
    areas = [compile_area(a) for a in cfg["areas"]]
    errors: list[str] = []

    for path in sorted(src.rglob("*")):
        if not path.is_file() or (exts and path.suffix not in exts):
            continue
        rel = path.relative_to(src).as_posix()
        if rel.split("/")[0] in skip:
            continue
        area, mid = match_area(areas, rel)
        if area is None:
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        shown = f"{cfg.get('src', '.')}/{rel}"
        for lineno, line in enumerate(text.splitlines(), 1):
            for raw in ref_re.findall(line):
                target = raw[len(prefix):] if prefix and raw.startswith(prefix) else raw
                if not allowed(area, mid, rel, target):
                    errors.append(f"{shown}:{lineno}: {area['name']} must not reference {raw}")
            if area["_ident"]:
                for ident in area["_ident"].findall(line):
                    errors.append(f"{shown}:{lineno}: {area['name']} must not use {ident}")
        if gname_re:
            for name in gname_re.findall(text):
                if area.get("forbid_global_names"):
                    errors.append(f"{shown}: {area['name']} must not declare global name {name}")
                elif area["name"] in name_prefix and not name.startswith(name_prefix[area["name"]]):
                    errors.append(f"{shown}: {area['name']} global names must start with '{name_prefix[area['name']]}' ({name})")

    man = cfg.get("manifests")
    if man and (src / man["dir"]).is_dir():
        for folder in sorted((src / man["dir"]).iterdir()):
            if not folder.is_dir():
                continue
            mpath = folder / man["file"]
            shown = f"{cfg.get('src', '.')}/{man['dir']}/{folder.name}/{man['file']}"
            if not re.match(r"^[a-z][a-z0-9_]*$", folder.name):
                errors.append(f"{shown}: folder name must be snake_case")
            if not mpath.exists():
                errors.append(f"{shown}: missing manifest")
                continue
            try:
                data = json.loads(mpath.read_text(encoding="utf-8"))
            except json.JSONDecodeError as exc:
                errors.append(f"{shown}: invalid JSON ({exc})")
                continue
            missing = set(man.get("required_keys", [])) - data.keys()
            if missing:
                errors.append(f"{shown}: missing keys {sorted(missing)}")
            if "id" in data and data["id"] != folder.name:
                errors.append(f"{shown}: id '{data['id']}' must equal folder name")
            if "version" in data and not SEMVER.match(str(data["version"])):
                errors.append(f"{shown}: version must be semver X.Y.Z")
            statuses = man.get("statuses")
            if statuses and data.get("status") not in statuses:
                errors.append(f"{shown}: status must be one of {statuses}")
            entry = str(data.get(man.get("entry_key", "entry"), ""))
            if entry:
                local = entry[len(prefix):] if prefix and entry.startswith(prefix) else entry
                if not local.startswith(f"{man['dir']}/{folder.name}/"):
                    errors.append(f"{shown}: entry must live inside its own folder")
                elif data.get("status") != "planned" and not (src / local).exists():
                    errors.append(f"{shown}: entry {entry} does not exist")

    if errors:
        print("Boundary violations:")
        print("\n".join(f"  {e}" for e in errors))
        return 1
    print("OK: no boundary violations")
    return 0


if __name__ == "__main__":
    sys.exit(main())
