"""House annotation for convert.py (standard library only).

For every building that looks like a house (small, low, not a shop / industrial building) this adds to its record:

    t   1 = detached house (gable roof in the game), 2 = attached (row house: shares a wall with a neighbour)
    f   index of the front edge: the polygon edge p[f] -> p[f+1] that faces the nearest street
    lw  the front lawn: [ax, az, bx, bz, rbx, rbz, rax, raz] = the two ends of the front edge and the two points
        where the lawn meets the outer edge of the pavement (kerb + sidewalk) of the street

so the game can draw a mown lawn between the house and the sidewalk, a door and a garage on the front wall and a
driveway. Everything is geometry on the already projected local coordinates (metres).
"""
import math
from collections import defaultdict

CELL = 40.0
MAX_LAWN = 28.0          # no lawn is drawn where the street is further away than this
MIN_LAWN = 2.0           # ... or nearer than this (the house is on the pavement)


def _seg_nearest(px, pz, x0, z0, x1, z1):
    dx, dz = x1 - x0, z1 - z0
    ll = dx * dx + dz * dz
    t = 0.0 if ll < 1e-9 else max(0.0, min(1.0, ((px - x0) * dx + (pz - z0) * dz) / ll))
    qx, qz = x0 + dx * t, z0 + dz * t
    return qx, qz, math.hypot(px - qx, pz - qz)


class StreetIndex:
    """Street centre lines (no service roads or footpaths) in a grid; nearest() gives the closest point."""

    def __init__(self):
        self.cells = defaultdict(list)

    def add(self, pts, reach):
        for i in range(len(pts) - 1):
            x0, z0 = pts[i]
            x1, z1 = pts[i + 1]
            seg = (x0, z0, x1, z1, reach)
            r = reach + MAX_LAWN + 4.0
            for cx in range(math.floor((min(x0, x1) - r) / CELL), math.floor((max(x0, x1) + r) / CELL) + 1):
                for cz in range(math.floor((min(z0, z1) - r) / CELL), math.floor((max(z0, z1) + r) / CELL) + 1):
                    self.cells[(cx, cz)].append(seg)

    def nearest(self, px, pz):
        """(qx, qz, distance to the centre line, pavement reach of that street) or None."""
        best = None
        for x0, z0, x1, z1, reach in self.cells.get((math.floor(px / CELL), math.floor(pz / CELL)), ()):
            qx, qz, d = _seg_nearest(px, pz, x0, z0, x1, z1)
            if best is None or d - reach < best[2] - best[3]:
                best = (qx, qz, d, reach)
        return best


def _area(ring):
    s = 0.0
    for i in range(len(ring)):
        a, b = ring[i], ring[(i + 1) % len(ring)]
        s += a[0] * b[1] - b[0] * a[1]
    return s * 0.5


def _inside(x, z, ring):
    ins = False
    j = len(ring) - 1
    for i in range(len(ring)):
        xi, zi = ring[i]
        xj, zj = ring[j]
        if (zi > z) != (zj > z) and x < (xj - xi) * (z - zi) / (zj - zi) + xi:
            ins = not ins
        j = i
    return ins


def annotate(cands, all_rings, street_reach, stats):
    """`cands`: [(record, ring)] of house-like buildings; `all_rings`: [(id, ring)] of every building (to find
    shared walls); `street_reach`: [(points, half_width_with_pavement)] of the streets."""
    streets = StreetIndex()
    for pts, reach in street_reach:
        streets.add(pts, reach)
    grid = defaultdict(list)
    for bid, ring in all_rings:
        xs = [p[0] for p in ring]
        zs = [p[1] for p in ring]
        for cx in range(math.floor(min(xs) / CELL), math.floor(max(xs) / CELL) + 1):
            for cz in range(math.floor(min(zs) / CELL), math.floor(max(zs) / CELL) + 1):
                grid[(cx, cz)].append((bid, ring))

    def other_building(x, z, own):
        for bid, ring in grid.get((math.floor(x / CELL), math.floor(z / CELL)), ()):
            if bid != own and _inside(x, z, ring):
                return True
        return False

    for rec, ring in cands:
        n = len(ring)
        ccw = _area(ring) > 0.0
        edges = []
        attached = 0
        for i in range(n):
            a, b = ring[i], ring[(i + 1) % n]
            dx, dz = b[0] - a[0], b[1] - a[1]
            ln = math.hypot(dx, dz)
            if ln < 2.5:
                continue
            nx, nz = dz / ln, -dx / ln              # outward normal (flipped below for clockwise rings)
            if not ccw:
                nx, nz = -nx, -nz
            mx, mz = (a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5
            shared = other_building(mx + nx * 0.4, mz + nz * 0.4, rec["i"])
            if shared and ln > 3.0:
                attached += 1
            edges.append((i, ln, nx, nz, mx, mz, shared))
        rec["t"] = 2 if attached else 1
        stats["houses_attached" if attached else "houses_detached"] += 1
        # the front: the free edge that looks at the nearest street and is closest to it
        best = None
        for i, ln, nx, nz, mx, mz, shared in edges:
            if shared or ln < 3.5:
                continue
            hit = streets.nearest(mx, mz)
            if hit is None:
                continue
            qx, qz, d, reach = hit
            if d > reach + MAX_LAWN:
                continue
            vx, vz = qx - mx, qz - mz
            vl = math.hypot(vx, vz) or 1.0
            if (nx * vx + nz * vz) / vl < 0.55:
                continue
            depth = d - reach
            if best is None or depth < best[0] - 0.5 or (abs(depth - best[0]) <= 0.5 and ln > best[1]):
                best = (depth, ln, i)
        if best is None:
            continue
        i = best[2]
        rec["f"] = i
        a, b = ring[i], ring[(i + 1) % n]
        out = []
        ok = True
        for c in (b, a):                            # lawn corners: B, A and where they meet the pavement edge
            hit = streets.nearest(c[0], c[1])
            if hit is None:
                ok = False
                break
            qx, qz, d, reach = hit
            if d - reach < MIN_LAWN or d - reach > MAX_LAWN:
                ok = False
                break
            ux, uz = (c[0] - qx) / d, (c[1] - qz) / d
            out.append((qx + ux * (reach + 0.05), qz + uz * (reach + 0.05)))
        if not ok:
            continue
        rb, ra = out
        quad = [a, b, rb, ra]
        # a proper (convex, untangled) quad that does not sit on top of another building
        s1 = (b[0] - a[0]) * (rb[1] - a[1]) - (b[1] - a[1]) * (rb[0] - a[0])
        s2 = (rb[0] - a[0]) * (ra[1] - a[1]) - (rb[1] - a[1]) * (ra[0] - a[0])
        if s1 * s2 <= 0.0 or abs(_area(quad)) < 6.0:
            continue
        cx = sum(p[0] for p in quad) * 0.25
        cz = sum(p[1] for p in quad) * 0.25
        probes = [(cx, cz), ((a[0] + rb[0]) * 0.5, (a[1] + rb[1]) * 0.5), ((b[0] + ra[0]) * 0.5, (b[1] + ra[1]) * 0.5)]
        if any(other_building(px, pz, rec["i"]) for px, pz in probes):
            continue
        rec["lw"] = [round(v, 1) for p in quad for v in p]
        stats["house_lawns"] += 1
