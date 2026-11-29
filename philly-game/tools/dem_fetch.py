#!/usr/bin/env python3
"""Downloads the USGS 3DEP 1 m DEM GeoTIFF tiles that cover the map (Python standard library only).

  python3 tools/dem_fetch.py --out DIR [--project PA_17County_D24]

The National Map "products" API (tnmaccess.nationalmap.gov) is the official catalogue, but its host is
not always reachable.  The files it lists are ordinary objects in the public bucket
https://prd-tnm.s3.amazonaws.com/StagedProducts/Elevation/1m/Projects/<project>/TIFF/, so this tool
lists that bucket directly.  Tiles are 10 x 10 km in UTM 18N named  USGS_1M_18_x<E/10000>y<N/10000>_<project>.tif
where y is the NORTH edge.  Which tiles are needed follows from the bbox in data/world/meta.osmc.
Downloads resume (HTTP Range) and are verified against the size in the bucket listing.
"""
import argparse
import json
import math
import os
import re
import sys
import urllib.request

BUCKET = "https://prd-tnm.s3.amazonaws.com/"
ROOT = "StagedProducts/Elevation/1m/Projects/"


def utm18(lat, lon):
    a, f, k0 = 6378137.0, 1 / 298.257222101, 0.9996
    n = f / (2 - f)
    a_hat = a / (1 + n) * (1 + n * n / 4 + n ** 4 / 64)
    al = [n / 2 - 2 * n * n / 3 + 5 * n ** 3 / 16, 13 * n * n / 48 - 3 * n ** 3 / 5, 61 * n ** 3 / 240]
    phi, lam = math.radians(lat), math.radians(lon + 75.0)
    c = 2 * math.sqrt(n) / (1 + n)
    t = math.sinh(math.atanh(math.sin(phi)) - c * math.atanh(c * math.sin(phi)))
    xi, eta = math.atan2(t, math.cos(lam)), math.atanh(math.sin(lam) / math.sqrt(1 + t * t))
    e = eta + sum(al[j] * math.cos(2 * (j + 1) * xi) * math.sinh(2 * (j + 1) * eta) for j in range(3))
    nn = xi + sum(al[j] * math.sin(2 * (j + 1) * xi) * math.cosh(2 * (j + 1) * eta) for j in range(3))
    return 500000.0 + k0 * a_hat * e, k0 * a_hat * nn


def needed_tiles(bbox):
    s, w, n, e = bbox
    xs, ys = [], []
    for lat in (s, n):
        for lon in (w, e):
            E, N = utm18(lat, lon)
            xs.append(E)
            ys.append(N)
    return [(x, y) for x in range(int(min(xs) // 10000), int(max(xs) // 10000) + 1)
            for y in range(int(min(ys) // 10000) + 1, int(max(ys) // 10000) + 2)]


def listing(project):
    out = {}
    marker = ""
    while True:
        url = BUCKET + "?prefix=%s%s/TIFF/&max-keys=1000&marker=%s" % (ROOT, project, marker)
        xml = urllib.request.urlopen(url, timeout=60).read().decode()
        for key, size in re.findall(r"<Key>([^<]+)</Key>.*?<Size>(\d+)</Size>", xml):
            out[key] = int(size)
            marker = key
        if "<IsTruncated>true" not in xml:
            return out


def download(url, path, size):
    have = os.path.getsize(path) if os.path.exists(path) else 0
    if have == size:
        return
    req = urllib.request.Request(url, headers={"Range": "bytes=%d-" % have} if have else {})
    with urllib.request.urlopen(req, timeout=120) as r, open(path, "ab" if have else "wb") as f:
        while True:
            chunk = r.read(1 << 20)
            if not chunk:
                break
            f.write(chunk)
    if os.path.getsize(path) != size:
        raise IOError("%s: size %d, expected %d" % (path, os.path.getsize(path), size))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--project", default="PA_17County_D24")
    ap.add_argument("--meta", default="data/world/meta.osmc")
    a = ap.parse_args()
    bbox = json.load(open(a.meta))["bbox"]
    files = listing(a.project)
    os.makedirs(a.out, exist_ok=True)
    for x, y in needed_tiles(bbox):
        key = next((k for k in files if re.search(r"_x%dy%d_" % (x, y), k)), None)
        if key is None:
            print("x%dy%d: not in project %s" % (x, y, a.project))
            continue
        name = os.path.basename(key)
        print("x%dy%d: %s (%.0f MB)" % (x, y, name, files[key] / 1e6), flush=True)
        download(BUCKET + key, os.path.join(a.out, name), files[key])
    print("done")


if __name__ == "__main__":
    sys.exit(main())
