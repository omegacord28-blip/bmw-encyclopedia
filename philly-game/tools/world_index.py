"""Spatial helpers for convert.py (standard library only): where sidewalks stop at
side streets, and where trees may stand. All coordinates are local metres (x east, z south).
"""
import math
import random
from collections import defaultdict

CELL = 32.0


def _seg_dist2(px, pz, x0, z0, x1, z1):
    dx, dz = x1 - x0, z1 - z0
    l2 = dx * dx + dz * dz
    t = 0.0 if l2 < 1e-9 else max(0.0, min(1.0, ((px - x0) * dx + (pz - z0) * dz) / l2))
    qx, qz = x0 + t * dx - px, z0 + t * dz - pz
    return qx * qx + qz * qz


def point_in_ring(x, z, ring):
    inside = False
    j = len(ring) - 1
    for i in range(len(ring)):
        xi, zi = ring[i]
        xj, zj = ring[j]
        if (zi > z) != (zj > z) and x < (xj - xi) * (z - zi) / (zj - zi) + xi:
            inside = not inside
        j = i
    return inside


class RoadIndex:
    """Drivable road segments in a grid; every segment remembers its way and half width."""

    def __init__(self):
        self.cells = defaultdict(list)

    def add_way(self, wid, pts, half_w):
        r = half_w + 2.0
        for i in range(len(pts) - 1):
            x0, z0 = pts[i]
            x1, z1 = pts[i + 1]
            seg = (wid, x0, z0, x1, z1, half_w)
            for cx in range(math.floor((min(x0, x1) - r) / CELL), math.floor((max(x0, x1) + r) / CELL) + 1):
                for cz in range(math.floor((min(z0, z1) - r) / CELL), math.floor((max(z0, z1) + r) / CELL) + 1):
                    self.cells[(cx, cz)].append(seg)

    def blocked(self, px, pz, exclude, margin):
        """True if the point lies on the pavement (+margin) of any road other than `exclude`."""
        for wid, x0, z0, x1, z1, hw in self.cells.get((math.floor(px / CELL), math.floor(pz / CELL)), ()):
            if wid != exclude:
                lim = hw + margin
                if _seg_dist2(px, pz, x0, z0, x1, z1) < lim * lim:
                    return True
        return False

    def clearance(self, px, pz):
        """Distance from the point to the nearest pavement edge (negative = on a road)."""
        best = 1e9
        for wid, x0, z0, x1, z1, hw in self.cells.get((math.floor(px / CELL), math.floor(pz / CELL)), ()):
            best = min(best, math.sqrt(_seg_dist2(px, pz, x0, z0, x1, z1)) - hw)
        return best


class BuildingIndex:
    BCELL = 40.0

    def __init__(self):
        self.cells = defaultdict(list)

    def add(self, ring):
        xs = [p[0] for p in ring]
        zs = [p[1] for p in ring]
        item = (min(xs), min(zs), max(xs), max(zs), ring)
        for cx in range(math.floor(item[0] / self.BCELL), math.floor(item[2] / self.BCELL) + 1):
            for cz in range(math.floor(item[1] / self.BCELL), math.floor(item[3] / self.BCELL) + 1):
                self.cells[(cx, cz)].append(item)

    def contains(self, px, pz, margin=0.0):
        for x0, z0, x1, z1, ring in self.cells.get((math.floor(px / self.BCELL), math.floor(pz / self.BCELL)), ()):
            if x0 - margin <= px <= x1 + margin and z0 - margin <= pz <= z1 + margin:
                if point_in_ring(px, pz, ring):
                    return True
                if margin > 0:
                    for i in range(len(ring)):
                        a, b = ring[i], ring[(i + 1) % len(ring)]
                        if _seg_dist2(px, pz, a[0], a[1], b[0], b[1]) < margin * margin:
                            return True
        return False


def _segments_cross(a, b, c, d):
    def o(p, q, r):
        return (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])
    return o(a, b, c) * o(a, b, d) < 0 and o(c, d, a) * o(c, d, b) < 0


def chunks_overlapping(ring, size):
    """Chunk keys (cx, cz) whose square really touches the polygon `ring` (not just its bbox)."""
    xs = [p[0] for p in ring]
    zs = [p[1] for p in ring]
    c0x, c1x = math.floor(min(xs) / size), math.floor(max(xs) / size)
    c0z, c1z = math.floor(min(zs) / size), math.floor(max(zs) / size)
    if c0x == c1x and c0z == c1z:
        return [(c0x, c0z)]
    out = []
    for cx in range(c0x, c1x + 1):
        for cz in range(c0z, c1z + 1):
            x0, z0 = cx * size, cz * size
            x1, z1 = x0 + size, z0 + size
            hit = any(x0 <= p[0] <= x1 and z0 <= p[1] <= z1 for p in ring) \
                or point_in_ring((x0 + x1) * 0.5, (z0 + z1) * 0.5, ring)
            if not hit:
                rect = [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
                for i in range(len(ring)):
                    a, b = ring[i], ring[(i + 1) % len(ring)]
                    if any(_segments_cross(a, b, rect[k], rect[(k + 1) % 4]) for k in range(4)):
                        hit = True
                        break
            if hit:
                out.append((cx, cz))
    return out


def arcs_of(pts):
    out = [0.0]
    for i in range(1, len(pts)):
        out.append(out[-1] + math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]))
    return out


def point_at(pts, arcs, s):
    """(x, z, nx, nz): position at arc length s and the unit normal (-dz, dx) of its segment."""
    i = 0
    while i < len(pts) - 2 and arcs[i + 1] < s:
        i += 1
    seg = arcs[i + 1] - arcs[i]
    t = 0.0 if seg < 1e-9 else (s - arcs[i]) / seg
    x0, z0 = pts[i]
    x1, z1 = pts[i + 1]
    dx, dz = x1 - x0, z1 - z0
    d = math.hypot(dx, dz) or 1.0
    return x0 + dx * t, z0 + dz * t, -dz / d, dx / d


def sidewalk_spans(pts, arcs, side, half_w, wid, roads, curb, sw_w, step=1.5, min_len=2.5):
    """Arc-length intervals [s0, s1, ...] along one side of a road where a sidewalk fits, i.e.
    where it does not run over another road's pavement (side streets, driveways).
    `side` is +1 for the positive-normal side (see point_at) or -1."""
    off = half_w + curb + sw_w * 0.5
    total = arcs[-1]
    n = max(2, int(total / step) + 1)
    out = []
    start = None
    for k in range(n + 1):
        s = min(total, k * total / n)
        x, z, nx, nz = point_at(pts, arcs, s)
        free = not roads.blocked(x + nx * off * side, z + nz * off * side, wid, 0.6)
        if free and start is None:
            start = s
        if (not free or k == n) and start is not None:
            end = s if free else max(start, s - total / n)
            if end - start >= min_len:
                out += [round(start, 1), round(end, 1)]
            start = None
    return out


def clip_spans(spans, a0, a1):
    """Intervals of `spans` inside [a0, a1], shifted so a0 becomes 0."""
    out = []
    for i in range(0, len(spans), 2):
        lo, hi = max(spans[i], a0), min(spans[i + 1], a1)
        if hi - lo >= 1.0:
            out += [round(lo - a0, 1), round(hi - a0, 1)]
    return out


def covered(spans, s):
    return any(spans[i] <= s <= spans[i + 1] for i in range(0, len(spans), 2))


# ------------------------------------------------------------------ trees
# [x, z, scale, type (0 broadleaf / 1 conifer), solid (1 = trunk collides: next to a road)]
def make_rng(key):
    return random.Random((int(key) * 2654435761) % (2 ** 32))


def tree_tuple(x, z, s, t, roads):
    solid = 1 if roads.clearance(x, z) < 4.5 else 0
    return [round(x, 1), round(z, 1), round(s, 2), t, solid]


def scatter_polygon(ring, spacing, keep, rng, roads, buildings, scale=(0.8, 1.25), conifer=0.0):
    """Jittered-grid trees inside `ring` that stand neither on a road nor in a building."""
    xs = [p[0] for p in ring]
    zs = [p[1] for p in ring]
    out = []
    gx = min(xs) + rng.uniform(0, spacing)
    while gx < max(xs):
        gz = min(zs) + rng.uniform(0, spacing)
        while gz < max(zs):
            px = gx + rng.uniform(-0.4, 0.4) * spacing
            pz = gz + rng.uniform(-0.4, 0.4) * spacing
            if rng.random() < keep and point_in_ring(px, pz, ring) \
                    and roads.clearance(px, pz) > 2.5 and not buildings.contains(px, pz, 1.5):
                out.append(tree_tuple(px, pz, rng.uniform(*scale), 1 if rng.random() < conifer else 0, roads))
            gz += spacing
        gx += spacing
    return out
