#!/usr/bin/env python3
"""Digital-twin import system (stage 23).

    python3 tools/twin.py plan  [--area ta1]   # the area in every coordinate system, tiles, links -> docs/twin/<area>/
    python3 tools/twin.py check                # which source hosts can be reached from this machine
    python3 tools/twin.py build [--area ta1]   # builds source/twin_packs/<area>/ from the converted world + whatever
                                               # extra layers are in source/twin/<source id>/  (never invents data)
    python3 tools/twin.py pack  [--area ta1] [--godot PATH]   # runs tools/make_pack.gd -> packs/twin_<area>.pck
    python3 tools/twin.py fetch --source usgs_3dep_lpc [--area ta1]   # downloads what the area needs (if reachable)

Layers: the OSM objects, the terrain and the ground under bridges are already in data/world (tools/convert.py).  The
LiDAR (heights of buildings and roofs, tree positions), the City footprints and the land cover are read from
source/twin/<id>/ when those files exist; otherwise they are reported as missing and the game keeps its rule-based
reconstruction, which is counted and listed in docs/twin/<area>/report.md.
"""
import argparse
import glob
import json
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
from twin import area as areamod  # noqa: E402
from twin import fetch, provenance, registry  # noqa: E402

WORLD = os.path.join(ROOT, "data", "world")
PACK_SRC = os.path.join(ROOT, "source", "twin_packs")
DOCS = os.path.join(ROOT, "docs", "twin")
EXTRA = os.path.join(ROOT, "source", "twin")
VERSION = 1


def get_area(key):
    areas = areamod.test_areas()
    if key not in areas:
        raise SystemExit("unknown area %r (have %s)" % (key, ", ".join(areas)))
    return areas[key]


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def cmd_plan(a):
    area = get_area(a.area).as_dict()
    sources = registry.load()
    write(os.path.join(DOCS, a.area, "area.json"), json.dumps(area, indent=1))
    write(os.path.join(DOCS, a.area, "manual_downloads.md"), provenance.manual_downloads(area, sources))
    print(json.dumps({k: area[k] for k in ("name", "size_m", "bbox_latlon_s_w_n_e", "bbox_utm18n_e0_n0_e1_n1",
                                            "bbox_pa_south_ft_x0_y0_x1_y1", "usgs_lpc_tiles", "usgs_dem_tiles")}, indent=1))
    print("-> docs/twin/%s/area.json, manual_downloads.md" % a.area)


def cmd_check(_a):
    for host, st in registry.check_all().items():
        print("%-28s %s" % (host, st))


def layer_status(sources):
    """Which optional layers have their files in source/twin/<id>/."""
    out = {}
    for s in sources:
        d = os.path.join(EXTRA, s["id"])
        have = sorted(os.listdir(d)) if os.path.isdir(d) else []
        if s["id"] == "osm":
            out[s["id"]] = "in use"
        elif s["id"] == "usgs_3dep_dem":
            out[s["id"]] = "in use (3.9 m lattice)"
        elif have:
            out[s["id"]] = "files present: %d" % len(have)
        else:
            out[s["id"]] = "missing: no files in source/twin/%s/ (%s)" % (s["id"], s.get("status", "not fetched"))
    return out


def cmd_build(a):
    area = get_area(a.area)
    ad = area.as_dict()
    sources = registry.load()
    status = layer_status(sources)
    files = []
    for cx, cz in area.chunks():
        p = os.path.join(WORLD, "chunks", "c_%d_%d.osmc" % (cx, cz))
        if not os.path.exists(p):
            raise SystemExit("run tools/convert.py first: %s is missing" % p)
        files.append(p)
    tot = provenance.sum_pv(files)
    pct = provenance.percentages(tot)
    out = os.path.join(PACK_SRC, a.area)
    if os.path.isdir(out):
        shutil.rmtree(out)
    os.makedirs(os.path.join(out, "chunks"))
    used = []
    for p in files:                                    # the pack's chunks: today the converter's output for the area
        with open(p, encoding="utf-8") as f:
            data = json.load(f)
        data["pack"] = a.area
        with open(os.path.join(out, "chunks", os.path.basename(p)), "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
    for s in sources:
        if status[s["id"]].startswith(("in use", "files present")):
            used.append(s["id"])
    manifest = {
        "version": VERSION, "area": a.area, "name": ad["name"], "chunks": ad["chunks"],
        "rect_m": ad["local_rect_m"], "bbox_latlon_s_w_n_e": ad["bbox_latlon_s_w_n_e"],
        "sources_used": used, "sources_missing": [k for k, v in status.items() if v.startswith("missing")],
        "provenance": pct,
        "attribution": "Map data (c) OpenStreetMap contributors (ODbL); elevation: USGS 3D Elevation Program",
        "licences": {s["id"]: {"licence": s["licence"], "commercial": s["commercial"]} for s in sources if s["id"] in used},
    }
    write(os.path.join(out, "manifest.osmc"), json.dumps(manifest, indent=1, ensure_ascii=False))
    write(os.path.join(DOCS, a.area, "report.md"), provenance.report_markdown(ad, pct, sources, status))
    write(os.path.join(DOCS, a.area, "area.json"), json.dumps(ad, indent=1))
    write(os.path.join(DOCS, a.area, "manual_downloads.md"), provenance.manual_downloads(ad, sources))
    print("pack source: %s (%d chunks)" % (os.path.relpath(out, ROOT), len(files)))
    print(json.dumps(pct, indent=1))
    print("missing layers:", ", ".join(manifest["sources_missing"]) or "none")


def cmd_pack(a):
    godot = a.godot or os.environ.get("GODOT") or shutil.which("godot")
    if not godot:
        raise SystemExit("give the Godot 4.3 binary: --godot PATH (or set GODOT)")
    subprocess.check_call([godot, "--headless", "--path", ROOT, "-s", "tools/make_pack.gd", "--", a.area])


def cmd_fetch(a):
    area = get_area(a.area)
    if a.source != "usgs_3dep_lpc":
        raise SystemExit("fetch knows only usgs_3dep_lpc (the City's files have to be downloaded by hand: see docs/twin/%s/manual_downloads.md)" % a.area)
    dest = os.path.join(EXTRA, a.source)
    base = "https://rockyweb.usgs.gov/vdelivery/Datasets/Staged/Elevation/LPC/Projects/PA_17County_D24/PA_17Co_5_D24/LAZ/"
    print("host check:", registry.probe("rockyweb.usgs.gov"))
    for t in area.lpc_tiles():
        fetch.download(base + t, os.path.join(dest, t))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=["plan", "check", "build", "pack", "fetch"])
    ap.add_argument("--area", default="ta1")
    ap.add_argument("--godot")
    ap.add_argument("--source", default="usgs_3dep_lpc")
    a = ap.parse_args()
    {"plan": cmd_plan, "check": cmd_check, "build": cmd_build, "pack": cmd_pack, "fetch": cmd_fetch}[a.command](a)


if __name__ == "__main__":
    main()
