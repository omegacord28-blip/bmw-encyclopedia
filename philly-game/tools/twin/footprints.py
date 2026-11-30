"""Building footprints of the City of Philadelphia (stage 23): GeoJSON / ESRI Shapefile -> local polygons, and the
match with the OpenStreetMap buildings of the game (standard library only).

The field names of the City layer could not be read from the build machine (the host is blocked), so the attribute that
holds a building's height is looked for in FIELD_CANDIDATES (case-insensitive); change that table once the real field
names are known.  Heights in the file are taken in the unit given by `height_unit` ("m" or "ft").
"""
import json
import math
import os
import struct

from . import crs

FIELD_CANDIDATES = {
    "height": ["height", "bldg_height", "building_height", "max_hgt", "max_height", "ht", "hgt", "heightm", "height_m"],
    "ground": ["min_elev", "ground_elev", "base_elev", "elev_min", "gnd_elev"],
    "roof": ["max_elev", "roof_elev", "top_elev", "elev_max"],
    "levels": ["stories", "story", "floors", "num_stories", "levels"],
    "kind": ["feat_type", "bldg_type", "type", "category", "use"],
}
FT_TO_M = 1200.0 / 3937.0


def _pick(props, names):
    low = {k.lower(): v for k, v in props.items()}
    for n in names:
        if n in low and low[n] not in (None, "", 0):
            return low[n]
    return None


def attributes(props, height_unit="m"):
    """{"h": wall height in m or None, "levels": n or None, "kind": str or None} from a feature's attribute table."""
    h = _pick(props, FIELD_CANDIDATES["height"])
    if h is None:
        g, r = _pick(props, FIELD_CANDIDATES["ground"]), _pick(props, FIELD_CANDIDATES["roof"])
        if g is not None and r is not None:
            h = float(r) - float(g)
            height_unit = "ft" if height_unit == "ft" else "m"
    try:
        h = float(h) * (FT_TO_M if height_unit == "ft" else 1.0) if h is not None else None
    except (TypeError, ValueError):
        h = None
    lv = _pick(props, FIELD_CANDIDATES["levels"])
    try:
        lv = float(lv) if lv is not None else None
    except (TypeError, ValueError):
        lv = None
    return {"h": h if h and 0.5 < h < 450 else None, "levels": lv, "kind": _pick(props, FIELD_CANDIDATES["kind"])}


def _ring_to_local(ring, frame, system):
    return [frame.to_local(*crs.to_latlon(system, x, y)) for x, y in ring]


def read_geojson(path, frame, system="EPSG:4326", height_unit="m"):
    """-> [{"id", "ring": [(x, z)...] (outer ring of the biggest part), **attributes}]."""
    with open(path, encoding="utf-8") as f:
        gj = json.load(f)
    out = []
    for i, ft in enumerate(gj.get("features", [])):
        g = ft.get("geometry") or {}
        polys = g.get("coordinates") if g.get("type") == "MultiPolygon" else [g.get("coordinates")] if g.get("type") == "Polygon" else []
        if not polys:
            continue
        ring = max((p[0] for p in polys if p), key=lambda r: abs(_area(r)), default=None)
        if not ring or len(ring) < 4:
            continue
        rec = {"id": ft.get("id", ft.get("properties", {}).get("OBJECTID", i)), "ring": _ring_to_local(ring[:-1], frame, system)}
        rec.update(attributes(ft.get("properties") or {}, height_unit))
        out.append(rec)
    return out


def read_shapefile(path, frame, system="EPSG:2272", height_unit="ft"):
    """Polygon shapefile (.shp + .dbf next to it) -> the same records as read_geojson."""
    base = os.path.splitext(path)[0]
    with open(base + ".dbf", "rb") as f:
        dbf = f.read()
    nrec, hlen, rlen = struct.unpack("<IHH", dbf[4:12])
    fields, pos = [], 32
    while dbf[pos] != 0x0D:
        name = dbf[pos:pos + 11].split(b"\0")[0].decode("ascii", "replace")
        fields.append((name, dbf[pos + 16]))
        pos += 32
    rows = []
    for r in range(nrec):
        rec = dbf[hlen + r * rlen: hlen + (r + 1) * rlen]
        if rec[:1] == b"*":
            rows.append(None)
            continue
        off, props = 1, {}
        for (name, _t), width in zip(fields, [dbf[32 + k * 32 + 16] for k in range(len(fields))]):
            props[name] = rec[off:off + width].decode("latin-1").strip()
            off += width
        rows.append(props)
    with open(base + ".shp", "rb") as f:
        shp = f.read()
    out, pos, idx = [], 100, 0
    while pos + 8 <= len(shp):
        _num, clen = struct.unpack(">ii", shp[pos:pos + 8])
        body = shp[pos + 8: pos + 8 + clen * 2]
        pos += 8 + clen * 2
        props = rows[idx] if idx < len(rows) else None
        idx += 1
        if props is None or struct.unpack("<i", body[:4])[0] not in (5, 15, 25):
            continue
        nparts, npts = struct.unpack("<ii", body[36:44])
        parts = list(struct.unpack("<%di" % nparts, body[44:44 + 4 * nparts])) + [npts]
        pts = struct.unpack("<%dd" % (2 * npts), body[44 + 4 * nparts: 44 + 4 * nparts + 16 * npts])
        coords = [(pts[2 * k], pts[2 * k + 1]) for k in range(npts)]
        rings = [coords[parts[k]:parts[k + 1]] for k in range(nparts)]
        outer = [r for r in rings if _area(r) < 0]                          # shapefile outer rings run clockwise
        ring = max(outer or rings, key=lambda r: abs(_area(r)))
        if len(ring) < 4:
            continue
        rec = {"id": idx - 1, "ring": _ring_to_local(ring[:-1], frame, system)}
        rec.update(attributes(props, height_unit))
        out.append(rec)
    return out


def _area(ring):
    s = 0.0
    for k in range(len(ring)):
        a, b = ring[k], ring[(k + 1) % len(ring)]
        s += a[0] * b[1] - b[0] * a[1]
    return s / 2.0


def _centroid(ring):
    return (sum(p[0] for p in ring) / len(ring), sum(p[1] for p in ring) / len(ring))


def _inside(x, z, ring):
    ins = False
    for k in range(len(ring)):
        ax, az = ring[k]
        bx, bz = ring[(k + 1) % len(ring)]
        if (az <= z < bz or bz <= z < az) and x < ax + (z - az) / (bz - az) * (bx - ax):
            ins = not ins
    return ins


def match_osm(osm_buildings, city, min_share=0.5):
    """osm_buildings = {id: ring}, city = records of read_*.  A city footprint belongs to the OSM building that contains
    its centroid (and vice versa) when the two areas are within a factor of 2 of each other.  Returns
    {osm id: city record} and a count of OSM buildings that found no partner."""
    cell = 60.0
    grid = {}
    for rec in city:
        cx, cz = _centroid(rec["ring"])
        grid.setdefault((math.floor(cx / cell), math.floor(cz / cell)), []).append(rec)
    out, lonely = {}, 0
    for bid, ring in osm_buildings.items():
        xs = [p[0] for p in ring]
        zs = [p[1] for p in ring]
        a_osm = abs(_area(ring))
        best = None
        for gx in range(math.floor(min(xs) / cell), math.floor(max(xs) / cell) + 1):
            for gz in range(math.floor(min(zs) / cell), math.floor(max(zs) / cell) + 1):
                for rec in grid.get((gx, gz), ()):
                    cx, cz = _centroid(rec["ring"])
                    if not _inside(cx, cz, ring):
                        continue
                    a_city = abs(_area(rec["ring"]))
                    share = min(a_osm, a_city) / max(a_osm, a_city, 1e-6)
                    if share >= min_share and (best is None or share > best[0]):
                        best = (share, rec)
        if best:
            out[bid] = best[1]
        else:
            lonely += 1
    return out, lonely
