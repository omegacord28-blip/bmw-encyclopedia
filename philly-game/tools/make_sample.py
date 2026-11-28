#!/usr/bin/env python3
"""Generate a SYNTHETIC city in Overpass `out geom` format.

This is NOT real map data. It exists so convert.py and the Godot project can be
tested without network access. The output carries "synthetic": true, which the
game shows on screen. Replace it with real data via fetch_osm.py + convert.py.

    python tools/make_sample.py --out raw/sample_osm.json
"""
import argparse
import json
import math
import os
import random

R = 6378137.0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bbox", default="40.045,-75.058,40.055,-75.042")
    ap.add_argument("--out", default="raw/sample_osm.json")
    ap.add_argument("--seed", type=int, default=7)
    args = ap.parse_args()
    rnd = random.Random(args.seed)
    s, w, n, e = (float(v) for v in args.bbox.split(","))
    lat0, lon0 = (s + n) / 2, (w + e) / 2
    cos0 = math.cos(math.radians(lat0))
    width = math.radians(e - w) * R * cos0
    height = math.radians(n - s) * R

    def ll(x, y):  # x east, y north (metres) -> lat/lon
        return lat0 + math.degrees(y / R), lon0 + math.degrees(x / (R * cos0))

    SX, SY = 90.0, 130.0
    cols, rows = int(width // SX), int(height // SY)
    xs = [(i - cols / 2) * SX for i in range(cols + 1)]
    ys = [(j - rows / 2) * SY for j in range(rows + 1)]
    mid = rows // 2  # the boulevard row

    elements = []
    coords = {}
    next_id = [1000]

    def new_id():
        next_id[0] += 1
        return next_id[0]

    def geom(pts):
        return [dict(zip(("lat", "lon"), ll(x, y))) for x, y in pts]

    inter = {}
    for i in range(cols + 1):
        for j in range(rows + 1):
            nid = new_id()
            inter[(i, j)] = nid
            coords[nid] = (xs[i], ys[j])

    def add_way(node_ids, tags):
        elements.append({"type": "way", "id": new_id(), "nodes": node_ids,
                         "geometry": geom([coords[k] for k in node_ids]), "tags": tags})

    def add_node(x, y, tags):
        nid = new_id()
        coords[nid] = (x, y)
        la, lo = ll(x, y)
        elements.append({"type": "node", "id": nid, "lat": la, "lon": lo, "tags": tags})
        return nid

    def signalized(i, j):
        return (j == mid and i % 2 == 0) or (i % 4 == 0 and j % 3 == 0)

    # E-W streets
    for j in range(rows + 1):
        ids = []
        for i in range(cols + 1):
            ids.append(inter[(i, j)])
            if j == mid and signalized(i, j) and i < cols:
                ids.append(add_node(xs[i] + 10, ys[j], {"highway": "crossing"}))
        tags = ({"highway": "primary", "name": "Sample Boulevard", "lanes": "6"} if j == mid
                else {"highway": "residential", "name": f"Sample Street {j + 1}",
                      **({"oneway": "yes"} if j % 2 else {})})
        add_way(ids, tags)
    # N-S streets
    for i in range(cols + 1):
        ids = [inter[(i, j)] for j in range(rows + 1)]
        tags = ({"highway": "secondary", "name": f"Sample Avenue {i + 1}", "lanes": "4"} if i % 4 == 0
                else {"highway": "residential", "name": f"Sample Avenue {i + 1}",
                      **({"oneway": "yes"} if i % 2 else {})})
        add_way(ids, tags)
    # signals / stop signs on the intersection nodes
    for (i, j), nid in inter.items():
        la, lo = ll(*coords[nid])
        if signalized(i, j):
            elements.append({"type": "node", "id": nid, "lat": la, "lon": lo,
                             "tags": {"highway": "traffic_signals"}})
        elif i % 4 == 0 and 0 < j < rows:
            elements.append({"type": "node", "id": nid, "lat": la, "lon": lo,
                             "tags": {"highway": "stop"}})

    def ring(x0, y0, x1, y1):
        return [(x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0)]

    def add_poly(pts, tags):
        elements.append({"type": "way", "id": new_id(), "geometry": geom(pts), "tags": tags})

    park_block = (cols // 2 + 1, mid - 1)
    industrial_block = (1, rows - 2)
    for i in range(cols):
        for j in range(rows):
            inset_lo = 15.0 if j == mid else 7.0
            inset_hi = 15.0 if j + 1 == mid else 7.0
            x0, x1 = xs[i] + 7, xs[i + 1] - 7
            y0, y1 = ys[j] + inset_lo, ys[j + 1] - inset_hi
            if (i, j) == park_block:
                add_poly(ring(x0, y0, x1, y1), {"leisure": "park", "name": "Sample Park"})
                add_poly(ring(x0 + 25, y0 + 40, x0 + 55, y0 + 70), {"natural": "water"})
                continue
            if (i, j) == industrial_block:
                add_poly(ring(x0, y0, x1, y1), {"landuse": "industrial"})
                add_poly(ring(x0 + 5, y0 + 5, x1 - 5, y1 - 5),
                         {"building": "industrial", "height": "12"})
                continue

            def house(hx0, hy0, hx1, hy1):
                tags = {"building": "house"}
                if j == mid or j + 1 == mid:
                    tags["building:levels"] = str(rnd.choice([3, 4, 5, 6]))
                elif rnd.random() < 0.05:
                    tags["height"] = f"{rnd.randint(14, 25)} m"
                else:
                    tags["building:levels"] = str(rnd.choice([2, 2, 3]))
                if rnd.random() < 0.15:
                    tags["roof:shape"] = "gabled"
                    tags["roof:height"] = "2.5"
                add_poly(ring(hx0, hy0, hx1, hy1), tags)

            hw_, hd = 6.0, 12.0
            k = 0
            while x0 + (k + 1) * hw_ <= x1:
                house(x0 + k * hw_, y0, x0 + (k + 1) * hw_, y0 + hd)
                house(x0 + k * hw_, y1 - hd, x0 + (k + 1) * hw_, y1)
                k += 1
            k = 0
            while y0 + hd + (k + 1) * hw_ <= y1 - hd:
                ya = y0 + hd + k * hw_
                house(x0, ya, x0 + hd, ya + hw_)
                house(x1 - hd, ya, x1, ya + hw_)
                k += 1

    add_node(xs[2] + 20, ys[mid] + 25, {"amenity": "fuel", "name": "Sample Fuel"})
    add_node(xs[4] - 20, ys[mid] - 25, {"shop": "convenience", "name": "Sample Market"})
    add_node(xs[6] + 20, ys[mid] + 25, {"amenity": "cafe", "name": "Sample Cafe"})

    out = {"version": 0.6, "generator": "make_sample.py", "synthetic": True,
           "_bbox": [s, w, n, e], "elements": elements}
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(out, f)
    print(f"{len(elements)} elements -> {args.out}")


if __name__ == "__main__":
    main()
