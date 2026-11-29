#!/usr/bin/env python3
"""Merge Overpass downloads (XML or JSON, any number of tiles) into one file for convert.py.

    python tools/merge_osm.py tile1 tile2 tile3 --bbox 40.065,-75.08,40.195,-74.975 --out raw/osm.json

Lets the map be downloaded somewhere else (e.g. a phone browser: tools/fetch_osm.py
--print-urls) and uploaded as files. XML must come from a query ending in `out geom;`,
so every <nd> carries lat/lon. Elements repeated on tile borders are kept once.
"""
import argparse
import json
import sys
import xml.etree.ElementTree as ET


def _tags(x):
    return {t.get("k"): t.get("v") for t in x.findall("tag")}


def _geom(x):
    return [{"lat": float(n.get("lat")), "lon": float(n.get("lon"))} for n in x.findall("nd") if n.get("lat")]


def read_xml(path):
    """Overpass XML (out geom) -> list of elements in Overpass JSON form."""
    out = []
    for _, x in ET.iterparse(path, events=("end",)):
        if x.tag == "node":
            el = {"type": "node", "id": int(x.get("id")), "lat": float(x.get("lat")), "lon": float(x.get("lon"))}
        elif x.tag == "way":
            el = {"type": "way", "id": int(x.get("id")),
                  "nodes": [int(n.get("ref")) for n in x.findall("nd")], "geometry": _geom(x)}
        elif x.tag == "relation":
            el = {"type": "relation", "id": int(x.get("id")),
                  "members": [{"type": m.get("type"), "ref": int(m.get("ref")), "role": m.get("role", ""),
                               "geometry": _geom(m)} for m in x.findall("member")]}
        else:
            continue
        tags = _tags(x)
        if tags:
            el["tags"] = tags
        out.append(el)
        x.clear()
    return out


def read_any(path):
    with open(path, "rb") as f:
        head = f.read(64).lstrip()
    if head.startswith(b"<"):
        return read_xml(path), None
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    return data.get("elements", []), data.get("_bbox")


def merge(paths):
    seen, elements, boxes = set(), [], []
    for p in paths:
        els, box = read_any(p)
        if box:
            boxes.append(box)
        for el in els:
            key = (el["type"], el["id"])
            if key not in seen:
                seen.add(key)
                elements.append(el)
    return elements, boxes


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("inputs", nargs="+")
    ap.add_argument("--bbox", help="south,west,north,east of the whole area (default: union of JSON _bbox)")
    ap.add_argument("--out", default="raw/osm.json")
    args = ap.parse_args()
    elements, boxes = merge(args.inputs)
    if args.bbox:
        bbox = [float(v) for v in args.bbox.split(",")]
    elif boxes:
        bbox = [min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes)]
    else:
        raise SystemExit("--bbox is required for XML input")
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump({"version": 0.6, "generator": "merge_osm.py", "_bbox": bbox, "elements": elements}, f,
                  ensure_ascii=False)
    print(f"{len(elements)} elements from {len(args.inputs)} files -> {args.out}", file=sys.stderr)


if __name__ == "__main__":
    main()
