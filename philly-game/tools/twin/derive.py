"""From the downloaded sources to the small files convert.py applies (stage 23).

    source/twin/usgs_3dep_lpc/*.laz            ->  source/twin/derived/<area>/buildings.json   {osm id: {h, eave, roof, points}}
                                                   source/twin/derived/<area>/trees.json       [{x, z, h, r}]
                                                   source/twin/derived/<area>/bridges.json     {osm id: [[arc, deck height]]}
    source/twin/phl_footprints/*.geojson|.shp  ->  buildings.json gets the City's height where LiDAR has none

and `apply_twin()` below changes the converted chunks accordingly, marking every changed value (`hs` 3 = LiDAR, 4 = City
footprint attributes; trees get source 3).  Nothing is applied for a building or tree the sources say nothing about."""
import glob
import json
import os

from . import footprints


def osm_buildings(chunk_files):
    """{osm id: ring} of the buildings in converted chunk files (ids are the OSM way ids)."""
    out = {}
    for p in chunk_files:
        with open(p, encoding="utf-8") as f:
            for b in json.load(f).get("b", []):
                out[b["i"]] = [tuple(pt) for pt in b["p"]]
    return out


def derive(area, chunk_files, source_dir, out_dir, frame, log=print):
    """Runs every layer whose files exist; returns {"buildings": n, "trees": n, "city": n} of what it produced."""
    os.makedirs(out_dir, exist_ok=True)
    rect = area.rect
    blds = osm_buildings(chunk_files)
    result = {"buildings": 0, "trees": 0, "city": 0}
    heights = {}
    laz = sorted(glob.glob(os.path.join(source_dir, "usgs_3dep_lpc", "*.la[sz]")))
    if laz:
        from . import lidar
        pts = lidar.concat([lidar.read_points(p, rect, frame) for p in laz])
        dtm = lidar.ground_model(pts, rect)
        inside = {i: r for i, r in blds.items() if area.contains(sum(p[0] for p in r) / len(r), sum(p[1] for p in r) / len(r))}
        heights = lidar.building_heights(inside, pts, dtm)
        trees = lidar.find_trees(pts, rect, inside)
        json.dump(trees, open(os.path.join(out_dir, "trees.json"), "w"))
        result["trees"] = len(trees)
        log("LiDAR: %d buildings measured, %d trees" % (len(heights), len(trees)))
    city = []
    for pattern, reader in (("*.geojson", footprints.read_geojson), ("*.json", footprints.read_geojson), ("*.shp", footprints.read_shapefile)):
        for p in sorted(glob.glob(os.path.join(source_dir, "phl_footprints", pattern))):
            city += reader(p, frame)
    if city:
        match, lonely = footprints.match_osm(blds, city)
        for bid, rec in match.items():
            if bid not in heights and rec.get("h"):
                heights[bid] = {"h": round(rec["h"], 2), "city": True}
                result["city"] += 1
        log("City footprints: %d matched, %d OSM buildings without a partner" % (len(match), lonely))
    json.dump({str(k): v for k, v in heights.items()}, open(os.path.join(out_dir, "buildings.json"), "w"))
    result["buildings"] = len(heights)
    return result


def apply_twin(chunks, twin_dir, area_rect, stats):
    """chunks: convert.py's {(cx, cz): data}.  Applies buildings.json and trees.json of `twin_dir` (see above)."""
    bpath = os.path.join(twin_dir, "buildings.json")
    if os.path.exists(bpath):
        meas = json.load(open(bpath))
        for data in chunks.values():
            for b in data["b"]:
                m = meas.get(str(b["i"]))
                if not m or not m.get("h"):
                    continue
                total = float(m["h"])
                shape = m.get("roof") if not m.get("city") else None
                if shape == "flat":
                    b["h"] = round(max(3.0, total), 2)
                    b.pop("r", None)
                    b.pop("rh", None)
                elif shape in ("gabled", "hipped"):
                    eave = min(max(float(m.get("eave", total * 0.7)), 3.0), total - 0.8)
                    b["h"] = round(eave, 2)                         # wall height up to the eave ...
                    b["r"] = "g" if shape == "gabled" else "h"
                    b["rh"] = round(total - eave, 2)                # ... and the roof on top
                else:
                    b["h"] = round(max(3.0, total - float(b.get("rh", 0.0))), 2)
                b["hs"] = 4 if m.get("city") else 3
                if shape:
                    b.pop("rs", None)
                stats["twin_buildings"] = stats.get("twin_buildings", 0) + 1
    tpath = os.path.join(twin_dir, "trees.json")
    if os.path.exists(tpath):
        x0, z0, x1, z1 = area_rect
        trees = json.load(open(tpath))
        for (cx, cz), data in chunks.items():
            data["tr"] = [t for t in data["tr"] if not (x0 <= t[0] < x1 and z0 <= t[1] < z1)]
        for t in trees:
            key = (int(t["x"] // 250), int(t["z"] // 250))
            if key in chunks:
                scale = max(0.5, min(1.6, t["h"] / 8.0))
                chunks[key]["tr"].append([round(t["x"], 1), round(t["z"], 1), round(scale, 2), 0, 0, 3])
                stats["twin_trees"] = stats.get("twin_trees", 0) + 1
