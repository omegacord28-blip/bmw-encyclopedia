#!/usr/bin/env python3
"""Merge map downloads into one file for convert.py. Accepts, in any mix:
  * .osm.pbf extracts (e.g. from extract.bbbike.org / Geofabrik / osmium) - read with tools/pbf.py
  * Overpass XML / JSON (`out geom;`, so every <nd> carries lat/lon)

    python tools/merge_osm.py area.osm.pbf --out raw/osm.json
    python tools/merge_osm.py tile1 tile2 tile3 --bbox 40.065,-75.08,40.195,-74.975 --out raw/osm.json

(convert.py also reads a .osm.pbf directly.) Elements repeated on tile borders are kept once.
Only the feature classes the game uses are kept (same set as fetch_osm.py, plus trees,
parking, swimming pools and streams).
"""
import argparse
import json
import sys
import os
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # also under python -I
import pbf  # noqa: E402

POI_AMENITY = {"fuel", "restaurant", "fast_food", "cafe", "bank", "pharmacy", "school", "hospital",
               "clinic", "police", "fire_station", "place_of_worship", "parking"}
LEISURE = {"park", "garden", "playground", "pitch", "nature_reserve", "golf_course", "swimming_pool"}
NATURAL = {"water", "wood", "scrub", "grassland", "sand", "wetland", "tree_row"}
WATERWAY = {"riverbank", "stream", "river", "canal"}
RAILWAY = {"rail", "light_rail", "tram", "subway", "narrow_gauge"}
NODE_HIGHWAY = {"traffic_signals", "stop", "crossing", "street_lamp", "give_way", "bus_stop"}
# stage 23: the small things of a street (fences, walls, hedges, rails; lamps, signs, furniture, bumps ...)
BARRIER_WAY = {"fence", "wall", "hedge", "retaining_wall", "guard_rail", "city_wall", "jersey_barrier", "handrail"}
BARRIER_NODE = {"bollard", "gate", "lift_gate", "cycle_barrier", "block", "kerb"}
AMENITY_NODE = {"bench", "post_box", "letter_box", "waste_basket", "waste_disposal", "bicycle_parking"}
CALMING = {"bump", "hump", "table", "cushion"}


def way_wanted(t):
    if t.get("building") not in (None, "no") or "highway" in t or "landuse" in t:
        return True
    return (t.get("leisure") in LEISURE or t.get("natural") in NATURAL
            or t.get("waterway") in WATERWAY or t.get("amenity") in POI_AMENITY
            or "shop" in t or t.get("railway") in RAILWAY or t.get("barrier") in BARRIER_WAY)


def node_wanted(t):
    return (t.get("highway") in NODE_HIGHWAY or t.get("natural") == "tree"
            or t.get("amenity") in POI_AMENITY or "shop" in t
            or t.get("barrier") in BARRIER_NODE or t.get("amenity") in AMENITY_NODE
            or t.get("emergency") == "fire_hydrant" or t.get("traffic_sign") is not None
            or t.get("traffic_calming") in CALMING or t.get("man_made") == "flagpole"
            or t.get("leisure") == "picnic_table")


def assemble_rings(segments):
    """Join way fragments (lists of node ids) end to end into closed rings; fragments that
    never close are dropped."""
    rings, open_ = [], []
    for seg in segments:
        if len(seg) < 2:
            continue
        (rings if seg[0] == seg[-1] else open_).append(list(seg))
    while open_:
        cur = open_.pop()
        while cur[0] != cur[-1]:
            for i, s in enumerate(open_):
                if s[0] == cur[-1]:
                    cur = cur + s[1:]
                elif s[-1] == cur[-1]:
                    cur = cur + s[::-1][1:]
                elif s[-1] == cur[0]:
                    cur = s + cur[1:]
                elif s[0] == cur[0]:
                    cur = s[::-1] + cur[1:]
                else:
                    continue
                open_.pop(i)
                break
            else:
                break
        if cur[0] == cur[-1] and len(cur) >= 4:
            rings.append(cur)
    return rings


def read_pbf(path):
    """.osm.pbf -> (elements in Overpass JSON `out geom` form, (s, w, n, e) or None)."""
    coords, tagged_nodes, ways, rels = {}, [], {}, []
    for el in pbf.elements(path):
        t = el["type"]
        if t == "node":
            coords[el["id"]] = (el["lat"], el["lon"])
            if el["tags"] and node_wanted(el["tags"]):
                tagged_nodes.append(el)
        elif t == "way":
            ways[el["id"]] = el
        elif el["tags"].get("type") == "multipolygon" and way_wanted(el["tags"]):
            rels.append(el)

    def geom(refs):
        return [{"lat": coords[r][0], "lon": coords[r][1]} for r in refs if r in coords]

    out = []
    for el in tagged_nodes:
        lat, lon = coords[el["id"]]
        out.append({"type": "node", "id": el["id"], "lat": lat, "lon": lon, "tags": el["tags"]})
    for w in ways.values():
        if way_wanted(w["tags"]):
            refs = [r for r in w["refs"] if r in coords]
            if len(refs) >= 2:
                out.append({"type": "way", "id": w["id"], "nodes": refs, "geometry": geom(refs),
                            "tags": w["tags"]})
    for r in rels:
        frags = [ways[m]["refs"] for kind, m, role in r["members"]
                 if kind == "way" and role in ("outer", "") and m in ways]
        rings = assemble_rings([[x for x in f if x in coords] for f in frags])
        if rings:
            out.append({"type": "relation", "id": r["id"], "tags": r["tags"],
                        "members": [{"type": "way", "ref": 0, "role": "outer", "geometry": geom(ring)}
                                    for ring in rings]})
    return out, pbf.header_bbox(path)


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
    if path.lower().endswith(".pbf") or not head[:1] in (b"<", b"{"):
        els, box = read_pbf(path)
        return els, list(box) if box else None
    if head.startswith(b"<"):
        return read_xml(path), None
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    return data.get("elements", []), data.get("_bbox")


def load_pbf(path):
    """Overpass-JSON-shaped dict for convert.py from a single .osm.pbf."""
    els, box = read_pbf(path)
    return {"version": 0.6, "generator": "merge_osm.py (pbf)", "_bbox": list(box) if box else None,
            "elements": els}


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
