"""LiDAR (USGS 3DEP .las / .laz) -> measurements for the game (stage 23).

Needs numpy and laspy (`pip install laspy lazrs numpy`; lazrs only for .laz).  Everything is in the game's local frame
(x east, z south, metres) - the points are converted from UTM 18N with crs.UTM18 and crs.Local, never shifted.

ASPRS classes used: 2 ground, 5 high vegetation, 6 building, 17 bridge deck.

    pts  = read_points("tile.laz", area_rect_local, frame)          # {"x","z","y","cls","ret","nret"}  (y = height)
    dtm  = ground_model(pts, rect)                                    # Raster of bare earth
    heights = building_heights(footprints, pts, dtm)                  # {id: {"base","eave","ridge","h","roof"}}
    trees   = find_trees(pts, rect, footprints)                       # [{"x","z","h","r"}]
    deck    = bridge_deck(pts, polyline)                              # deck height along a road
"""
import math

try:
    import numpy as np
except ImportError:                                           # pragma: no cover
    np = None

from . import crs

GROUND, VEG_HIGH, BUILDING, BRIDGE = 2, 5, 6, 17


def _need():
    if np is None:
        raise SystemExit("lidar.py needs numpy (pip install numpy laspy lazrs)")


# ----------------------------------------------------------------- reading
def utm_to_local(frame, e, n):
    """Vectorised UTM 18N -> local metres (the same maths as crs.UTM18.inverse + crs.Local.to_local)."""
    _need()
    u = crs.UTM18
    xi = (n - u.fn) / (u.k0 * u.a_hat)
    eta = (e - u.fe) / (u.k0 * u.a_hat)
    xi_p, eta_p = xi.copy(), eta.copy()
    for j in range(3):
        xi_p -= u.beta[j] * np.sin(2 * (j + 1) * xi) * np.cosh(2 * (j + 1) * eta)
        eta_p -= u.beta[j] * np.cos(2 * (j + 1) * xi) * np.sinh(2 * (j + 1) * eta)
    chi = np.arcsin(np.sin(xi_p) / np.cosh(eta_p))
    phi = chi.copy()
    for j in range(3):
        phi += u.delta[j] * np.sin(2 * (j + 1) * chi)
    lam = np.arctan2(np.sinh(eta_p), np.cos(xi_p))
    lat, lon = np.degrees(phi), u.lon0 + np.degrees(lam)
    x = crs.EARTH_R * np.radians(lon - frame.lon0) * frame.cos0
    z = -crs.EARTH_R * np.radians(lat - frame.lat0)
    return x, z


def read_points(path, rect, frame, margin=5.0):
    """Points of a LAS / LAZ file inside the local rectangle rect = (x0, z0, x1, z1), enlarged by `margin`."""
    _need()
    import laspy
    las = laspy.read(path)
    x, z = utm_to_local(frame, np.asarray(las.x), np.asarray(las.y))
    keep = (x >= rect[0] - margin) & (x <= rect[2] + margin) & (z >= rect[1] - margin) & (z <= rect[3] + margin)
    cls = np.asarray(las.classification)[keep]
    return {"x": x[keep], "z": z[keep], "y": np.asarray(las.z)[keep], "cls": cls,
            "ret": np.asarray(las.return_number)[keep], "nret": np.asarray(las.number_of_returns)[keep]}


def concat(parts):
    _need()
    return {k: np.concatenate([p[k] for p in parts]) for k in parts[0]}


# ----------------------------------------------------------------- rasters
class Raster:
    """A grid over a local rectangle: v[j, i] at x = x0 + (i + .5) * cell, z = z0 + (j + .5) * cell (NaN = no data)."""

    def __init__(self, rect, cell, v=None):
        _need()
        self.x0, self.z0 = rect[0], rect[1]
        self.cell = cell
        self.w = int(math.ceil((rect[2] - rect[0]) / cell))
        self.h = int(math.ceil((rect[3] - rect[1]) / cell))
        self.v = np.full((self.h, self.w), np.nan) if v is None else v

    def index(self, x, z):
        i = np.floor((x - self.x0) / self.cell).astype(int)
        j = np.floor((z - self.z0) / self.cell).astype(int)
        ok = (i >= 0) & (i < self.w) & (j >= 0) & (j < self.h)
        return i, j, ok

    def at(self, x, z):
        """Nearest-cell value at world points (NaN outside)."""
        i, j, ok = self.index(np.atleast_1d(np.asarray(x, float)), np.atleast_1d(np.asarray(z, float)))
        out = np.full(i.shape, np.nan)
        out[ok] = self.v[j[ok], i[ok]]
        return out

    def centre(self, i, j):
        return self.x0 + (i + 0.5) * self.cell, self.z0 + (j + 0.5) * self.cell


def _grid_stat(rast, x, z, val, how):
    i, j, ok = rast.index(x, z)
    i, j, val = i[ok], j[ok], val[ok]
    flat = j * rast.w + i
    out = np.full(rast.h * rast.w, np.nan)
    if flat.size == 0:
        return out.reshape(rast.h, rast.w)
    order = np.argsort(flat, kind="stable")
    flat, val = flat[order], val[order]
    cut = np.flatnonzero(np.diff(flat)) + 1
    starts = np.concatenate([[0], cut])
    cells = flat[starts]
    if how == "min":
        r = np.minimum.reduceat(val, starts)
    elif how == "max":
        r = np.maximum.reduceat(val, starts)
    else:
        r = np.add.reduceat(val, starts) / np.diff(np.concatenate([starts, [flat.size]]))
    out[cells] = r
    return out.reshape(rast.h, rast.w)


def _fill(v, iterations=8):
    """Fills empty cells with the mean of their filled neighbours, a few passes (small holes only)."""
    v = v.copy()
    for _ in range(iterations):
        empty = np.isnan(v)
        if not empty.any():
            break
        p = np.pad(v, 1, constant_values=np.nan)
        stack = np.stack([p[:-2, 1:-1], p[2:, 1:-1], p[1:-1, :-2], p[1:-1, 2:], p[:-2, :-2], p[:-2, 2:], p[2:, :-2], p[2:, 2:]])
        with np.errstate(all="ignore"):
            m = np.nanmean(stack, axis=0)
        v[empty] = m[empty]
    return v


def ground_model(pts, rect, cell=1.0):
    """Bare earth: the lowest ground point per cell, small holes filled."""
    g = pts["cls"] == GROUND
    r = Raster(rect, cell)
    r.v = _fill(_grid_stat(r, pts["x"][g], pts["z"][g], pts["y"][g], "min"))
    return r


def surface_model(pts, rect, cell=1.0):
    """Top of everything (the highest point per cell)."""
    r = Raster(rect, cell)
    r.v = _fill(_grid_stat(r, pts["x"], pts["z"], pts["y"], "max"), 2)
    return r


# ----------------------------------------------------------------- buildings
def _inside(px, pz, poly):
    """Even-odd point-in-polygon for arrays of points."""
    inside = np.zeros(px.shape, bool)
    n = len(poly)
    for k in range(n):
        ax, az = poly[k]
        bx, bz = poly[(k + 1) % n]
        if az == bz:
            continue
        cond = ((az <= pz) & (pz < bz)) | ((bz <= pz) & (pz < az))
        xi = ax + (pz - az) / (bz - az) * (bx - ax)
        inside ^= cond & (px < xi)
    return inside


def building_heights(footprints, pts, dtm, min_points=12):
    """footprints = {id: [(x, z), ...]} (local metres).  For every building the class-6 points inside its footprint
    give: base (ground level at the footprint, 10th percentile of the DTM under it), eave (30th percentile of roof
    heights), ridge (98th percentile), h = ridge - base, and a roof guess: "flat" when the roof is within 0.6 m of level,
    else "gabled" when the height rises towards the middle line of the footprint, else "hipped".  Buildings with fewer than
    min_points roof points are left out (nothing is invented)."""
    _need()
    b = pts["cls"] == BUILDING
    bx, bz, by = pts["x"][b], pts["z"][b], pts["y"][b]
    out = {}
    for bid, poly in footprints.items():
        xs = [p[0] for p in poly]
        zs = [p[1] for p in poly]
        near = (bx >= min(xs)) & (bx <= max(xs)) & (bz >= min(zs)) & (bz <= max(zs))
        px, pz, py = bx[near], bz[near], by[near]
        ins = _inside(px, pz, poly)
        px, pz, py = px[ins], pz[ins], py[ins]
        if py.size < min_points:
            continue
        gx = np.linspace(min(xs), max(xs), 6)
        gz = np.linspace(min(zs), max(zs), 6)
        gxx, gzz = np.meshgrid(gx, gz)
        gins = _inside(gxx.ravel(), gzz.ravel(), poly)
        base_vals = dtm.at(gxx.ravel()[gins], gzz.ravel()[gins]) if gins.any() else dtm.at(np.mean(xs), np.mean(zs))
        base_vals = base_vals[~np.isnan(base_vals)]
        if base_vals.size == 0:
            continue
        base = float(np.percentile(base_vals, 10))
        ground_here = dtm.at(px, pz)
        rel = py - np.where(np.isnan(ground_here), base, ground_here)       # roof height above the ground right under it
        eave = float(np.percentile(rel, 30))
        ridge = float(np.percentile(py, 98)) - base
        out[bid] = {"base": round(base, 2), "eave": round(eave, 2), "ridge": round(ridge, 2),
                    "h": round(ridge, 2), "roof": _roof_shape(px, pz, rel), "points": int(py.size)}
    return out


def _roof_shape(px, pz, rel):
    """flat / gabled / hipped from the roof heights `rel` above the ground: a gable is lower towards the long edges and
    its ridge keeps its height to the ends; a hip's ridge also drops towards the short ends."""
    if np.percentile(rel, 98) - np.percentile(rel, 5) < 0.6:
        return "flat"
    cx, cz = px.mean(), pz.mean()
    w, v = np.linalg.eigh(np.cov(np.vstack([px - cx, pz - cz])))
    major, minor = v[:, 1], v[:, 0]
    across = np.abs((px - cx) * minor[0] + (pz - cz) * minor[1])         # distance from the middle line
    along = (px - cx) * major[0] + (pz - cz) * major[1]
    if np.corrcoef(across, rel)[0, 1] >= -0.5:
        return "flat"
    ridge = across < 0.25 * across.max()
    mid = ridge & (np.abs(along) < 0.3 * np.abs(along).max())
    end = ridge & (np.abs(along) > 0.75 * np.abs(along).max())
    if mid.sum() > 3 and end.sum() > 3 and rel[mid].mean() - rel[end].mean() > 0.6:
        return "hipped"
    return "gabled"


# ----------------------------------------------------------------- trees
def find_trees(pts, rect, footprints=None, cell=1.0, min_height=3.0, window=3):
    """Tree tops: local maxima of the canopy height (surface - ground) of non-building cells that are at least
    min_height tall; crown radius from the extent where the canopy stays above half the tree's height."""
    _need()
    dtm = ground_model(pts, rect, cell)
    veg = pts["cls"] == VEG_HIGH
    canopy = Raster(rect, cell)
    canopy.v = _grid_stat(canopy, pts["x"][veg], pts["z"][veg], pts["y"][veg], "max")
    chm = canopy.v - dtm.v
    chm[np.isnan(chm)] = 0.0
    chm[chm < 0] = 0.0
    if footprints:
        for poly in footprints.values():
            xs = [p[0] for p in poly]
            zs = [p[1] for p in poly]
            i0, j0 = int((min(xs) - rect[0]) / cell) - 1, int((min(zs) - rect[1]) / cell) - 1
            i1, j1 = int((max(xs) - rect[0]) / cell) + 1, int((max(zs) - rect[1]) / cell) + 1
            for j in range(max(j0, 0), min(j1 + 1, chm.shape[0])):
                for i in range(max(i0, 0), min(i1 + 1, chm.shape[1])):
                    x, z = canopy.centre(i, j)
                    if _inside(np.array([x]), np.array([z]), poly)[0]:
                        chm[j, i] = 0.0
    r = window // 2
    p = np.pad(chm, r, constant_values=0.0)
    mx = np.zeros_like(chm)
    for dj in range(window):
        for di in range(window):
            mx = np.maximum(mx, p[dj:dj + chm.shape[0], di:di + chm.shape[1]])
    peaks = np.argwhere((chm >= mx) & (chm >= min_height))
    trees = []
    for j, i in peaks:
        h = float(chm[j, i])
        rad = 1
        while rad < 8 and chm[max(j - rad, 0):j + rad + 1, max(i - rad, 0):i + rad + 1].mean() > 0.5 * h * 0.55:
            rad += 1
        x, z = canopy.centre(i, j)
        trees.append({"x": round(float(x), 2), "z": round(float(z), 2), "h": round(h, 2), "r": round(rad * cell, 1)})
    return trees


# ----------------------------------------------------------------- bridges
def bridge_deck(pts, polyline, half_width=8.0, step=3.0):
    """Deck height along a road polyline from class-17 points: [(arc length, height or None)] every `step` metres
    (the median of the deck points within half_width of the sample, None where there are none)."""
    _need()
    d = pts["cls"] == BRIDGE
    dx, dz, dy = pts["x"][d], pts["z"][d], pts["y"][d]
    out, arc = [], 0.0
    for k in range(len(polyline) - 1):
        a, b = polyline[k], polyline[k + 1]
        seg = math.hypot(b[0] - a[0], b[1] - a[1])
        n = max(1, int(math.ceil(seg / step)))
        for m in range(n):
            t = m / n
            x, z = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
            near = (np.abs(dx - x) < half_width) & (np.abs(dz - z) < half_width)
            sel = near & ((dx - x) ** 2 + (dz - z) ** 2 < half_width ** 2)
            out.append((round(arc + seg * t, 2), round(float(np.median(dy[sel])), 2) if sel.sum() >= 5 else None))
        arc += seg
    return out
