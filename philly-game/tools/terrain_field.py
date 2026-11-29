"""Reads the terrain tiles written by tools/dem_build.py (standard library only).

    tf = TerrainField.load("data/world/terrain")      # None if the data is not there
    tf.height(x, z)                                   # metres, local game coordinates

The interpolation is the one the game uses (each cell split from its (i+1, j) to its (i, j+1) corner).
"""
import array
import json
import math
import os
import sys

N = 65
CELLS = 64


class TerrainField:
    def __init__(self, directory, info):
        self.dir = directory
        self.size = float(info["chunk_size"])
        self.cell = float(info["cell"])
        cx0, cz0, cx1, cz1 = info["bounds"]
        self.cx0, self.cz0, self.cx1, self.cz1 = cx0, cz0, cx1, cz1
        self.x0, self.z0 = cx0 * self.size, cz0 * self.size
        self.x1, self.z1 = (cx1 + 1) * self.size, (cz1 + 1) * self.size
        self._tiles = {}

    @classmethod
    def load(cls, directory):
        path = os.path.join(directory, "index.osmc")          # tiles the game loads
        if not os.path.exists(path):
            path = os.path.join(directory, "index.json")      # raw tiles from dem_build.py
        if not os.path.exists(path):
            return None
        with open(path) as f:
            return cls(directory, json.load(f))

    def _tile(self, cx, cz):
        key = (cx, cz)
        t = self._tiles.get(key)
        if t is None:
            with open(os.path.join(self.dir, "t_%d_%d.ter" % key), "rb") as f:
                data = f.read()
            if data[:4] != b"TRN1":
                raise ValueError("bad terrain tile %s" % (key,))
            t = array.array("h")
            t.frombytes(data[8:8 + N * N * 2])
            if sys.byteorder == "big":
                t.byteswap()
            self._tiles[key] = t
        return t

    def height(self, x, z):
        x = min(max(x, self.x0), self.x1 - 0.001)
        z = min(max(z, self.z0), self.z1 - 0.001)
        cx, cz = math.floor(x / self.size), math.floor(z / self.size)
        t = self._tile(cx, cz)
        u, v = (x - cx * self.size) / self.cell, (z - cz * self.size) / self.cell
        i, j = min(int(u), CELLS - 1), min(int(v), CELLS - 1)
        fu, fv = u - i, v - j
        k = j * N + i
        h00, h10, h01, h11 = t[k] * 0.01, t[k + 1] * 0.01, t[k + N] * 0.01, t[k + N + 1] * 0.01
        if fu + fv <= 1.0:
            return h00 + (h10 - h00) * fu + (h01 - h00) * fv
        return h11 + (h01 - h11) * (1.0 - fu) + (h10 - h11) * (1.0 - fv)


# ----------------------------------------------------------------- baking cuts into the tiles
class Lattice:
    """The whole map's height lattice in memory (centimetres), editable, written back as tiles.
    Used by convert.py to cut lake / river beds and tunnel corridors into the ground."""

    def __init__(self, directory):
        with open(os.path.join(directory, "index.json")) as f:
            self.info = json.load(f)
        i = self.info
        self.size = float(i["chunk_size"])
        self.cell = float(i["cell"])
        self.cx0, self.cz0, self.cx1, self.cz1 = i["bounds"]
        self.ncx, self.ncz = self.cx1 - self.cx0 + 1, self.cz1 - self.cz0 + 1
        self.gw, self.gh = self.ncx * CELLS + 1, self.ncz * CELLS + 1
        self.x0, self.z0 = self.cx0 * self.size, self.cz0 * self.size
        self.g = array.array("h", bytes(2 * self.gw * self.gh))
        for cz in range(self.cz0, self.cz1 + 1):
            for cx in range(self.cx0, self.cx1 + 1):
                with open(os.path.join(directory, "t_%d_%d.ter" % (cx, cz)), "rb") as f:
                    data = f.read()
                t = array.array("h")
                t.frombytes(data[8:8 + N * N * 2])
                if sys.byteorder == "big":
                    t.byteswap()
                i0, j0 = (cx - self.cx0) * CELLS, (cz - self.cz0) * CELLS
                for j in range(N):
                    o = (j0 + j) * self.gw + i0
                    self.g[o:o + N] = t[j * N:(j + 1) * N]
        self.cut_points = 0

    def _lower(self, i, j, cm):
        k = j * self.gw + i
        if cm < self.g[k]:
            self.g[k] = cm
            self.cut_points += 1

    def carve_polygon(self, ring, level_m):
        """Lowers every lattice point inside `ring` to at most `level_m` (even-odd scanline fill)."""
        zs = [p[1] for p in ring]
        j0 = max(int(math.ceil((min(zs) - self.z0) / self.cell)), 0)
        j1 = min(int(math.floor((max(zs) - self.z0) / self.cell)), self.gh - 1)
        cm = int(round(level_m * 100))
        n = len(ring)
        for j in range(j0, j1 + 1):
            z = self.z0 + j * self.cell
            xs = []
            for k in range(n):
                a, b = ring[k], ring[(k + 1) % n]
                if (a[1] <= z < b[1]) or (b[1] <= z < a[1]):
                    xs.append(a[0] + (z - a[1]) / (b[1] - a[1]) * (b[0] - a[0]))
            xs.sort()
            for m in range(0, len(xs) - 1, 2):
                i0 = max(int(math.ceil((xs[m] - self.x0) / self.cell)), 0)
                i1 = min(int(math.floor((xs[m + 1] - self.x0) / self.cell)), self.gw - 1)
                for i in range(i0, i1 + 1):
                    self._lower(i, j, cm)

    def carve_corridor(self, pts, zs, reach):
        """Cuts the ground down to the floor height `zs` (per vertex) within `reach` m of the polyline."""
        xs_ = [p[0] for p in pts]
        zs_ = [p[1] for p in pts]
        i0 = max(int(math.floor((min(xs_) - reach - self.x0) / self.cell)), 0)
        i1 = min(int(math.ceil((max(xs_) + reach - self.x0) / self.cell)), self.gw - 1)
        j0 = max(int(math.floor((min(zs_) - reach - self.z0) / self.cell)), 0)
        j1 = min(int(math.ceil((max(zs_) + reach - self.z0) / self.cell)), self.gh - 1)
        for j in range(j0, j1 + 1):
            pz = self.z0 + j * self.cell
            for i in range(i0, i1 + 1):
                px = self.x0 + i * self.cell
                best, floor = 1e18, 0.0
                for k in range(len(pts) - 1):
                    ax, az = pts[k]
                    bx, bz = pts[k + 1]
                    dx, dz = bx - ax, bz - az
                    ll = dx * dx + dz * dz
                    t = 0.0 if ll < 1e-9 else min(max(((px - ax) * dx + (pz - az) * dz) / ll, 0.0), 1.0)
                    d = math.hypot(px - (ax + dx * t), pz - (az + dz * t))
                    if d < best:
                        best, floor = d, zs[k] + (zs[k + 1] - zs[k]) * t
                if best <= reach:
                    self._lower(i, j, int(round(floor * 100)))

    def write(self, out_dir, extra_info):
        os.makedirs(out_dir, exist_ok=True)
        little = sys.byteorder == "little"
        for cz in range(self.cz0, self.cz1 + 1):
            for cx in range(self.cx0, self.cx1 + 1):
                t = array.array("h")
                i0, j0 = (cx - self.cx0) * CELLS, (cz - self.cz0) * CELLS
                for j in range(N):
                    o = (j0 + j) * self.gw + i0
                    t.extend(self.g[o:o + N])
                if not little:
                    t.byteswap()
                with open(os.path.join(out_dir, "t_%d_%d.ter" % (cx, cz)), "wb") as f:
                    f.write(b"TRN1" + (N).to_bytes(2, "little") + (0).to_bytes(2, "little") + t.tobytes())
        info = dict(self.info)
        info.update(extra_info)
        info["min"] = min(self.g) / 100.0
        info["max"] = max(self.g) / 100.0
        with open(os.path.join(out_dir, "index.osmc"), "w") as f:      # .osmc: Godot must not import it
            json.dump(info, f, indent=1)
