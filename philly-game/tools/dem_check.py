#!/usr/bin/env python3
"""Sanity check of the terrain tiles against OpenStreetMap (independent of the build code path).

Streams must lie in the lowest part of their valley.  For every OSM water line the elevation at
the line is compared with the elevation 40 m to each side; the same is done with the line shifted by
(dx, dz) metres.  If the DEM and the OSM chunks are aligned, the mean depth is largest at (0, 0).

  python3 tools/dem_check.py [--terrain data/world/terrain] [--chunks data/world/chunks]
"""
import argparse
import glob
import json
import math
import os
import struct

import numpy as np

N = 65


def load(terrain_dir):
    idx = os.path.join(terrain_dir, "index.osmc")
    info = json.load(open(idx if os.path.exists(idx) else os.path.join(terrain_dir, "index.json")))
    cx0, cz0, cx1, cz1 = info["bounds"]
    cs = info["chunk_size"]
    step = info["cell"]
    ncx, ncz = cx1 - cx0 + 1, cz1 - cz0 + 1
    H = np.zeros((ncz * 64 + 1, ncx * 64 + 1), np.float32)
    for cz in range(cz0, cz1 + 1):
        for cx in range(cx0, cx1 + 1):
            d = open(os.path.join(terrain_dir, "t_%d_%d.ter" % (cx, cz)), "rb").read()
            assert d[:4] == b"TRN1" and struct.unpack("<H", d[4:6])[0] == N
            blk = np.frombuffer(d, "<i2", offset=8).reshape(N, N).astype(np.float32) / 100.0
            j0, i0 = (cz - cz0) * 64, (cx - cx0) * 64
            if (H[j0:j0 + N, i0:i0 + N] != 0).any():          # shared edges must agree exactly
                old = H[j0:j0 + N, i0:i0 + N]
                m = old != 0
                assert np.abs(old[m] - blk[m]).max() < 0.011, "edge mismatch at chunk %d,%d" % (cx, cz)
            H[j0:j0 + N, i0:i0 + N] = blk
    return H, cx0 * cs, cz0 * cs, step


def sample(H, x0, z0, step, x, z):
    u = (np.asarray(x) - x0) / step
    v = (np.asarray(z) - z0) / step
    i = np.clip(np.floor(u).astype(int), 0, H.shape[1] - 2)
    j = np.clip(np.floor(v).astype(int), 0, H.shape[0] - 2)
    fu, fv = u - i, v - j
    return (H[j, i] * (1 - fu) * (1 - fv) + H[j, i + 1] * fu * (1 - fv)
            + H[j + 1, i] * (1 - fu) * fv + H[j + 1, i + 1] * fu * fv)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--terrain", default="data/world/terrain")
    ap.add_argument("--chunks", default="data/world/chunks")
    a = ap.parse_args()
    H, x0, z0, step = load(a.terrain)
    print("terrain: %.1f .. %.1f m, shared chunk edges agree" % (H.min(), H.max()))

    pts, nrm = [], []
    for fn in glob.glob(os.path.join(a.chunks, "*.osmc")):
        for wl in json.load(open(fn)).get("wl", []):
            p = np.array(wl["p"], np.float64)
            if len(p) < 2 or wl.get("w", 2.5) < 1.5:
                continue
            for k in range(len(p) - 1):
                d = p[k + 1] - p[k]
                L = np.hypot(*d)
                if L < 1:
                    continue
                t = d / L
                for s in np.arange(0, L, 8.0):
                    pts.append(p[k] + t * s)
                    nrm.append((-t[1], t[0]))
    pts, nrm = np.array(pts), np.array(nrm)
    print("stream sample points:", len(pts))
    best = None
    print("mean depth of stream below banks (m) for a shifted stream:")
    for dx in (-12, -6, 0, 6, 12):
        row = []
        for dz in (-12, -6, 0, 6, 12):
            q = pts + np.array([dx, dz])
            h0 = sample(H, x0, z0, step, q[:, 0], q[:, 1])
            h1 = sample(H, x0, z0, step, q[:, 0] + nrm[:, 0] * 40, q[:, 1] + nrm[:, 1] * 40)
            h2 = sample(H, x0, z0, step, q[:, 0] - nrm[:, 0] * 40, q[:, 1] - nrm[:, 1] * 40)
            depth = float(np.mean((h1 + h2) * 0.5 - h0))
            row.append("%6.2f" % depth)
            if best is None or depth > best[0]:
                best = (depth, dx, dz)
        print("  dx=%3d: %s" % (dx, " ".join(row)))
    print("deepest at shift (dx=%d, dz=%d), depth %.2f m   [expected: (0, 0)]" % (best[1], best[2], best[0]))
    return 0 if (best[1], best[2]) in ((0, 0), (0, 6), (0, -6), (6, 0), (-6, 0)) and best[0] > 1.0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
