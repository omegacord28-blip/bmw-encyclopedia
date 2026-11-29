#!/usr/bin/env python3
"""USGS 3DEP 1 m DEM (GeoTIFF, UTM 18N / NAD83, NAVD88 metres)  ->  terrain tiles for the game.

OFFLINE TOOL (needs numpy + Pillow; the game itself needs neither).

  python3 tools/dem_build.py --dem DIR_WITH_TIFFS [--out source/terrain_raw] [--preview terrain_preview.png]
  python3 tools/convert.py source/northeast-philadelphia.osm.pbf     # cuts lake beds / tunnels -> data/world/terrain

For every 250 m chunk listed in data/world/meta.osmc ("bounds") one file  t_<cx>_<cz>.ter  is written:

    bytes 0..3   "TRN1"
    bytes 4..5   uint16 N = 65   (samples per side; N-1 = 64 cells of 3.90625 m)
    bytes 6..7   int16  reserved
    bytes 8..    N*N int16, row-major (row = z index 0..64 from the chunk's north edge, column = x index
                 from its west edge), value = elevation in centimetres (NAVD88).

Neighbouring chunks share their edge samples (they come from one global lattice), so the surface is
watertight across chunk borders.  Each sample is the mean of the 4 x 4 one-metre DEM pixels around it
(bare-earth lidar surface: buildings and trees are already removed by USGS).

The lattice lives in the game's local projection (see convert.py: equirectangular around the map
origin).  Each point is converted exactly to lat/lon and then to UTM 18N, so the ~0.03 degree grid
convergence is accounted for.  Source tiles: https://prd-tnm.s3.amazonaws.com/StagedProducts/Elevation/1m/
(USGS 3DEP, public domain).  tools/dem_fetch.py downloads them.
"""
import argparse
import json
import math
import os
import struct
import sys

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None

EARTH_R = 6378137.0          # convert.py's projection radius
N = 65                       # samples per chunk side
CELLS = N - 1
WINDOW = 4                   # DEM pixels averaged per sample

# GRS80 / NAD83, UTM zone 18N
A = 6378137.0
F = 1 / 298.257222101
K0 = 0.9996
LON0_UTM = -75.0


def utm18(lat_deg, lon_deg):
    """Kruger series; vectorised."""
    n = F / (2 - F)
    a_hat = A / (1 + n) * (1 + n * n / 4 + n ** 4 / 64)
    al = [n / 2 - 2 * n * n / 3 + 5 * n ** 3 / 16, 13 * n * n / 48 - 3 * n ** 3 / 5, 61 * n ** 3 / 240]
    phi = np.radians(lat_deg)
    lam = np.radians(lon_deg - LON0_UTM)
    c = 2 * math.sqrt(n) / (1 + n)
    sp = np.sin(phi)
    t = np.sinh(np.arctanh(sp) - c * np.arctanh(c * sp))
    xi = np.arctan2(t, np.cos(lam))
    eta = np.arctanh(np.sin(lam) / np.sqrt(1 + t * t))
    e = eta.copy()
    nn = xi.copy()
    for j, aj in enumerate(al, start=1):
        e += aj * np.cos(2 * j * xi) * np.sinh(2 * j * eta)
        nn += aj * np.sin(2 * j * xi) * np.cosh(2 * j * eta)
    return 500000.0 + K0 * a_hat * e, K0 * a_hat * nn


def load_tiles(dem_dir):
    tiles = {}
    for fn in sorted(os.listdir(dem_dir)):
        if not fn.lower().endswith((".tif", ".tiff")):
            continue
        path = os.path.join(dem_dir, fn)
        im = Image.open(path)
        tie = im.tag_v2[33922]
        e0, n0 = float(tie[3]), float(tie[4])           # upper-left corner (pixel corner)
        # nominal 10 km tile index: x = easting / 10000 (west edge), y = northing / 10000 (north edge);
        # the files carry a 6 m overlap on every side, hence the +6 / -6
        tiles[(int(math.floor((e0 + 6) / 10000.0 + 1e-6)), int(round((n0 - 6) / 10000.0)))] = (path, e0, n0)
    return tiles


def integral(a):
    """Zero-padded integral images of the valid values and of the valid-pixel count."""
    valid = np.isfinite(a) & (a > -9000)
    v = np.where(valid, a, 0.0).astype(np.float64)
    s = np.zeros((a.shape[0] + 1, a.shape[1] + 1), np.float64)
    np.cumsum(np.cumsum(v, axis=0), axis=1, out=s[1:, 1:])
    c = np.zeros_like(s)
    np.cumsum(np.cumsum(valid.astype(np.float64), axis=0), axis=1, out=c[1:, 1:])
    return s, c


def box_mean(s, c, rows, cols, win):
    r0 = np.clip(np.rint(rows).astype(np.int64) - win // 2, 0, s.shape[0] - 1 - win)
    c0 = np.clip(np.rint(cols).astype(np.int64) - win // 2, 0, s.shape[1] - 1 - win)
    r1, c1 = r0 + win, c0 + win
    tot = s[r1, c1] - s[r0, c1] - s[r1, c0] + s[r0, c0]
    cnt = c[r1, c1] - c[r0, c1] - c[r1, c0] + c[r0, c0]
    with np.errstate(invalid="ignore", divide="ignore"):
        return np.where(cnt >= win * win * 0.5, tot / cnt, np.nan)


def fill_nan(h):
    """Fill holes by repeated 4-neighbour averaging (holes are rare edge strips)."""
    nan = np.isnan(h)
    if not nan.any():
        return 0
    n0 = int(nan.sum())
    for _ in range(2000):
        nan = np.isnan(h)
        if not nan.any():
            break
        p = np.pad(h, 1, constant_values=np.nan)
        stack = np.stack([p[:-2, 1:-1], p[2:, 1:-1], p[1:-1, :-2], p[1:-1, 2:]])
        with np.errstate(invalid="ignore"):
            m = np.nanmean(stack, axis=0)
        h[nan] = m[nan]
    return n0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dem", required=True, help="directory with the USGS 1 m GeoTIFFs")
    ap.add_argument("--meta", default="data/world/meta.osmc")
    ap.add_argument("--out", default="source/terrain_raw")
    ap.add_argument("--preview", default="", help="write a hillshade PNG here")
    ap.add_argument("--save-lattice", default="", help="also save the float lattice as .npy (for checks)")
    ap.add_argument("--source", default="USGS 3DEP 1 m DEM, project PA_17County_D24")
    a = ap.parse_args()

    meta = json.load(open(a.meta))
    cs = float(meta["chunk_size"])
    lat0, lon0 = meta["origin"]["lat"], meta["origin"]["lon"]
    cx0, cz0, cx1, cz1 = meta["bounds"]
    ncx, ncz = cx1 - cx0 + 1, cz1 - cz0 + 1
    step = cs / CELLS
    gw, gh = ncx * CELLS + 1, ncz * CELLS + 1
    print("lattice %d x %d, step %.5f m" % (gw, gh, step))

    xs = cx0 * cs + np.arange(gw) * step
    zs = cz0 * cs + np.arange(gh) * step
    lon = lon0 + np.degrees(xs / (EARTH_R * math.cos(math.radians(lat0))))
    lat = lat0 - np.degrees(zs / EARTH_R)
    LON, LAT = np.meshgrid(lon, lat)
    E, Nn = utm18(LAT, LON)
    del LON, LAT
    print("UTM E %.0f..%.0f  N %.0f..%.0f" % (E.min(), E.max(), Nn.min(), Nn.max()))

    tiles = load_tiles(a.dem)
    print("tiles:", sorted(tiles))
    tx = np.floor(E / 10000.0).astype(np.int64)
    ty = np.floor(Nn / 10000.0).astype(np.int64) + 1
    H = np.full((gh, gw), np.nan, np.float32)
    need = {(int(x), int(y)) for x, y in set(zip(tx.ravel()[::997], ty.ravel()[::997]))}
    for corner in ((0, 0), (0, -1), (-1, 0), (-1, -1)):
        need.add((int(tx[corner]), int(ty[corner])))
    missing = [t for t in need if t not in tiles]
    if missing:
        print("WARNING: no DEM tile for", missing)
    for key, (path, e0, n0) in sorted(tiles.items()):
        sel = (tx == key[0]) & (ty == key[1])
        if not sel.any():
            continue
        print("tile", key, os.path.basename(path), "points:", int(sel.sum()), flush=True)
        arr = np.array(Image.open(path), dtype=np.float32)
        s, c = integral(arr)
        del arr
        cols = E[sel] - e0
        rows = n0 - Nn[sel]
        H[sel] = box_mean(s, c, rows, cols, WINDOW).astype(np.float32)
        del s, c
    holes = fill_nan(H)
    print("filled %d lattice holes (%.4f%%)" % (holes, 100.0 * holes / H.size))
    print("elevation %.2f .. %.2f m (mean %.2f)" % (H.min(), H.max(), H.mean()))

    os.makedirs(a.out, exist_ok=True)
    cm = np.clip(np.rint(H * 100.0), -32768, 32767).astype("<i2")
    written = 0
    total = 0
    for cz in range(cz0, cz1 + 1):
        for cx in range(cx0, cx1 + 1):
            i0 = (cx - cx0) * CELLS
            j0 = (cz - cz0) * CELLS
            blk = cm[j0:j0 + N, i0:i0 + N]
            data = b"TRN1" + struct.pack("<Hh", N, 0) + blk.tobytes()
            with open(os.path.join(a.out, "t_%d_%d.ter" % (cx, cz)), "wb") as f:
                f.write(data)
            written += 1
            total += len(data)
    info = {
        "version": 1, "samples": N, "cell": step, "chunk_size": cs, "bounds": [cx0, cz0, cx1, cz1],
        "unit": "int16 centimetres", "vertical_datum": "NAVD88",
        "source": a.source, "min": float(H.min()), "max": float(H.max()),
        "credit": "Elevation: USGS 3D Elevation Program (3DEP) 1 m DEM, public domain",
    }
    json.dump(info, open(os.path.join(a.out, "index.json"), "w"), indent=1)
    print("wrote %d tiles, %.1f MB" % (written, total / 1e6))

    if a.preview:
        hill_preview(H, step, a.preview)
    if a.save_lattice:
        np.save(a.save_lattice, H)


def hill_preview(H, step, path):
    """Hillshade (NW light) tinted by elevation; one pixel per two lattice points."""
    h = H[::2, ::2]
    gy, gx = np.gradient(h, step * 2)
    slope = np.arctan(np.hypot(gx, gy))
    aspect = np.arctan2(-gx, gy)
    az, alt = np.radians(315), np.radians(40)
    shade = np.sin(alt) * np.cos(slope) + np.cos(alt) * np.sin(slope) * np.cos(az - aspect)
    shade = np.clip(shade, 0, 1)
    lo, hi = float(np.percentile(h, 1)), float(np.percentile(h, 99))
    t = np.clip((h - lo) / (hi - lo + 1e-6), 0, 1)
    r = 0.30 + 0.60 * t
    g = 0.55 + 0.25 * (1 - np.abs(t - 0.4))
    b = 0.35 + 0.30 * (1 - t)
    img = np.stack([r, g, b], axis=-1) * (0.45 + 0.75 * shade[..., None])
    Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8)).save(path)
    print("preview ->", path, img.shape[:2])


if __name__ == "__main__":
    sys.exit(main())
