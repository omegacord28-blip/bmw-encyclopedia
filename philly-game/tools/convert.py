#!/usr/bin/env python3
"""Convert Overpass JSON (`out geom`) into game chunks.

Usage:
    python tools/convert.py raw/osm.json --out data/world

Output (JSON text, extension .osmc so Godot does not run its own JSON importer
and the files are exported to the APK as raw bytes):
    meta.osmc                   centre, bbox, chunk list, attribution
    streets.osmc                named street polylines (minimap, signposts)
    graph.osmc                  road graph for NPC traffic (nodes: id,x,z,signal group,stop; edges)
    services.osmc               usable places: [{k: fuel|car_repair|pharmacy|hospital|clinic|police, n, x, z}]
    chunks/c_<cx>_<cz>.osmc     one file per 250x250 m chunk

Coordinates: local metres, x = east, z = SOUTH (so -z is north, the Godot
"forward" direction), y = up. Origin = centre of the bbox.
"""
import argparse
import collections
import glob
import json
import math
import os
import re
import sys

CHUNK_SIZE = 250.0
EARTH_R = 6378137.0
EXT = ".osmc"

LEVEL_H = 3.2          # m per building:levels
DEFAULT_H = 7.0        # m when no height information
DEFAULT_ROOF_H = 2.5   # m for pitched roofs without roof:height
LANE_W = 3.5
SIDEWALK_W = 2.0

DRIVABLE = {
    "motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link",
    "secondary", "secondary_link", "tertiary", "tertiary_link", "unclassified",
    "residential", "service", "living_street",
}
WALKWAY = {"footway", "pedestrian", "path", "cycleway", "steps"}
# default total lanes (both directions) by class
DEFAULT_LANES = {
    "motorway": 4, "motorway_link": 1, "trunk": 4, "trunk_link": 1, "primary": 4,
    "primary_link": 1, "secondary": 2, "secondary_link": 1, "tertiary": 2,
    "tertiary_link": 1, "unclassified": 2, "residential": 2, "living_street": 2, "service": 1,
}
NO_SIDEWALK = {"motorway", "motorway_link", "trunk", "trunk_link", "service",
               "primary_link", "secondary_link", "tertiary_link"}
ROOF_MAP = {"gabled": "g", "gable": "g", "hipped": "h", "half-hipped": "h",
            "pyramidal": "h", "gambrel": "g", "mansard": "h", "saltbox": "g"}
POI_AMENITY = {"fuel", "restaurant", "fast_food", "cafe", "bank", "pharmacy", "school",
               "hospital", "clinic", "police", "fire_station", "place_of_worship"}
# POI kinds the game turns into usable places (repair shop, pharmacy, hospital...): services.osmc
SERVICE_KINDS = {"fuel", "car_repair", "pharmacy", "hospital", "clinic", "police"}

_LEN_RE = re.compile(r"^\s*(\d+(?:[.,]\d+)?)\s*(m|ft|feet|')?\s*$", re.I)


# ----------------------------------------------------------------- helpers
def poi_kind(amenity, shop):
    if amenity in POI_AMENITY:
        return amenity
    return "car_repair" if shop in ("car_repair", "tyres") else "shop"


def parse_length(v):
    """'12', '12 m', '40 ft', "40'" -> metres, else None."""
    if v is None:
        return None
    m = _LEN_RE.match(str(v))
    if not m:
        return None
    x = float(m.group(1).replace(",", "."))
    if (m.group(2) or "").lower() in ("ft", "feet", "'"):
        x *= 0.3048
    return x


def parse_num(v):
    try:
        return float(str(v).replace(",", "."))
    except (TypeError, ValueError):
        return None


class Projection:
    """Local equirectangular projection around (lat0, lon0); metre accuracy at city scale."""

    def __init__(self, lat0, lon0):
        self.lat0, self.lon0 = lat0, lon0
        self.cos0 = math.cos(math.radians(lat0))

    def __call__(self, lat, lon):
        x = EARTH_R * math.radians(lon - self.lon0) * self.cos0
        z = -EARTH_R * math.radians(lat - self.lat0)
        return (round(x, 2), round(z, 2))


def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def clean_ring(pts):
    out = []
    for p in pts:
        if not out or dist(p, out[-1]) > 0.05:
            out.append(p)
    if len(out) > 1 and dist(out[0], out[-1]) < 0.05:
        out.pop()
    return out


def signed_area(pts):
    s = 0.0
    for i, a in enumerate(pts):
        b = pts[(i + 1) % len(pts)]
        s += a[0] * b[1] - b[0] * a[1]
    return s / 2.0


def centroid(pts):
    a = signed_area(pts)
    if abs(a) < 1e-3:
        return (sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts))
    cx = cy = 0.0
    for i, p in enumerate(pts):
        q = pts[(i + 1) % len(pts)]
        f = p[0] * q[1] - q[0] * p[1]
        cx += (p[0] + q[0]) * f
        cy += (p[1] + q[1]) * f
    return (cx / (6 * a), cy / (6 * a))


def chunk_of(x, z):
    return (math.floor(x / CHUNK_SIZE), math.floor(z / CHUNK_SIZE))


def split_polyline(pts):
    """Cut a polyline at chunk borders. Returns [(chunk, [vertex indices])];
    pieces share their boundary vertex so the ribbons connect."""
    pieces = []
    cur_key, cur = None, []
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        key = chunk_of((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        if key != cur_key:
            if cur:
                pieces.append((cur_key, cur))
            cur_key, cur = key, [i]
        cur.append(i + 1)
    if cur:
        pieces.append((cur_key, cur))
    return pieces


# ----------------------------------------------------------------- tag logic
def building_params(tags):
    """Wall height / roof from tags: height > levels*3.2 > 7 m default."""
    h_tag = parse_length(tags.get("height"))
    levels = parse_num(tags.get("building:levels"))
    if h_tag is not None:
        h = h_tag
    elif levels:
        h = levels * LEVEL_H
    else:
        h = DEFAULT_H

    roof = ROOF_MAP.get(str(tags.get("roof:shape", "flat")).lower())
    rh = 0.0
    if roof:
        rh = parse_length(tags.get("roof:height"))
        rh = DEFAULT_ROOF_H if rh is None else rh
        if h_tag is not None:  # OSM `height` includes the roof
            h -= rh
    h = min(max(h, 3.0), 400.0)

    min_h = parse_length(tags.get("min_height"))
    if min_h is None:
        ml = parse_num(tags.get("building:min_level"))
        min_h = ml * LEVEL_H if ml else 0.0
    min_h = min(max(min_h, 0.0), h - 1.0)

    out = {"h": round(h, 2)}
    if min_h > 0:
        out["m"] = round(min_h, 2)
    if roof and rh > 0:
        out["r"] = roof
        out["rh"] = round(rh, 2)
    col = tags.get("building:colour") or tags.get("building:color")
    if col and re.fullmatch(r"#[0-9a-fA-F]{6}", col):
        out["c"] = col.lower()
    return out


def road_params(tags):
    hw = tags["highway"]
    oneway = str(tags.get("oneway", "")).lower()
    o = 0
    if oneway in ("yes", "true", "1"):
        o = 1
    elif oneway == "-1":
        o = -1
    elif tags.get("junction") == "roundabout" or hw in ("motorway", "motorway_link"):
        if oneway != "no":
            o = 1
    lanes = parse_num(tags.get("lanes"))
    lanes = int(lanes) if lanes and lanes >= 1 else None
    if lanes is None:
        lanes = DEFAULT_LANES.get(hw, 2)
        if o != 0 and lanes > 1 and hw not in ("residential", "unclassified"):
            lanes = max(1, lanes // 2)
    width = parse_length(tags.get("width"))
    if width is None:
        width = lanes * LANE_W
        if hw == "service":
            width = 4.0
        else:
            width = max(width, 6.0 if hw in ("residential", "living_street", "unclassified") else 5.0)
    sw = hw not in NO_SIDEWALK and str(tags.get("sidewalk", "")).lower() not in ("no", "none")
    return {"hw": hw, "w": round(width, 2), "l": lanes, "o": o, "sw": 1 if sw else 0,
            "br": 1 if tags.get("bridge") not in (None, "no") else 0}


def area_kind(tags):
    if (tags.get("natural") == "water" or tags.get("waterway") == "riverbank"
            or tags.get("landuse") in ("reservoir", "basin")):
        return "water"
    lei = tags.get("leisure")
    if lei in ("park", "garden", "nature_reserve", "golf_course"):
        return "park"
    if lei in ("pitch", "playground"):
        return "pitch"
    nat = tags.get("natural")
    if nat in ("wood", "scrub", "grassland"):
        return "grass"
    lu = tags.get("landuse")
    if lu in ("grass", "meadow", "village_green", "recreation_ground", "forest",
              "cemetery", "orchard", "farmland", "greenfield"):
        return "grass"
    if lu in ("commercial", "retail"):
        return "commercial"
    if lu == "industrial":
        return "industrial"
    if lu == "residential":
        return "residential"
    if tags.get("amenity") == "parking":
        return "parking"
    return None


# ----------------------------------------------------------------- road graph
def build_graph(road_ways, node_use, sig_group, stop_ids):
    """Directed-capable road graph for NPC traffic. Edges run between junction /
    end nodes (nodes shared by >= 2 drivable ways); `o`=1 means a->b only.
    Driveways (highway=service) are left out."""
    nodes, edges = {}, []
    for r in road_ways:
        prm = r["prm"]
        if prm["hw"] not in DRIVABLE or prm["hw"] == "service":
            continue
        ids, pts = r["ids"], r["pts"]
        if any(i is None for i in ids):
            continue
        cut = [0] + [k for k in range(1, len(ids) - 1) if node_use[ids[k]] >= 2] + [len(ids) - 1]
        for c0, c1 in zip(cut, cut[1:]):
            seg = pts[c0:c1 + 1]
            a, b = ids[c0], ids[c1]
            if c1 <= c0 or len(seg) < 2 or (a == b and len(seg) < 3):
                continue
            edges.append({"a": a, "b": b, "p": [list(p) for p in seg], "w": prm["w"],
                          "l": prm["l"], "o": 1 if prm["o"] else 0, "sw": prm["sw"], "hw": prm["hw"],
                          "n": r["name"]})
            for nid, p in ((a, seg[0]), (b, seg[-1])):
                nodes[nid] = [nid, p[0], p[1], sig_group.get(nid, -1), 1 if nid in stop_ids else 0]
    return {"nodes": list(nodes.values()), "edges": edges}


# ----------------------------------------------------------------- main conversion
def convert(raw, bbox_arg=None):
    elements = raw.get("elements", [])
    bbox = bbox_arg or raw.get("_bbox")

    # --- gather geometry-bearing features (ways + relation outer rings) and nodes
    ways, nodes = [], []
    lats, lons = [], []
    for el in elements:
        t = el.get("type")
        if t == "node":
            nodes.append(el)
            lats.append(el["lat"]); lons.append(el["lon"])
        elif t == "way" and el.get("geometry"):
            ways.append({"id": el["id"], "tags": el.get("tags", {}),
                         "ll": [(g["lat"], g["lon"]) for g in el["geometry"]],
                         "nodes": el.get("nodes")})
            for g in el["geometry"]:
                lats.append(g["lat"]); lons.append(g["lon"])
        elif t == "relation" and el.get("tags", {}).get("type") == "multipolygon":
            for m in el.get("members", []):
                geom = m.get("geometry")
                if m.get("role") == "outer" and geom and len(geom) > 3 \
                        and geom[0] == geom[-1]:  # only rings that are closed by themselves
                    ways.append({"id": el["id"], "tags": el["tags"],
                                 "ll": [(g["lat"], g["lon"]) for g in geom], "nodes": None})
                    # holes are ignored in the MVP

    if bbox:
        s, w, n, e = bbox
        lat0, lon0 = (s + n) / 2, (w + e) / 2
    elif lats:
        lat0, lon0 = (min(lats) + max(lats)) / 2, (min(lons) + max(lons)) / 2
        bbox = [min(lats), min(lons), max(lats), max(lons)]
    else:
        raise SystemExit("no geometry in input")
    proj = Projection(lat0, lon0)

    chunks = collections.defaultdict(lambda: {
        "b": [], "r": [], "a": [], "rl": [], "sg": [], "st": [], "cr": [], "poi": []})
    streets = []
    stats = collections.Counter()

    # --- pass 1: roads (need whole-way info for junction detection)
    road_ways = []
    node_use = collections.Counter()
    for w_ in ways:
        tg = w_["tags"]
        hw = tg.get("highway")
        if hw in DRIVABLE and tg.get("tunnel") in (None, "no") or \
                (hw in WALKWAY and tg.get("tunnel") in (None, "no")):
            pts = [proj(*p) for p in w_["ll"]]
            ids = w_["nodes"] or [None] * len(pts)
            if len(ids) != len(pts):
                ids = [None] * len(pts)
            # drop zero-length duplicates
            keep = [0] + [i for i in range(1, len(pts)) if dist(pts[i], pts[i - 1]) > 0.05]
            pts = [pts[i] for i in keep]
            ids = [ids[i] for i in keep]
            if len(pts) < 2:
                continue
            if hw in DRIVABLE:
                prm = road_params(tg)
                if prm["o"] == -1:
                    pts.reverse(); ids.reverse(); prm["o"] = 1
            else:
                if tg.get("footway") == "crossing" or tg.get("footway") == "sidewalk":
                    continue  # crossings are drawn from nodes; sidewalks are generated
                prm = {"hw": hw, "w": 1.6 if hw != "steps" else 1.2, "l": 0, "o": 0, "sw": 0,
                       "br": 0}
            road_ways.append({"id": w_["id"], "name": tg.get("name", ""), "pts": pts,
                              "ids": ids, "prm": prm})
            if hw in DRIVABLE:
                for nid in set(i for i in ids if i is not None):
                    node_use[nid] += 1

    node_on_road = {}  # node id -> (road index, vertex index)
    for ri, r in enumerate(road_ways):
        if r["prm"]["hw"] not in DRIVABLE:
            continue
        for vi, nid in enumerate(r["ids"]):
            if nid is not None and nid not in node_on_road:
                node_on_road[nid] = (ri, vi)

    def tangent(nid):
        hit = node_on_road.get(nid)
        if not hit:
            return (0.0, 0.0, 0.0)
        r = road_ways[hit[0]]
        i = hit[1]
        a = r["pts"][max(i - 1, 0)]
        b = r["pts"][min(i + 1, len(r["pts"]) - 1)]
        d = dist(a, b) or 1.0
        return (round((b[0] - a[0]) / d, 3), round((b[1] - a[1]) / d, 3), r["prm"]["w"])

    for r in road_ways:
        for key, idx in split_polyline(r["pts"]):
            rec = {"i": r["id"], "n": r["name"], **r["prm"],
                   "p": [list(r["pts"][i]) for i in idx],
                   "k": [r["ids"][i] for i in idx]}
            if r["prm"]["hw"] in DRIVABLE:
                rec["j"] = [n for n, i in enumerate(idx)
                            if r["ids"][i] is not None and node_use[r["ids"][i]] >= 2]
            chunks[key]["r"].append(rec)
            stats["road_pieces"] += 1
        if r["name"] and r["prm"]["hw"] in DRIVABLE:
            streets.append({"n": r["name"], "hw": r["prm"]["hw"], "p": [list(p) for p in r["pts"]]})

    # --- pass 2: buildings, areas, rails, POIs from ways
    for w_ in ways:
        tg = w_["tags"]
        closed = len(w_["ll"]) > 3 and w_["ll"][0] == w_["ll"][-1]
        pts = [proj(*p) for p in w_["ll"]]
        if tg.get("building") not in (None, "no") and closed:
            ring = clean_ring(pts)
            if len(ring) >= 3 and abs(signed_area(ring)) >= 4.0:
                c = centroid(ring)
                rec = {"i": w_["id"], "p": [list(p) for p in ring], **building_params(tg)}
                chunks[chunk_of(*c)]["b"].append(rec)
                stats["buildings"] += 1
        elif tg.get("railway") in ("rail", "light_rail", "tram", "subway", "narrow_gauge") \
                and tg.get("tunnel") in (None, "no"):
            for key, idx in split_polyline(pts):
                chunks[key]["rl"].append([list(pts[i]) for i in idx])
                stats["rail_pieces"] += 1
        elif closed and "highway" not in tg:
            kind = area_kind(tg)
            if kind:
                ring = clean_ring(pts)
                if len(ring) >= 3 and abs(signed_area(ring)) >= 9.0:
                    chunks[chunk_of(*centroid(ring))]["a"].append(
                        {"k": kind, "p": [list(p) for p in ring]})
                    stats["areas"] += 1
        # POIs (also on buildings)
        am, shop = tg.get("amenity"), tg.get("shop")
        if (am in POI_AMENITY or shop) and closed:
            ring = clean_ring(pts)
            if len(ring) >= 3:
                cx, cz = centroid(ring)
                chunks[chunk_of(cx, cz)]["poi"].append(
                    {"k": poi_kind(am, shop), "n": tg.get("name", ""),
                     "x": round(cx, 2), "z": round(cz, 2)})
                stats["pois"] += 1

    # --- pass 3: nodes (signals, stops, crossings, POI points)
    signals = []
    stop_ids = set()
    for nd in nodes:
        tg = nd.get("tags", {})
        x, z = proj(nd["lat"], nd["lon"])
        hw = tg.get("highway")
        if hw == "traffic_signals":
            signals.append({"id": nd["id"], "x": x, "z": z})
        elif hw == "stop":
            stop_ids.add(nd["id"])
            dx, dz, w = tangent(nd["id"])
            chunks[chunk_of(x, z)]["st"].append({"i": nd["id"], "x": x, "z": z, "dx": dx, "dz": dz, "w": w})
            stats["stops"] += 1
        elif hw == "crossing":
            dx, dz, w = tangent(nd["id"])
            if w:
                chunks[chunk_of(x, z)]["cr"].append({"x": x, "z": z, "dx": dx, "dz": dz, "w": w})
                stats["crossings"] += 1
        am, shop = tg.get("amenity"), tg.get("shop")
        if am in POI_AMENITY or shop:
            chunks[chunk_of(x, z)]["poi"].append(
                {"k": poi_kind(am, shop), "n": tg.get("name", ""), "x": x, "z": z})
            stats["pois"] += 1

    # signals within 35 m belong to one intersection ("group") -> one shared light cycle
    group_of = {}
    next_group = 0
    for i, s in enumerate(signals):
        if i in group_of:
            continue
        group_of[i] = next_group
        for j in range(i + 1, len(signals)):
            if j not in group_of and dist((s["x"], s["z"]), (signals[j]["x"], signals[j]["z"])) <= 35.0:
                group_of[j] = next_group
        next_group += 1
    for i, s in enumerate(signals):
        dx, dz, w = tangent(s["id"])
        chunks[chunk_of(s["x"], s["z"])]["sg"].append(
            {"i": s["id"], "g": group_of[i], "x": s["x"], "z": s["z"], "dx": dx, "dz": dz, "w": w})
        stats["signals"] += 1
    stats["signal_groups"] = next_group

    sig_group = {signals[i]["id"]: group_of[i] for i in range(len(signals))}
    graph = build_graph(road_ways, node_use, sig_group, stop_ids)
    stats["graph_nodes"] = len(graph["nodes"])
    stats["graph_edges"] = len(graph["edges"])

    meta = {
        "version": 1,
        "chunk_size": CHUNK_SIZE,
        "origin": {"lat": lat0, "lon": lon0},
        "bbox": list(bbox),
        "synthetic": bool(raw.get("synthetic", False)),
        "attribution": "Map data © OpenStreetMap contributors (ODbL) — openstreetmap.org/copyright",
        "chunks": sorted([k[0], k[1], len(v["b"])] for k, v in chunks.items()),
        "stats": dict(stats),
    }
    return meta, chunks, streets, graph


def write_world(out_dir, meta, chunks, streets, graph):
    cdir = os.path.join(out_dir, "chunks")
    os.makedirs(cdir, exist_ok=True)
    for old in glob.glob(os.path.join(cdir, "c_*" + EXT)):
        os.remove(old)

    def dump(path, obj):
        with open(path, "w", encoding="utf-8") as f:
            json.dump(obj, f, ensure_ascii=False, separators=(",", ":"))

    for (cx, cz), data in chunks.items():
        dump(os.path.join(cdir, f"c_{cx}_{cz}{EXT}"), {"cx": cx, "cz": cz, **data})
    dump(os.path.join(out_dir, "streets" + EXT), streets)
    dump(os.path.join(out_dir, "graph" + EXT), graph)
    services = [p for data in chunks.values() for p in data["poi"] if p["k"] in SERVICE_KINDS]
    dump(os.path.join(out_dir, "services" + EXT), sorted(services, key=lambda p: (p["k"], p["x"], p["z"])))
    dump(os.path.join(out_dir, "meta" + EXT), meta)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("input", help="Overpass JSON from fetch_osm.py")
    ap.add_argument("--out", default="data/world")
    ap.add_argument("--bbox", help="south,west,north,east (overrides the one stored in the input)")
    args = ap.parse_args()
    with open(args.input, encoding="utf-8") as f:
        raw = json.load(f)
    bbox = [float(v) for v in args.bbox.split(",")] if args.bbox else None
    meta, chunks, streets, graph = convert(raw, bbox)
    write_world(args.out, meta, chunks, streets, graph)
    print(f"{len(chunks)} chunks -> {args.out}", file=sys.stderr)
    for k, v in sorted(meta["stats"].items()):
        print(f"  {k}: {v}", file=sys.stderr)


if __name__ == "__main__":
    main()
