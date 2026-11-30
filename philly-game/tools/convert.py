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
    places.osmc                 every named place: [{k, n, x, z, t (shop type)}]
    chunks/c_<cx>_<cz>.osmc     one file per 250x250 m chunk: b buildings, r roads (with sidewalk spans
                                sp/sn), a areas, wl streams/rivers, tr trees, rl rails, sg/st/cr signals,
                                stop signs, crossings, poi places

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

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # also under python -I
import world_index as wi  # noqa: E402
import terrain_field as tfield  # noqa: E402
import houses as houses_mod  # noqa: E402

CHUNK_SIZE = 250.0
EARTH_R = 6378137.0
EXT = ".osmc"

TUNNEL_SIDE = 3.0      # m: clear width beside the road inside a tunnel (game: chunk_builder.gd TUNNEL_SIDE)
WATER_DEPTH = 1.4      # m: lake / river beds are cut this far below the surface (game: chunk_builder.gd)
LEVEL_H = 3.2          # m per building:levels
DEFAULT_H = 7.0        # m when no height information
DEFAULT_ROOF_H = 2.5   # m for pitched roofs without roof:height
LANE_W = 3.5
SIDEWALK_W = 2.0
CURB_W = 0.15          # sloped curb face between road and sidewalk
MAX_TREES_PER_CHUNK = 650

DRIVABLE = {
    "motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link",
    "secondary", "secondary_link", "tertiary", "tertiary_link", "unclassified",
    "residential", "service", "living_street",
}
WALKWAY = {"footway", "pedestrian", "path", "cycleway", "steps", "track", "bridleway"}
STREET_TREE_ROADS = {"residential", "tertiary", "secondary", "unclassified", "living_street"}
HOUSE_TAGS = {"house", "detached", "semidetached_house", "residential", "terrace", "bungalow"}
NOT_A_HOUSE_KEYS = ("shop", "amenity", "office", "tourism", "craft", "industrial", "man_made", "leisure", "healthcare")
HOUSE_MIN_AREA, HOUSE_MAX_AREA, HOUSE_MAX_H = 45.0, 450.0, 10.5      # what the game dresses as an American house
CANOPY_TAGS = {"roof", "carport", "canopy"}
METAL_TAGS = {"industrial", "warehouse", "factory", "hangar", "barn", "shed", "garage", "garages", "service",
              "static_caravan", "manufacture", "storage_tank", "farm_auxiliary", "silo"}
GLASS_TAGS = {"commercial", "office", "hotel", "hospital", "university", "civic", "public", "government",
              "supermarket", "retail"}
# open land that gets trees: (spacing m, keep probability, scale range, conifer share)
TREE_AREAS = {
    "wood": (9.0, 0.85, (0.9, 1.35), 0.25),
    "scrub": (10.0, 0.5, (0.45, 0.8), 0.0),
    "park": (22.0, 0.6, (0.8, 1.3), 0.1),
    "golf": (30.0, 0.4, (0.8, 1.2), 0.0),
    "cemetery": (18.0, 0.5, (0.8, 1.2), 0.15),
    "grass": (45.0, 0.3, (0.8, 1.25), 0.1),
}
STREAM_W = {"stream": 2.5, "river": 18.0, "canal": 8.0}
# stage 23: barrier ways -> (kind code, default height m). The game draws them as real fences, walls, hedges, rails.
BARRIERS = {"fence": (1, 1.8), "wall": (2, 1.8), "city_wall": (2, 3.0), "hedge": (3, 1.4), "retaining_wall": (4, 1.5),
            "guard_rail": (5, 0.8), "jersey_barrier": (6, 0.8), "handrail": (7, 1.0)}
CALMING_KINDS = {"bump", "hump", "table", "cushion"}
MAX_BARRIER_LEN = 600.0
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
        hs = 0                      # a mapped height
    elif levels:
        h = levels * LEVEL_H
        hs = 1                      # derived from the number of storeys (3.2 m each)
    else:
        h = DEFAULT_H
        hs = 2                      # a guess: nothing is known about this building's height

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
    if hs:
        out["hs"] = hs
    if "roof:shape" not in tags:
        out["rs"] = 1               # roof shape not mapped: the game picks one by the building's kind
    if min_h > 0:
        out["m"] = round(min_h, 2)
    if roof and rh > 0:
        out["r"] = roof
        out["rh"] = round(rh, 2)
    col = tags.get("building:colour") or tags.get("building:color")
    if col and re.fullmatch(r"#[0-9a-fA-F]{6}", col):
        out["c"] = col.lower()
    kind = str(tags.get("building", "")).lower()
    if kind in CANOPY_TAGS:                      # open-sided shelter: a roof slab on nothing
        h = min(max(h_tag or 4.5, 3.0), 12.0)
        out["h"] = round(h, 2)
        out["m"] = round(h - 0.4, 2)
        out.pop("r", None)
        out.pop("rh", None)
    return out


def object_kind(tags):
    """The kind of a small street object that stands on one node, or None."""
    hw = tags.get("highway")
    if hw == "street_lamp":
        return "lamp"
    if hw == "give_way":
        return "yield"
    if hw == "bus_stop":
        return "busstop"
    bar = tags.get("barrier")
    if bar == "bollard":
        return "bollard"
    if bar in ("gate", "lift_gate", "cycle_barrier", "block"):
        return "gate"
    am = tags.get("amenity")
    if am == "bench":
        return "bench"
    if am in ("post_box", "letter_box"):
        return "postbox"
    if am in ("waste_basket", "waste_disposal"):
        return "bin"
    if am == "bicycle_parking":
        return "bike"
    if tags.get("emergency") == "fire_hydrant":
        return "hydrant"
    if tags.get("traffic_calming") in CALMING_KINDS:
        return "bump"
    if tags.get("man_made") == "flagpole":
        return "flag"
    if tags.get("leisure") == "picnic_table":
        return "picnic"
    if tags.get("traffic_sign") and hw != "stop":
        return "sign"
    return None


def wall_kind(tags, height, area):
    """0 brick/siding, 1 glass/modern, 2 corrugated metal."""
    kind = str(tags.get("building", "")).lower()
    if kind in METAL_TAGS or (kind == "retail" and area > 1500):
        return 2
    if kind in GLASS_TAGS or height >= 30 or (kind in ("apartments", "residential") and height >= 24):
        return 1
    return 0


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
    ws = 0                                   # width source: 0 mapped width, 1 from the mapped lane count, 2 a class default
    if width is None:
        ws = 1 if parse_num(tags.get("lanes")) else 2
        width = lanes * LANE_W
        if hw == "service":
            width = 4.0
        else:
            width = max(width, 6.0 if hw in ("residential", "living_street", "unclassified") else 5.0)
    sd = sidewalk_sides(tags, hw)
    out = {"hw": hw, "w": round(width, 2), "l": lanes, "o": o, "sw": 1 if sd == 3 else 0, "sd": sd,
           "br": 1 if tags.get("bridge") not in (None, "no") else 0}
    if ws:
        out["ws"] = ws
    srf = surface_class(tags)
    if srf:
        out["s"] = srf
    return out


def surface_class(tags):
    """0 asphalt, 1 concrete / paving, 2 unpaved."""
    s = str(tags.get("surface", "")).lower()
    if s in ("concrete", "concrete:plates", "concrete:lanes", "paving_stones", "sett", "cobblestone",
             "bricks", "paved_stones"):
        return 1
    if s in ("dirt", "gravel", "unpaved", "ground", "grass", "sand", "fine_gravel", "compacted", "earth",
             "mud", "pebblestone", "woodchips"):
        return 2
    return 0


def sidewalk_sides(tags, hw):
    """Bitmask of sidewalk sides: 1 = positive-normal side (OSM right), 2 = negative-normal side (OSM left).
    Untagged roads of ordinary classes get both; motorways / ramps / driveways none."""
    def yes(v):
        return str(v).lower() in ("yes", "both", "left", "right", "separate", "lane")
    v = str(tags.get("sidewalk", "")).lower()
    mask = None
    if v in ("both", "yes"):
        mask = 3
    elif v == "right":
        mask = 1
    elif v == "left":
        mask = 2
    elif v in ("no", "none"):
        mask = 0
    elif v == "separate":
        mask = 0
    side = (1 if yes(tags.get("sidewalk:right")) or yes(tags.get("sidewalk:both")) else 0) | \
           (2 if yes(tags.get("sidewalk:left")) or yes(tags.get("sidewalk:both")) else 0)
    if mask is None and side:
        mask = side
    if mask is None:
        mask = 0 if hw in NO_SIDEWALK else 3
    return mask


def area_info(tags):
    """(kind drawn by the game, tree class for scattering or None)."""
    nat = tags.get("natural")
    lu = tags.get("landuse")
    lei = tags.get("leisure")
    if (nat == "water" or tags.get("waterway") == "riverbank" or lu in ("reservoir", "basin")):
        return "water", None
    if lei == "swimming_pool":
        return "pool", None
    if lei in ("park", "garden", "nature_reserve"):
        return "park", "park"
    if lei == "golf_course":
        return "park", "golf"
    if lei in ("pitch", "playground"):
        return "pitch", None
    if nat == "wood" or lu == "forest":
        return "wood", "wood"
    if nat in ("scrub", "wetland"):
        return "scrub", "scrub"
    if nat == "sand":
        return "sand", None
    if nat == "grassland":
        return "grass", "grass"
    if lu == "cemetery":
        return "grass", "cemetery"
    if lu in ("grass", "meadow", "village_green", "recreation_ground", "orchard", "farmland", "greenfield",
              "education", "institutional", "religious"):
        return "grass", "grass"
    if lu in ("commercial", "retail", "garages"):
        return "commercial", None
    if lu in ("industrial", "railway", "military", "quarry", "construction", "brownfield", "landfill"):
        return "industrial", None
    if lu == "residential":
        return "residential", None
    if tags.get("amenity") == "parking" or tags.get("parking") in ("surface", "multi-storey"):
        return "parking", None
    return None, None


def area_kind(tags):
    return area_info(tags)[0]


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
            edge = {"a": a, "b": b, "p": [list(p) for p in seg], "w": prm["w"],
                    "l": prm["l"], "o": 1 if prm["o"] else 0, "sw": prm["sw"], "hw": prm["hw"],
                    "n": r["name"]}
            if r.get("z"):      # bridge / tunnel: height of the road at every vertex
                edge["z"] = r["z"][c0:c1 + 1]
            edges.append(edge)
            for nid, p in ((a, seg[0]), (b, seg[-1])):
                nodes[nid] = [nid, p[0], p[1], sig_group.get(nid, -1), 1 if nid in stop_ids else 0]
    return {"nodes": list(nodes.values()), "edges": edges}


# ----------------------------------------------------------------- terrain: structures, water
def is_tunnel(tags):
    return tags.get("tunnel") not in (None, "no", "building_passage")


def corridor_ring(pts, half):
    """Closed ring around a polyline (used to find the chunks a corridor touches)."""
    left, right = [], []
    for i, p in enumerate(pts):
        a, b = pts[max(i - 1, 0)], pts[min(i + 1, len(pts) - 1)]
        d = dist(a, b) or 1.0
        nx, nz = -(b[1] - a[1]) / d, (b[0] - a[0]) / d
        left.append((p[0] + nx * half, p[1] + nz * half))
        right.append((p[0] - nx * half, p[1] - nz * half))
    return left + right[::-1]


def water_level(ring, terrain):
    """Surface height of a lake / river polygon: the lowest ground on its shore. None when the shore
    varies by more than 2 m (a long river polygon that runs downhill has no single level)."""
    hs = []
    n = len(ring)
    for i in range(n):
        a, b = ring[i], ring[(i + 1) % n]
        steps = max(1, int(dist(a, b) // 25))
        for k in range(steps):
            t = k / steps
            hs.append(terrain.height(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
    if not hs or max(hs) - min(hs) > 2.0:
        return None
    return round(min(hs), 2)


def portal_height(terrain, end, inner):
    """Road level at a tunnel portal: the lowest ground within 18 m outside the end (the OSM end node
    often already sits on the embankment above the tunnel)."""
    d = dist(end, inner) or 1.0
    ux, uz = (end[0] - inner[0]) / d, (end[1] - inner[1]) / d
    return min(terrain.height(end[0] + ux * s, end[1] + uz * s) for s in (0.0, 3.0, 6.0, 9.0, 12.0, 15.0, 18.0))


ROAD_BLEND = 5.0          # m over which the levelled ground eases back into the natural ground
SIDEWALK_REACH = 2.0 * 0.15 + 2.0 + 1.4      # kerb + pavement + kerb + a margin: the ground stays level under all of it


def road_corridors(chunks, stats):
    """Roads that lie on the ground (no bridges, tunnels, footpaths), widest first, each with the half-width
    of ground that must be level: the carriageway, its pavements and a margin of one lattice cell."""
    seen = set()
    roads = []
    for data in chunks.values():
        for r in data["r"]:
            if int(r.get("l", 2)) <= 0 or int(r.get("st", 0)) != 0 or int(r.get("br", 0)) == 1:
                continue
            key = (r.get("i"), tuple(r["p"][0]), len(r["p"]))
            if key in seen:
                continue
            seen.add(key)
            w = float(r.get("w", 7.0))
            paved = bool(r.get("sp") or r.get("sn"))
            flat = w * 0.5 + (SIDEWALK_REACH if paved else 1.0) + 2.0
            roads.append({"p": [tuple(p) for p in r["p"]], "flat": flat, "blend": ROAD_BLEND, "w": w})
    roads.sort(key=lambda x: -x["w"])
    stats["terrain_roads_levelled"] = len(roads)
    return roads


UNDER_CLEAR = 4.6         # m: less ground-to-deck clearance than this under a bridge means the DEM is filled in
UNDER_ANCHOR = 18.0       # m: how far outside the filled stretch the underpass road's own level is looked for
UNDER_SAMPLE = 2.0


def _sample_line(pts, step):
    """(x, z, arc) samples every `step` metres along a polyline (the end is included)."""
    out = []
    arc = 0.0
    for k in range(len(pts) - 1):
        a, b = pts[k], pts[k + 1]
        seg = dist(a, b)
        n = max(1, int(math.ceil(seg / step)))
        for m in range(0 if k == 0 else 1, n + 1):
            t = m / n
            out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, arc + seg * t))
        arc += seg
    return out


def underpass_cuts(chunks, lat, stats):
    """A bridge over a road: the 1 m DEM is a bare-earth model, so under a deck it is interpolated from one
    abutment to the other and the road below runs up an embankment to the deck's height (the cars could not
    drive under the bridge).  For every ground road (and path) that passes under a bridge deck where the
    ground comes closer than UNDER_CLEAR to the deck, the ground in a corridor along that road is cut down to
    the road's own level: a straight line between the lowest ground found UNDER_ANCHOR metres outside the
    filled stretch on either side (the real approach).  Returns the cut corridors; run before carve_roads."""
    bridges, ground, seen = [], [], set()
    for data in chunks.values():
        for r in data["r"]:
            key = (r.get("i"), tuple(r["p"][0]), len(r["p"]))
            if key in seen:
                continue
            seen.add(key)
            if int(r.get("st", 0)) == 1 and r.get("z"):
                bridges.append(r)
            elif int(r.get("st", 0)) == 0 and int(r.get("br", 0)) == 0 and len(r["p"]) >= 2:
                ground.append(r)
    cuts = []
    for b in bridges:
        bp = [tuple(p) for p in b["p"]]
        half = float(b.get("w", 7.0)) * 0.5 + 1.5
        bx0 = min(p[0] for p in bp) - half - 2.0
        bx1 = max(p[0] for p in bp) + half + 2.0
        bz0 = min(p[1] for p in bp) - half - 2.0
        bz1 = max(p[1] for p in bp) + half + 2.0
        barcs = wi.arcs_of(bp)
        for g in ground:
            gp = [tuple(p) for p in g["p"]]
            if max(p[0] for p in gp) < bx0 or min(p[0] for p in gp) > bx1 or max(p[1] for p in gp) < bz0 or min(p[1] for p in gp) > bz1:
                continue
            S = _sample_line(gp, UNDER_SAMPLE)
            filled = []
            for i, (x, z, _a) in enumerate(S):
                best, deck = 1e9, 0.0
                for k in range(len(bp) - 1):
                    ax, az = bp[k]
                    cx, cz = bp[k + 1]
                    dx, dz = cx - ax, cz - az
                    ll = dx * dx + dz * dz
                    t = 0.0 if ll < 1e-9 else min(max(((x - ax) * dx + (z - az) * dz) / ll, 0.0), 1.0)
                    d = math.hypot(x - (ax + dx * t), z - (az + dz * t))
                    if d < best:
                        best, deck = d, b["z"][k] + (b["z"][k + 1] - b["z"][k]) * t
                if best <= half and lat.height_at(x, z) > deck - UNDER_CLEAR:
                    filled.append((i, deck))
            if not filled:
                continue
            i0, i1 = filled[0][0], filled[-1][0]
            if i0 < 2 or i1 > len(S) - 3:          # the road ends at the bridge (it is the approach), not under it
                continue
            n_out = int(UNDER_ANCHOR / UNDER_SAMPLE)

            def anchor(rng):
                hs = [lat.height_at(S[j][0], S[j][1]) for j in rng if 0 <= j < len(S)]
                return min(hs) if hs else None
            h0 = anchor(range(i0 - n_out, i0))
            h1 = anchor(range(i1 + 1, i1 + 1 + n_out + 1))
            if h0 is None:
                h0 = h1
            if h1 is None:
                h1 = h0
            if h0 is None:
                continue
            lo, hi = max(i0 - 2, 0), min(i1 + 2, len(S) - 1)
            deck_min = min(d for _i, d in filled)
            floor0, floor1 = h0, h1
            if max(floor0, floor1) > deck_min - 3.2:          # no room for a car even after the cut: leave it
                stats["underpass_no_room"] = stats.get("underpass_no_room", 0) + 1
                continue
            a0, a1 = S[lo][2], S[hi][2]
            pts = [(S[j][0], S[j][1]) for j in range(lo, hi + 1)]
            zs = [floor0 + (floor1 - floor0) * (S[j][2] - a0) / max(a1 - a0, 0.1) for j in range(lo, hi + 1)]
            paved = bool(g.get("sp") or g.get("sn"))
            reach = float(g.get("w", 6.0)) * 0.5 + (SIDEWALK_REACH if paved else 1.0) + 1.5
            cuts.append((pts, zs, reach))
            stats["underpasses"] = stats.get("underpasses", 0) + 1
    for pts, zs, reach in cuts:
        lat.carve_corridor(pts, zs, reach)
    return cuts


def bake_terrain(raw_dir, out_dir, chunks, stats):
    """Writes the terrain tiles the game loads: the raw DEM with lake / river beds and tunnel corridors
    cut in, so Terrain.height() in the game is the truth everywhere (roads next to a tunnel portal,
    traffic, physics...). Features are taken from the converted chunks (each is listed in every chunk
    it touches; ids de-duplicate)."""
    lat = tfield.Lattice(raw_dir)
    underpass_cuts(chunks, lat, stats)
    stats["terrain_road_points_levelled"] = lat.carve_roads(road_corridors(chunks, stats))
    done = set()
    for data in chunks.values():
        for a in data["a"]:
            if a["k"] == "water" and "wy" in a and id(a) not in done:
                done.add(id(a))
                lat.carve_polygon(a["p"], a["wy"] - WATER_DEPTH)
                stats["water_beds"] = stats.get("water_beds", 0) + 1
        for tn in data["tn"]:
            if id(tn) not in done:
                done.add(id(tn))
                lat.carve_corridor(tn["p"], tn["z"], tn["w"] * 0.5 + TUNNEL_SIDE + 1.8)
    lat.write(out_dir, {"baked": "lake / river beds and tunnel cuts", "source_raw": os.path.basename(raw_dir)})
    stats["terrain_points_cut"] = lat.cut_points


def structure_heights(road_ways, terrain, stats):
    """Gives bridge and tunnel ways a height `z` per vertex and `st` (1 bridge, 2 tunnel).

    Bridge: the deck is a straight line between the abutments. A bridge may be several OSM ways end to
    end, or branch (ramps); the height of every node where bridge ways meet is solved so the deck is
    continuous (a node that also belongs to an ordinary road is an abutment: ground height there).
    Tunnel: the floor is the straight line between the two portals; the returned feature list also
    carries the height of the roof slab that is put on top (the ground in between is cut away by the game).
    Structures get no sidewalks."""
    tunnels = []
    bridges = [r for r in road_ways if r["prm"].get("br") == 1 and not r["tunnel"] and len(r["pts"]) >= 2]
    for r in road_ways:
        if r["prm"].get("br") == 1 or r["tunnel"]:
            r["prm"]["sd"] = 0
            r["prm"]["sw"] = 0

    def key(r, which):
        i = r["ids"][0] if which == 0 else r["ids"][-1]
        return i if i is not None else ("end", r["id"], which)

    bridge_ids = {id(r) for r in bridges}
    grade_nodes = set()
    for r in road_ways:
        if id(r) not in bridge_ids:
            grade_nodes.update(i for i in r["ids"] if i is not None)
    interior = set()
    for r in bridges:
        interior.update(i for i in r["ids"][1:-1] if i is not None)
    count = collections.Counter()
    pos = {}
    for r in bridges:
        for which in (0, 1):
            k = key(r, which)
            count[k] += 1
            pos[k] = r["pts"][0 if which == 0 else -1]
    height, free = {}, []
    for k in count:
        if k in grade_nodes or count[k] == 1 or k in interior or isinstance(k, tuple):
            height[k] = terrain.height(*pos[k])              # abutment
        else:
            free.append(k)
    nb = collections.defaultdict(list)
    length = {}
    for r in bridges:
        a, b = key(r, 0), key(r, 1)
        L = wi.arcs_of(r["pts"])[-1]
        length[id(r)] = L
        nb[a].append((b, max(L, 1.0)))
        nb[b].append((a, max(L, 1.0)))
    base = [height[k] for k in height] or [0.0]
    for k in free:
        height[k] = sum(base) / len(base)
    for _ in range(300):                      # harmonic relaxation of the free junctions
        for k in free:
            num = sum(height[o] / L for o, L in nb[k])
            den = sum(1.0 / L for o, L in nb[k])
            height[k] = num / den
    for r in bridges:
        arcs = wi.arcs_of(r["pts"])
        h0, h1 = height[key(r, 0)], height[key(r, 1)]
        L = max(arcs[-1], 0.1)
        r["z"] = [round(h0 + (h1 - h0) * a / L, 2) for a in arcs]
        r["st"] = 1
        stats["bridge_ways"] += 1
        stats["bridge_metres"] += int(arcs[-1])

    for r in road_ways:
        if not r["tunnel"]:
            continue
        pts = r["pts"]
        arcs = wi.arcs_of(pts)
        h0 = portal_height(terrain, pts[0], pts[1])
        h1 = portal_height(terrain, pts[-1], pts[-2])
        L = max(arcs[-1], 0.1)
        floor = [h0 + (h1 - h0) * a / L for a in arcs]
        half = r["prm"]["w"] * 0.5 + 1.0
        tops = []
        for i, p in enumerate(pts):
            a, b = pts[max(i - 1, 0)], pts[min(i + 1, len(pts) - 1)]
            d = dist(a, b) or 1.0
            nx, nz = -(b[1] - a[1]) / d, (b[0] - a[0]) / d
            ground = max(terrain.height(p[0] + nx * o, p[1] + nz * o) for o in (-half, 0.0, half))
            tops.append(round(max(ground + 0.2, floor[i] + 6.5), 2))      # at least 5 m of clearance
        r["z"] = [round(f, 2) for f in floor]
        r["st"] = 2
        tunnels.append({"p": [list(p) for p in pts], "w": r["prm"]["w"], "z": r["z"], "top": tops})
        stats["tunnel_ways"] += 1
    return tunnels


# ----------------------------------------------------------------- main conversion
def convert(raw, bbox_arg=None, decor_trees=True, terrain=None):
    """decor_trees: also plant trees by rule where OSM has none (along residential streets, in house
    yards). Trees that OSM maps (natural=tree, tree rows) and trees inside mapped woods / parks /
    grass are always placed."""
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
                    # holes are ignored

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
        "b": [], "r": [], "a": [], "rl": [], "sg": [], "st": [], "cr": [], "poi": [], "wl": [], "tr": [], "tn": [],
        "fe": [], "ob": []})
    streets = []
    stats = collections.Counter()

    # --- pass 1: roads (need whole-way info for junction detection)
    road_ways = []
    node_use = collections.Counter()
    for w_ in ways:
        tg = w_["tags"]
        hw = tg.get("highway")
        tunnel = is_tunnel(tg) and terrain is not None      # needs the terrain to know how deep it runs
        if (hw in DRIVABLE or hw in WALKWAY) and (tg.get("tunnel") in (None, "no") or tunnel):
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
                    prm["sd"] = ((prm["sd"] & 1) << 1) | ((prm["sd"] & 2) >> 1)   # direction flipped
            else:
                if tg.get("footway") == "crossing" or tg.get("footway") == "sidewalk":
                    continue  # crossings are drawn from nodes; sidewalks are generated
                prm = {"hw": hw, "w": 1.6 if hw not in ("steps", "track") else (1.2 if hw == "steps" else 3.0),
                       "l": 0, "o": 0, "sw": 0, "sd": 0,
                       "br": 1 if tg.get("bridge") not in (None, "no") else 0}
                srf = surface_class(tg)
                if srf or hw == "track":
                    prm["s"] = srf or 2
            road_ways.append({"id": w_["id"], "name": tg.get("name", ""), "pts": pts,
                              "ids": ids, "prm": prm, "tunnel": tunnel})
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

    # bridges and tunnels: their own height profile instead of following the ground
    tunnels = structure_heights(road_ways, terrain, stats) if terrain is not None else []
    for tn in tunnels:
        ring = corridor_ring(tn["p"], tn["w"] * 0.5 + TUNNEL_SIDE + 3.0)
        for key in wi.chunks_overlapping(ring, CHUNK_SIZE):
            chunks[key]["tn"].append(tn)

    roads = wi.RoadIndex()
    for r in road_ways:
        if r["prm"]["hw"] in DRIVABLE:
            roads.add_way(r["id"], r["pts"], r["prm"]["w"] * 0.5)

    street_tree_spots = []          # candidate (x, z) beside sidewalks, filtered once buildings are known
    for r in road_ways:
        prm = r["prm"]
        pts = r["pts"]
        arcs = wi.arcs_of(pts)
        spans = {}
        if prm["hw"] in DRIVABLE and prm["sd"]:
            for bit, side in ((1, 1), (2, -1)):
                if prm["sd"] & bit:
                    spans[bit] = wi.sidewalk_spans(pts, arcs, side, prm["w"] * 0.5, r["id"], roads,
                                                   CURB_W, SIDEWALK_W)
            if decor_trees and prm["hw"] in STREET_TREE_ROADS:
                rng = wi.make_rng(r["id"])
                junction_arcs = [arcs[i] for i, nid in enumerate(r["ids"])
                                 if nid is not None and node_use[nid] >= 2]
                for bit, side in ((1, 1), (2, -1)):
                    if bit not in spans:
                        continue
                    s_ = rng.uniform(6, 16)
                    while s_ < arcs[-1] - 6:
                        if wi.covered(spans[bit], s_) and rng.random() < 0.55 \
                                and all(abs(s_ - ja) > 12 for ja in junction_arcs):
                            x, z, nx, nz = wi.point_at(pts, arcs, s_)
                            off = prm["w"] * 0.5 + CURB_W + SIDEWALK_W + 1.3
                            street_tree_spots.append((x + nx * off * side, z + nz * off * side, rng.uniform(0.8, 1.2)))
                        s_ += rng.uniform(18, 28)
        for key, idx in split_polyline(pts):
            rec = {"i": r["id"], "n": r["name"], **prm,
                   "p": [list(pts[i]) for i in idx],
                   "k": [r["ids"][i] for i in idx]}
            if r.get("z"):
                rec["st"] = r["st"]
                rec["z"] = [r["z"][i] for i in idx]
            if prm["hw"] in DRIVABLE:
                rec["j"] = [n for n, i in enumerate(idx)
                            if r["ids"][i] is not None and node_use[r["ids"][i]] >= 2]
            if spans:
                a0, a1 = arcs[idx[0]], arcs[idx[-1]]
                sp = wi.clip_spans(spans.get(1, []), a0, a1)
                sn = wi.clip_spans(spans.get(2, []), a0, a1)
                if sp:
                    rec["sp"] = sp
                if sn:
                    rec["sn"] = sn
            chunks[key]["r"].append(rec)
            stats["road_pieces"] += 1
        if r["name"] and r["prm"]["hw"] in DRIVABLE:
            streets.append({"n": r["name"], "hw": r["prm"]["hw"], "p": [list(p) for p in r["pts"]]})

    # --- pass 2: buildings, areas, rails, water lines, tree rows, POIs from ways
    buildings = wi.BuildingIndex()
    houses = []                     # (id, centroid, area) of detached houses, for yard trees
    house_cands = []                # (record, ring) of every building that looks like a house (annotated below)
    all_rings = []                  # (id, ring) of every building
    tree_areas = []                 # (id, ring, tree class, tags)
    data_trees = []
    for w_ in ways:
        tg = w_["tags"]
        closed = len(w_["ll"]) > 3 and w_["ll"][0] == w_["ll"][-1]
        pts = [proj(*p) for p in w_["ll"]]
        if tg.get("building") not in (None, "no") and closed:
            ring = clean_ring(pts)
            if len(ring) >= 3 and abs(signed_area(ring)) >= 4.0:
                c = centroid(ring)
                prm = building_params(tg)
                kd = wall_kind(tg, prm["h"], abs(signed_area(ring)))
                rec = {"i": w_["id"], "p": [list(p) for p in ring], **prm}
                if kd:
                    rec["k"] = kd
                chunks[chunk_of(*c)]["b"].append(rec)
                buildings.add(ring)
                all_rings.append((w_["id"], ring))
                stats["buildings"] += 1
                bld = str(tg.get("building")).lower()
                area_ = abs(signed_area(ring))
                if (bld in HOUSE_TAGS or (bld == "yes" and not any(k in tg for k in NOT_A_HOUSE_KEYS))) \
                        and kd == 0 and "r" not in prm and "m" not in prm and prm["h"] <= HOUSE_MAX_H \
                        and HOUSE_MIN_AREA <= area_ <= HOUSE_MAX_AREA:
                    house_cands.append((rec, ring))
                if str(tg.get("building")).lower() in HOUSE_TAGS and 40 <= abs(signed_area(ring)) <= 450:
                    houses.append((w_["id"], c, abs(signed_area(ring))))
        elif tg.get("railway") in ("rail", "light_rail", "tram", "subway", "narrow_gauge") \
                and tg.get("tunnel") in (None, "no"):
            zs = None
            if terrain is not None and tg.get("bridge") not in (None, "no") and len(pts) >= 2:
                # a railway bridge: straight between the abutments
                arcs = wi.arcs_of(pts)
                h0, h1 = terrain.height(*pts[0]), terrain.height(*pts[-1])
                zs = [round(h0 + (h1 - h0) * a / max(arcs[-1], 0.1), 2) for a in arcs]
                stats["rail_bridges"] += 1
            for key, idx in split_polyline(pts):
                if zs:
                    chunks[key]["rl"].append({"p": [list(pts[i]) for i in idx], "z": [zs[i] for i in idx]})
                else:
                    chunks[key]["rl"].append([list(pts[i]) for i in idx])
                stats["rail_pieces"] += 1
        elif tg.get("waterway") in STREAM_W and tg.get("tunnel") in (None, "no") and not closed \
                and tg.get("layer") not in ("-1", "-2"):
            width = parse_length(tg.get("width")) or STREAM_W[tg["waterway"]]
            for key, idx in split_polyline(pts):
                chunks[key]["wl"].append({"w": round(width, 1), "p": [list(pts[i]) for i in idx]})
                stats["water_lines"] += 1
        elif tg.get("natural") == "tree_row" and not closed and len(pts) >= 2:
            arcs = wi.arcs_of(pts)
            rng = wi.make_rng(w_["id"])
            s_ = 2.0
            while s_ < arcs[-1]:
                x, z, _, _ = wi.point_at(pts, arcs, s_)
                data_trees.append((x, z, rng.uniform(0.85, 1.15), 0))
                s_ += 7.0
        elif closed and "highway" not in tg:
            kind, tkey = area_info(tg)
            if kind:
                ring = clean_ring(pts)
                min_area = 3.0 if kind == "pool" else 9.0
                if len(ring) >= 3 and abs(signed_area(ring)) >= min_area:
                    rec = {"k": kind, "p": [list(p) for p in ring]}
                    if kind == "water" and terrain is not None:
                        wy = water_level(ring, terrain)
                        if wy is not None:
                            rec["wy"] = wy              # flat surface; the game cuts the bed below it
                            stats["water_levelled"] += 1
                    for key in wi.chunks_overlapping(ring, CHUNK_SIZE):   # the game clips it to each chunk
                        chunks[key]["a"].append(rec)
                    stats["areas"] += 1
                    stats["areas_" + kind] += 1
                    if tkey:
                        tree_areas.append((w_["id"], ring, tkey, tg))
        # fences, walls, hedges, guard rails (stage 23)
        bar = tg.get("barrier")
        if bar in BARRIERS and len(pts) >= 2 and tg.get("building") in (None, "no"):
            kind_code, h_default = BARRIERS[bar]
            h_tag = parse_length(tg.get("height"))
            line = pts + ([pts[0]] if closed and len(pts) > 2 else [])
            if sum(dist(line[i], line[i + 1]) for i in range(len(line) - 1)) <= MAX_BARRIER_LEN:
                for key, idx in split_polyline(line):
                    rec = {"k": kind_code, "h": round(min(max(h_tag or h_default, 0.3), 8.0), 2),
                           "p": [list(line[i]) for i in idx]}
                    if h_tag is None:
                        rec["hs"] = 2           # height not mapped: the usual one for this kind
                    chunks[key]["fe"].append(rec)
                    stats["barrier_pieces"] += 1
                    stats["barrier_" + bar] += 1
        # POIs (also on buildings)
        am, shop = tg.get("amenity"), tg.get("shop")
        if (am in POI_AMENITY or shop) and closed:
            ring = clean_ring(pts)
            if len(ring) >= 3:
                cx, cz = centroid(ring)
                chunks[chunk_of(cx, cz)]["poi"].append(
                    {"k": poi_kind(am, shop), "n": tg.get("name", ""),
                     "x": round(cx, 2), "z": round(cz, 2), **({"t": shop} if shop else {})})
                stats["pois"] += 1

    # --- pass 3: nodes (signals, stops, crossings, trees, POI points)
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
        elif tg.get("natural") == "tree":
            conifer = str(tg.get("leaf_type", "")).lower() == "needleleaved"
            data_trees.append((x, z, wi.make_rng(nd["id"]).uniform(0.85, 1.2), 1 if conifer else 0))
        kind = object_kind(tg)
        if kind:
            rec = {"k": kind, "x": x, "z": z}
            dx, dz, w = tangent(nd["id"])
            if w:
                rec.update({"dx": dx, "dz": dz, "w": w})
            if kind == "sign":
                rec["v"] = str(tg.get("traffic_sign", ""))[:24]
            elif kind == "bump":
                rec["v"] = tg.get("traffic_calming")
            chunks[chunk_of(x, z)]["ob"].append(rec)
            stats["objects"] += 1
            stats["object_" + kind] += 1
        am, shop = tg.get("amenity"), tg.get("shop")
        if am in POI_AMENITY or shop:
            chunks[chunk_of(x, z)]["poi"].append(
                {"k": poi_kind(am, shop), "n": tg.get("name", ""), "x": x, "z": z,
                 **({"t": shop} if shop else {})})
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

    # --- pass 4: trees
    trees = collections.defaultdict(list)
    for x, z, sc, t in data_trees:
        trees[chunk_of(x, z)].append(wi.tree_tuple(x, z, sc, t, roads) + [0])
        stats["trees_mapped"] += 1
    for wid, ring, tkey, tg in tree_areas:
        spacing, keep, scale, conifer = TREE_AREAS[tkey]
        leaf = str(tg.get("leaf_type", "")).lower()
        if leaf == "needleleaved":
            conifer = 1.0
        elif leaf == "mixed":
            conifer = 0.5
        for t in wi.scatter_polygon(ring, spacing, keep, wi.make_rng(wid), roads, buildings, scale, conifer):
            trees[chunk_of(t[0], t[1])].append(list(t) + [1])
            stats["trees_in_" + tkey] += 1
    street_reach = [(r["pts"], r["prm"]["w"] * 0.5 + ((2.0 * CURB_W + SIDEWALK_W) if r["prm"]["sd"] else 0.5))
                    for r in road_ways if r["prm"]["hw"] in DRIVABLE and r["prm"]["hw"] != "service"
                    and not r["prm"].get("br") and not r["tunnel"]]
    houses_mod.annotate(house_cands, all_rings, street_reach, stats)
    if decor_trees:
        for wid, c, area in houses:
            rng = wi.make_rng(wid)
            if rng.random() < 0.3:
                ang = rng.uniform(0, 2 * math.pi)
                d = math.sqrt(area) * 0.5 + rng.uniform(4.0, 7.5)
                x, z = c[0] + math.cos(ang) * d, c[1] + math.sin(ang) * d
                if not buildings.contains(x, z, 1.5) and roads.clearance(x, z) > 3.0:
                    trees[chunk_of(x, z)].append(wi.tree_tuple(x, z, rng.uniform(0.7, 1.15), 0, roads) + [2])
                    stats["trees_yards"] += 1
        for x, z, sc in street_tree_spots:
            if not buildings.contains(x, z, 1.0) and roads.clearance(x, z) > 0.8:
                trees[chunk_of(x, z)].append(wi.tree_tuple(x, z, sc, 0, roads) + [2])
                stats["trees_street"] += 1
    import random
    for key, lst in trees.items():
        if len(lst) > MAX_TREES_PER_CHUNK:
            stats["trees_thinned"] += len(lst) - MAX_TREES_PER_CHUNK
            random.Random(key[0] * 7919 + key[1]).shuffle(lst)
            del lst[MAX_TREES_PER_CHUNK:]
        chunks[key]["tr"] = lst
        stats["trees"] += len(lst)

    provenance(chunks, stats)
    sig_group = {signals[i]["id"]: group_of[i] for i in range(len(signals))}
    graph = build_graph(road_ways, node_use, sig_group, stop_ids)
    stats["graph_nodes"] = len(graph["nodes"])
    stats["graph_edges"] = len(graph["edges"])

    meta = {
        "version": 2,
        "chunk_size": CHUNK_SIZE,
        "origin": {"lat": lat0, "lon": lon0},
        "bbox": list(bbox),
        "synthetic": bool(raw.get("synthetic", False)),
        "attribution": "Map data © OpenStreetMap contributors (ODbL) — openstreetmap.org/copyright",
        "chunks": sorted([k[0], k[1], len(v["b"])] for k, v in chunks.items()),
        "stats": dict(stats),
    }
    # every chunk inside the bbox is walkable even when nothing is mapped there (no file): [cx0, cz0, cx1, cz1]
    x0, z0 = proj(bbox[2], bbox[1])     # north-west corner
    x1, z1 = proj(bbox[0], bbox[3])     # south-east corner
    meta["bounds"] = [chunk_of(x0, z0)[0], chunk_of(x0, z0)[1], chunk_of(x1, z1)[0], chunk_of(x1, z1)[1]]
    return meta, chunks, streets, graph


def provenance(chunks, stats):
    """Per chunk (`pv`) and map-wide (stats `prov_*`): how much of what the game shows comes from a mapped value
    and how much is a rule-based reconstruction.  Keys:
        b      buildings;  b_h1 height from storeys, b_h2 height guessed, b_roof_inferred roof not mapped,
               b_dressed houses whose door / garage / porch / lawn are rule-based
        r      road pieces;  r_w1 width from lanes, r_w2 width a class default
        tr_s0  trees mapped in OSM, tr_s1 scattered in a mapped wood/park/lawn, tr_s2 decoration (yards, street)
        fe, ob mapped barriers / street objects (all real)
    """
    for data in chunks.values():
        pv = collections.Counter()
        for b in data["b"]:
            pv["b"] += 1
            if b.get("hs"):
                pv["b_h%d" % b["hs"]] += 1
            pv["b_roof_inferred"] += b.get("rs", 0)
            pv["b_dressed"] += 1 if "t" in b else 0
        for r in data["r"]:
            pv["r"] += 1
            if r.get("ws"):
                pv["r_w%d" % r["ws"]] += 1
        for t in data["tr"]:
            pv["tr_s%d" % (t[5] if len(t) > 5 else 2)] += 1
        pv["fe"] += len(data["fe"])
        pv["ob"] += len(data["ob"])
        data["pv"] = {k: v for k, v in pv.items() if v}
    total = collections.Counter()
    for data in chunks.values():
        total.update(data["pv"])
    for k in [k for k in stats if str(k).startswith("prov_")]:
        del stats[k]                                    # idempotent: convert() and apply_twin() both call this
    for k, v in total.items():
        stats["prov_" + k] = v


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
    # every named place (restaurants, shops, banks, schools, churches...) for the map, labels and missions
    seen, places = set(), []
    for data in chunks.values():
        for p in data["poi"]:
            key = (p["n"], round(p["x"] / 20), round(p["z"] / 20))
            if p["n"] and key not in seen:
                seen.add(key)
                places.append(p)
    dump(os.path.join(out_dir, "places" + EXT), sorted(places, key=lambda p: (p["k"], p["n"], p["x"], p["z"])))
    dump(os.path.join(out_dir, "meta" + EXT), meta)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("input", help="Overpass JSON from fetch_osm.py / merge_osm.py, or an .osm.pbf extract")
    ap.add_argument("--out", default="data/world")
    ap.add_argument("--bbox", help="south,west,north,east (overrides the one stored in the input)")
    ap.add_argument("--terrain", default="source/terrain_raw",
                    help="raw terrain tiles from dem_build.py; the tiles the game loads are written to "
                    "<out>/terrain with lake beds and tunnel cuts baked in (without raw tiles the ground, "
                    "bridges, tunnels and lakes stay flat)")
    ap.add_argument("--twin", help="folder with buildings.json / trees.json from tools/twin.py build (LiDAR, City footprints); "
                    "their values replace the rule-based ones and are marked hs 3 / 4, tree source 3")
    ap.add_argument("--twin-rect", default="2000,3250,2500,3750", help="x0,z0,x1,z1 (local metres) of the area the twin trees replace")
    ap.add_argument("--no-decor-trees", action="store_true",
                    help="only trees that OSM maps or that stand in mapped woods/parks/grass")
    args = ap.parse_args()
    if args.input.lower().endswith(".pbf"):
        import merge_osm
        raw = merge_osm.load_pbf(args.input)
    else:
        with open(args.input, encoding="utf-8") as f:
            raw = json.load(f)
    bbox = [float(v) for v in args.bbox.split(",")] if args.bbox else None
    terrain = tfield.TerrainField.load(args.terrain)
    print("terrain: %s" % (args.terrain if terrain else "none (flat ground)"), file=sys.stderr)
    meta, chunks, streets, graph = convert(raw, bbox, not args.no_decor_trees, terrain)
    if args.twin:
        from twin import derive
        derive.apply_twin(chunks, args.twin, [float(v) for v in args.twin_rect.split(",")], meta["stats"])
        provenance(chunks, meta["stats"])            # counted again with the twin values in
    write_world(args.out, meta, chunks, streets, graph)
    if terrain is not None:
        bake_terrain(args.terrain, os.path.join(args.out, "terrain"), chunks, meta["stats"])
    print(f"{len(chunks)} chunks -> {args.out}", file=sys.stderr)
    for k, v in sorted(meta["stats"].items()):
        print(f"  {k}: {v}", file=sys.stderr)


if __name__ == "__main__":
    main()
