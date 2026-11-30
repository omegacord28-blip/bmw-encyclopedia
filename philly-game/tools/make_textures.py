#!/usr/bin/env python3
"""Procedural, seamlessly tileable detail textures (stdlib only, deterministic).

Output: ../assets/textures/*.png  (8-bit RGB).  Run:  python3 make_textures.py
"""
import math
import os
import random
import struct
import sys
import time
import zlib

OUT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                    '..', 'assets', 'textures'))
TAU = math.tau


# ----------------------------------------------------------------- helpers
def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def sstep(a, b, x):
    t = (x - a) / (b - a)
    t = 0.0 if t < 0.0 else 1.0 if t > 1.0 else t
    return t * t * (3.0 - 2.0 * t)


def cells(tile_m, cell_m):
    """Lattice cell count so that one cell is ~cell_m metres on a tile_m tile."""
    return max(2, int(round(tile_m / cell_m)))


def vnoise(rng, w, h, gx, gy):
    """Tileable smoothstep value noise, gx*gy lattice (wraps), flat list in [0,1)."""
    gx, gy = min(gx, w), min(gy, h)
    lat = [[rng.random() for _ in range(gx)] for _ in range(gy)]
    cols = []
    for x in range(w):
        f = x * gx / w
        i = int(f)
        t = f - i
        cols.append((i, (i + 1) % gx, t * t * (3.0 - 2.0 * t)))
    out = []
    for y in range(h):
        f = y * gy / h
        j = int(f)
        t = f - j
        t = t * t * (3.0 - 2.0 * t)
        rl = [a + (b - a) * t for a, b in zip(lat[j], lat[(j + 1) % gy])]
        out += [rl[i0] + (rl[i1] - rl[i0]) * tx for i0, i1, tx in cols]
    return out


def fbm(rng, w, h, gx, gy, octaves=4, gain=0.5):
    acc, amp, tot = None, 1.0, 0.0
    for o in range(octaves):
        layer = vnoise(rng, w, h, gx << o, gy << o)
        acc = [v * amp for v in layer] if acc is None else [a + v * amp for a, v in zip(acc, layer)]
        tot += amp
        amp *= gain
    return [a / tot for a in acc]


def zn(v, std=1.0):
    """Zero-mean, given-std copy of a layer."""
    n = len(v)
    m = sum(v) / n
    s = math.sqrt(sum((x - m) * (x - m) for x in v) / n) or 1.0
    k = std / s
    return [(x - m) * k for x in v]


def white(rng, n):
    return [(rng.random() - 0.5) * 3.4641 for _ in range(n)]  # std 1


def lin(base, *terms):
    out = [base] * len(terms[0][0])
    for layer, k in terms:
        out = [o + v * k for o, v in zip(out, layer)]
    return out


def mean(v):
    return sum(v) / len(v)


def fit_mean(v, target):
    k = target / mean(v)
    return [x * k for x in v]


def norm_tint(t):
    k = 0.2126 * t[0] + 0.7152 * t[1] + 0.0722 * t[2]
    return tuple(c / k for c in t)


def box_profile(n, start, length, e=2.0):
    """1D soft box (wraps) over n pixels."""
    out = []
    for i in range(n):
        rel = ((i + 0.5 - start + e) % n) - e
        out.append(sstep(-e, e, rel) * sstep(-e, e, length - rel))
    return out


def splat(buf, w, h, x, y, amp):
    """Bilinear point splat with wrap."""
    xi, yi = math.floor(x), math.floor(y)
    fx, fy = x - xi, y - yi
    x0, x1 = xi % w, (xi + 1) % w
    y0, y1 = (yi % h) * w, ((yi + 1) % h) * w
    buf[y0 + x0] += amp * (1 - fx) * (1 - fy)
    buf[y0 + x1] += amp * fx * (1 - fy)
    buf[y1 + x0] += amp * (1 - fx) * fy
    buf[y1 + x1] += amp * fx * fy


def blob(buf, w, h, cx, cy, rx, ry, amp, power=1.5):
    for yy in range(int(math.floor(cy - ry)), int(math.ceil(cy + ry)) + 1):
        dy = (yy + 0.5 - cy) / ry
        row = (yy % h) * w
        for xx in range(int(math.floor(cx - rx)), int(math.ceil(cx + rx)) + 1):
            dx = (xx + 0.5 - cx) / rx
            d2 = dx * dx + dy * dy
            if d2 < 1.0:
                buf[row + xx % w] += amp * (1.0 - d2) ** power


def crack(buf, w, h, rng, x, y, ang, length, amp, step=0.8, wobble=0.09, depth=0):
    for _ in range(int(length / step)):
        ang += rng.uniform(-wobble, wobble)
        x += math.cos(ang) * step
        y += math.sin(ang) * step
        splat(buf, w, h, x, y, -amp)
        if depth < 2 and rng.random() < 0.012:
            crack(buf, w, h, rng, x, y, ang + rng.choice((-1, 1)) * rng.uniform(0.5, 1.0),
                  length * 0.35, amp * 0.8, step, wobble, depth + 1)


def to_bytes(vals, dither=None):
    if dither is None:
        return bytes([0 if v <= 0.0 else 255 if v >= 1.0 else int(v * 255.0 + 0.5) for v in vals])
    r = dither.random
    return bytes([0 if v <= 0.0 else 255 if v >= 1.0 else int(v * 255.0 + r()) for v in vals])


def save_png(name, w, h, R, G, B, dither=True):
    rgb = bytearray(w * h * 3)
    d = random.Random(99) if dither else None
    rgb[0::3] = to_bytes(R, d)
    rgb[1::3] = to_bytes(G, d)
    rgb[2::3] = to_bytes(B, d)
    stride = w * 3
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        raw += rgb[y * stride:(y + 1) * stride]

    def chunk(tag, data):
        return (struct.pack('>I', len(data)) + tag + data +
                struct.pack('>I', zlib.crc32(tag + data) & 0xffffffff))

    png = (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) +
           chunk(b'IDAT', zlib.compress(bytes(raw), 9)) + chunk(b'IEND', b''))
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, name), 'wb') as f:
        f.write(png)


def save_gray(name, w, h, g, tint=(1.0, 1.0, 1.0)):
    t = norm_tint(tint)
    save_png(name, w, h, [v * t[0] for v in g], [v * t[1] for v in g], [v * t[2] for v in g])


# ------------------------------------------------------------------ asphalt
def tex_asphalt():
    rng = random.Random(1101)
    W = H = 512
    TW, TH = 6.0, 3.5                      # metres per tile (u, v)
    n = W * H
    mottle = zn(fbm(rng, W, H, cells(TW, 1.6), cells(TH, 1.6), 3))
    mid = zn(fbm(rng, W, H, cells(TW, 0.3), cells(TH, 0.3), 2))
    fine = zn(vnoise(rng, W, H, cells(TW, 0.03), cells(TH, 0.03)))
    g = lin(0.85, (mottle, 0.022), (mid, 0.018), (fine, 0.026), (white(rng, n), 0.034))
    g = [v + (0.07 if r > 0.965 else -0.05 if r < 0.025 else 0.0)
         for v, r in zip(g, [rng.random() for _ in range(n)])]
    for _ in range(420):                   # lighter pebbles (+ a few dark pits)
        r = rng.uniform(0.008, 0.02)
        amp = rng.uniform(0.05, 0.13) * (1.0 if rng.random() < 0.85 else -0.8)
        blob(g, W, H, rng.random() * W, rng.random() * H, r * W / TW, r * H / TH, amp)
    # tyre-wear tracks
    wob = zn(fbm(rng, W, H, cells(TW, 1.0), cells(TH, 1.0), 3))
    half = 0.07
    for y in range(H):
        v = (y + 0.5) / H
        dy = min(abs(v - 0.25), abs(v - 0.75))
        if dy > half + 0.04:
            continue
        base = y * W
        for x in range(W):
            d = dy + wob[base + x] * 0.012
            if d < half:
                k = math.cos(d / half * 1.5708)
                g[base + x] *= 1.0 - 0.12 * k * k
    # repair patches (x0, y0, w, h as fractions; tone factor)
    for fx, fy, fw, fh, fac in ((0.10, 0.40, 0.26, 0.17, 0.925), (0.83, 0.62, 0.28, 0.10, 1.055)):
        mx, mxb = box_profile(W, fx * W, fw * W, 2.5), box_profile(W, fx * W - 2, fw * W + 4, 1.5)
        my, myb = box_profile(H, fy * H, fh * H, 2.5), box_profile(H, fy * H - 2, fh * H + 4, 1.5)
        for y in range(H):
            a, b = my[y], myb[y]
            if b <= 0.001:
                continue
            base = y * W
            for x in range(W):
                mb = mxb[x] * b
                if mb > 0.001:
                    m = mx[x] * a
                    g[base + x] *= 1.0 + (fac - 1.0) * m - 0.045 * (mb - m)
    for _ in range(5):                     # hairline cracks, mostly along the lane
        ang = rng.choice((0.0, math.pi)) + rng.uniform(-0.5, 0.5)
        crack(g, W, H, rng, rng.random() * W, rng.random() * H, ang, rng.uniform(120, 260), 0.17)
    crack(g, W, H, rng, rng.random() * W, rng.random() * H, 1.6, 70, 0.17)
    crack(g, W, H, rng, rng.random() * W, rng.random() * H, 1.4, 55, 0.17)
    save_gray('asphalt.png', W, H, fit_mean(g, 0.85), (0.985, 0.99, 1.0))


# ----------------------------------------------------------------- sidewalk
def tex_sidewalk():
    rng = random.Random(2202)
    W = H = 512
    T, S = 4.0, 256                        # 4 m tile, 256 px slabs (2 m squares: one slab across a 2 m pavement)
    n = W * H
    low = zn(fbm(rng, W, H, cells(T, 0.9), cells(T, 0.9), 3))
    mid = zn(fbm(rng, W, H, cells(T, 0.1), cells(T, 0.1), 2))
    fine = zn(vnoise(rng, W, H, cells(T, 0.012), cells(T, 0.012)))
    g = lin(0.88, (low, 0.016), (mid, 0.014), (fine, 0.014), (white(rng, n), 0.024))
    slab = [[rng.uniform(-0.035, 0.035) for _ in range(2)] for _ in range(2)]
    sx = [x // S for x in range(W)]
    g = [v + slab[i // W // S][sx[i % W]] for i, v in enumerate(g)]
    for _ in range(8):                     # stains
        cx, cy = rng.random() * W, rng.random() * H
        rx = rng.uniform(15, 45)
        for _ in range(3):
            blob(g, W, H, cx + rng.uniform(-rx, rx) * 0.6, cy + rng.uniform(-rx, rx) * 0.6,
                 rx * rng.uniform(0.6, 1.1), rx * rng.uniform(0.5, 1.0), -rng.uniform(0.02, 0.04), 1.0)
    gum = [(rng.random() * W, rng.random() * H) for _ in range(3)]
    for k in range(34):                    # gum spots, some clustered
        if k < 24:
            cx, cy = gum[k % 3]
            cx += rng.uniform(-40, 40)
            cy += rng.uniform(-40, 40)
        else:
            cx, cy = rng.random() * W, rng.random() * H
        r = rng.uniform(1.5, 3.2)
        blob(g, W, H, cx, cy, r, r, -rng.uniform(0.11, 0.19), 0.35)
    # expansion joints (centred on x = 0 and 256, y likewise), anti-aliased
    dist = []
    for i in range(W):
        m = (i + 0.5) % S
        dist.append(min(m, S - m))
    cov = [clamp((1.4 + 1.1 - d) / 1.3) for d in dist]          # wider, darker joints: the slabs read as slabs
    bev = [0.03 * (1.0 - sstep(1.5, 6.0, d)) for d in dist]
    for y in range(H):
        cy, by, base = cov[y], bev[y], y * W
        g[base:base + W] = [(v + (b if b > by else by)) * (1.0 - 0.52 * (c if c > cy else cy))
                            for v, c, b in zip(g[base:base + W], cov, bev)]
    for _ in range(4):
        crack(g, W, H, rng, rng.uniform(20, W - 20), rng.uniform(20, H - 20),
              rng.uniform(0, TAU), rng.uniform(60, 150), 0.14)
    save_gray('sidewalk.png', W, H, fit_mean(g, 0.88), (1.0, 0.995, 0.985))


# --------------------------------------------------------------------- lawn
def tex_lawn():
    """A mown front lawn: fine grass, soft clumps and light / dark mowing stripes 1 m wide (8 m tile)."""
    rng = random.Random(7707)
    W = H = 512
    T = 8.0
    n = W * H
    patch_ = zn(fbm(rng, W, H, cells(T, 1.6), cells(T, 1.6), 3))
    clump = zn(fbm(rng, W, H, cells(T, 0.25), cells(T, 0.25), 2))
    fine = zn(vnoise(rng, W, H, cells(T, 0.03), cells(T, 0.03)))
    g = lin(0.86, (patch_, 0.018), (clump, 0.02), (fine, 0.026), (white(rng, n), 0.03))
    for _ in range(26000):                 # short blades
        x, y = rng.random() * W, rng.random() * H
        ang = -math.pi / 2 + rng.uniform(-0.6, 0.6)
        ln = rng.uniform(2, 5)
        amp = rng.uniform(0.03, 0.08) * (1 if rng.random() < 0.55 else -1)
        c, s = math.cos(ang), math.sin(ang)
        for k in range(int(ln)):
            splat(g, W, H, x + c * k, y + s * k, amp * (1.0 - k / ln))
    for y in range(H):                     # mowing stripes along x: 4 light + 4 dark bands per tile
        f = math.sin(y / H * TAU * 4.0)
        k = 1.0 + 0.075 * max(-1.0, min(1.0, f * 2.2))
        g[y * W:(y + 1) * W] = [v * k for v in g[y * W:(y + 1) * W]]
    save_gray('lawn.png', W, H, fit_mean(g, 0.86), (0.98, 1.0, 0.97))


# -------------------------------------------------------------- house siding
def tex_house():
    """American house facade: lap siding, white-framed double-hung windows with shutters; 8 x 6.4 m tile, ground
    floor at the bottom half, three windows per floor. Colour comes from the vertex colour (pastel siding)."""
    rng = random.Random(8808)
    W = H = 512
    n = W * H
    BH = 16                                # board height in px (0.2 m)
    nz = lin(0.0, (zn(fbm(rng, W, H, 3, 3, 3)), 0.01), (zn(vnoise(rng, W, H, 4, 120)), 0.012), (white(rng, n), 0.016))
    wall = []
    for y in range(H):
        ly = y % BH
        b = y // BH
        shade = (-0.045 if ly == BH - 1 else (-0.03 if ly == BH - 2 else (0.02 if ly < 2 else 0.0)))
        tone = 0.895 + 0.01 * ((b * 7919) % 5 - 2) + shade
        row = nz[y * W:(y + 1) * W]
        wall.extend(tone + v for v in row)
    wall = fit_mean(wall, 0.88)
    R, G, B = list(wall), list(wall), list(wall)
    E = ([0.0] * n, [0.0] * n, [0.0] * n)
    warm = (1.0, 214 / 255.0, 140 / 255.0)
    ww, wh, fx, fy = 64, 112, 5, 6
    litmap = {(0, 1): 0.9, (1, 0): 0.7, (1, 2): 0.8}
    for fl, y0 in ((0, 72), (1, 328)):
        for bay in range(3):
            x0 = 53 + 171 * bay
            window_surround((R, G, B), W, x0, y0, ww, wh, 6, 0.98)
            for sx in (x0 - 27, x0 + ww + 3):          # shutters
                for ly in range(wh):
                    for lx in range(24):
                        i = (y0 + ly) * W + sx + lx
                        v = 0.46 if (ly // 3) % 2 == 0 else 0.40
                        if lx < 2 or lx > 21:
                            v = 0.34
                        R[i] = G[i] = B[i] = v
    for fl, y0 in ((0, 72), (1, 328)):
        for bay in range(3):
            x0 = 53 + 171 * bay
            lit = (warm, litmap[(fl, bay)]) if (fl, bay) in litmap else None
            paint_window((R, G, B), E, W, x0, y0, ww, wh, fx, fy, True, True, 2,
                         rng.uniform(0.15, 0.18), lit, rng.uniform(0.3, 0.6))
    for y in range(H):                     # darker band at the floor line
        d = min(abs(y + 0.5 - 256.0), y + 0.5, H - y - 0.5)
        if d < 10.0:
            f = 1.0 - 0.08 * math.cos(d / 10.0 * 1.5708) ** 2
            for arr in (R, G, B):
                arr[y * W:(y + 1) * W] = [v * f for v in arr[y * W:(y + 1) * W]]
    save_png('facade_house.png', W, H, R, G, B)
    save_png('facade_house_emit.png', W, H, *E, dither=False)


# ------------------------------------------------------------------- ground
def tex_ground():
    rng = random.Random(3303)
    W = H = 512
    T = 8.0
    n = W * H
    patch = zn(fbm(rng, W, H, cells(T, 2.0), cells(T, 2.0), 3))
    clump = zn(fbm(rng, W, H, cells(T, 0.4), cells(T, 0.4), 2))
    fine = zn(vnoise(rng, W, H, cells(T, 0.04), cells(T, 0.04)))
    g = lin(0.85, (patch, 0.024), (clump, 0.024), (fine, 0.024), (white(rng, n), 0.03))
    for _ in range(16000):                 # grass blades
        x, y = rng.random() * W, rng.random() * H
        ang = -math.pi / 2 + rng.uniform(-0.5, 0.5)
        ln = rng.uniform(3, 8)
        amp = rng.uniform(0.04, 0.1) * (1 if rng.random() < 0.5 else -1)
        c, s = math.cos(ang), math.sin(ang)
        for k in range(int(ln)):
            splat(g, W, H, x + c * k, y + s * k, amp * (1.0 - k / ln))
    for _ in range(260):                   # soil specks
        r = rng.uniform(0.9, 2.2)
        blob(g, W, H, rng.random() * W, rng.random() * H, r, r, rng.uniform(-0.1, -0.04), 1.0)
    save_gray('ground.png', W, H, fit_mean(g, 0.85), (0.99, 1.0, 0.99))


# -------------------------------------------------------------------- water
def waves(rng, w, h, nw, kmin, kmax, ax=1.0):
    ws = []
    while len(ws) < nw:
        a, k = rng.uniform(0, TAU), rng.uniform(kmin, kmax)
        kx, ky = int(round(k * math.cos(a) * ax)), int(round(k * math.sin(a)))
        if kx or ky:
            ws.append((kx, ky, rng.uniform(0, TAU)))
    cx = [[math.cos(TAU * kx * x / w) for x in range(w)] for kx, _, _ in ws]
    sx = [[math.sin(TAU * kx * x / w) for x in range(w)] for kx, _, _ in ws]
    out = []
    for y in range(h):
        row = [0.0] * w
        for j, (kx, ky, ph) in enumerate(ws):
            a = TAU * ky * y / h + ph
            ca, sa = math.cos(a), math.sin(a)
            row = [r + ca * c - sa * s for r, c, s in zip(row, cx[j], sx[j])]
        out += row
    k = math.sqrt(2.0 / nw)
    return [v * k for v in out]


def tex_water():
    rng = random.Random(4404)
    W = H = 256
    big = [max(0.0, 1.0 - abs(s) * 1.5) ** 2 for s in waves(rng, W, H, 7, 3, 6, 0.7)]
    small = [max(0.0, 1.0 - abs(s) * 1.7) ** 2.5 for s in waves(rng, W, H, 9, 8, 15, 0.8)]
    low = zn(fbm(rng, W, H, 3, 3, 3))
    g = lin(0.866, (big, 0.075), (small, 0.05), (low, 0.006))
    save_gray('water.png', W, H, fit_mean(g, 0.9), (0.975, 0.99, 1.03))


# --------------------------------------------------------------------- roof
def tex_roof():
    rng = random.Random(5505)
    W = H = 256
    T = 4.0
    NS, RH = 12, 16                        # shingles per row, rows 0.25 m = 16 px
    n = W * H
    low = zn(fbm(rng, W, H, cells(T, 1.0), cells(T, 1.0), 3))
    fine = zn(vnoise(rng, W, H, cells(T, 0.025), cells(T, 0.025)))
    g = lin(0.82, (low, 0.015), (fine, 0.02), (white(rng, n), 0.03))
    vs = [0.78, 0.85, 0.92, 0.97, 0.99, 1.0, 1.0, 1.01, 1.01, 1.02, 1.02, 1.03, 1.03, 1.04, 1.05, 1.0]
    sw = W / NS
    for y in range(H):
        r, ly = y // RH, y % RH
        if ly == 0:
            off = (r % 2) * 0.5 + rng.uniform(-0.12, 0.12)
            sb = [rng.uniform(-0.055, 0.055) for _ in range(NS)]
            ids, cov = [], []
            for x in range(W):
                u = (x + 0.5) / sw - off
                i = math.floor(u)
                d = min(u - i, 1.0 - (u - i)) * sw
                ids.append(i % NS)
                cov.append(clamp(1.05 - d))
        base = y * W
        k = vs[ly]
        g[base:base + W] = [v * (1.0 + sb[i]) * k * (1.0 - 0.26 * c)
                            for v, i, c in zip(g[base:base + W], ids, cov)]
    save_gray('roof.png', W, H, fit_mean(g, 0.82), (0.99, 0.99, 1.0))


# ------------------------------------------------------------ facade pieces
GLASS_T = norm_tint((0.80, 0.96, 1.16))


def paint_window(RGB, E, W, x0, y0, ww, wh, fx, fy, vmull, hmull, mw, lum, lit, streak):
    """Frame + mullions + dark glass into RGB=(R,G,B) flat lists; E=(ER,EG,EB) emissive or None.
    lit = (rgb 0..1, brightness) or None."""
    R, G, B = RGB
    gr, gg, gb = GLASS_T
    for ly in range(wh):
        t = (ly + 0.5) / wh
        for lx in range(ww):
            i = (y0 + ly) * W + x0 + lx
            u = (lx + 0.5) / ww
            if lx < fx or lx >= ww - fx or ly < fy or ly >= wh - fy:
                v = 0.96
                if lx == fx - 1 or lx == ww - fx or ly == fy - 1 or ly == wh - fy:
                    v = 0.84                      # inner bevel
                R[i] = G[i] = B[i] = v
                continue
            if (vmull and abs(lx + 0.5 - ww * 0.5) < mw * 0.5) or \
               (hmull and abs(ly + 0.5 - wh * 0.5) < mw * 0.5):
                R[i] = G[i] = B[i] = 0.96
                continue
            s = u + 0.55 * t - streak
            L = lum * (1.14 - 0.28 * t)
            L += 0.07 * math.exp(-(s / 0.07) ** 2) + 0.04 * math.exp(-((s - 0.3) / 0.025) ** 2)
            L *= 1.0 - 0.38 * max(0.0, 1.0 - (ly - fy) / 4.0) - 0.2 * max(0.0, 1.0 - (lx - fx) / 3.0)
            R[i], G[i], B[i] = L * gr, L * gg, L * gb
            if lit:
                (cr, cg, cb), br = lit
                k = br * (0.68 + 0.32 * (1.0 - t))
                E[0][i], E[1][i], E[2][i] = cr * k, cg * k, cb * k


def window_surround(RGB, W, x0, y0, ww, wh, sill_px, sill_lum):
    """Reveal shadow outline, stone sill and shadow under it, rain stain below."""
    R, G, B = RGB
    def mul(i, f):
        R[i] *= f
        G[i] *= f
        B[i] *= f
    for lx in range(-1, ww + 1):          # top / sides outline
        mul((y0 - 1) * W + x0 + lx, 0.72)
    for ly in range(-1, wh + 1):
        mul((y0 + ly) * W + x0 - 1, 0.72)
        mul((y0 + ly) * W + x0 + ww, 0.72)
    sx0, sx1 = x0 - sill_px, x0 + ww + sill_px
    for k, f in enumerate((0.78, 0.87, 0.94, 0.98)):      # shadow under the sill
        for x in range(sx0 + 1, sx1 - 1):
            mul((y0 + wh + sill_px + k) * W + x, f)
    for k in range(sill_px):
        v = sill_lum * (1.02 - 0.12 * k / max(1, sill_px - 1))
        for x in range(sx0, sx1):
            i = (y0 + wh + k) * W + x
            R[i] = G[i] = B[i] = v
    for k in range(40):                    # faint rain streak below the sill
        f = 1.0 - 0.05 * (1.0 - k / 40.0) ** 1.5
        for x in range(x0 + 3, x0 + ww - 3):
            e = min(x - x0 - 3, x0 + ww - 4 - x)
            mul((y0 + wh + sill_px + 4 + k) * W + x, 1.0 - (1.0 - f) * min(1.0, e / 5.0))


# -------------------------------------------------------------------- brick
def tex_brick():
    rng = random.Random(6606)
    W = H = 512
    NB, NC = 36, 85                        # bricks per course, courses per tile
    bw, ch = W / NB, H / NC
    n = W * H
    BR, MO = 0.815, 0.94
    low = zn(fbm(rng, W, H, 4, 4, 3))
    fine = zn(vnoise(rng, W, H, 180, 140))
    nz = lin(0.0, (low, 0.012), (fine, 0.016), (white(rng, n), 0.022))
    jit = [[BR + rng.uniform(-0.065, 0.065) - (0.09 if rng.random() < 0.07 else 0.0)
            for _ in range(NB)] for _ in range(NC)]
    ids, cv, ev = [], [], []
    for par in (0, 1):
        a, b, c = [], [], []
        for x in range(W):
            u = (x + 0.5 - bw * 0.5 * par) / bw
            i = math.floor(u)
            d = min(u - i, 1.0 - (u - i)) * bw
            a.append(i % NB)
            b.append(clamp(0.95 - d))
            c.append(1.0 - sstep(0.5, 2.5, d))
        ids.append(a)
        cv.append(b)
        ev.append(c)
    wall = []
    for y in range(H):
        yf = y + 0.5
        c = int(yf / ch)
        d = min(yf - c * ch, (c + 1) * ch - yf)
        chh, ehh = clamp(0.95 - d), 1.0 - sstep(0.5, 2.5, d)
        par, jc = c & 1, jit[c]
        nzr = nz[y * W:(y + 1) * W]
        for i, cvx, ex, nn in zip(ids[par], cv[par], ev[par], nzr):
            m = cvx if cvx > chh else chh
            e = ex if ex > ehh else ehh
            wall.append((jc[i] * (1.0 - 0.08 * e) + nn) * (1.0 - m) + (MO + nn * 0.6) * m)
    wall = fit_mean(wall, 0.84)
    for y in range(H):                     # darker band at the floor lines (y=256 and wrap y=0)
        yy = y + 0.5
        d = min(abs(yy - 256.0), yy, H - yy)
        if d < 14.0:
            f = 1.0 - 0.10 * math.cos(d / 14.0 * 1.5708) ** 2
            wall[y * W:(y + 1) * W] = [v * f for v in wall[y * W:(y + 1) * W]]
    t = norm_tint((1.0, 0.985, 0.965))
    R, G, B = [v * t[0] for v in wall], [v * t[1] for v in wall], [v * t[2] for v in wall]
    E = ([0.0] * n, [0.0] * n, [0.0] * n)
    warm = (1.0, 214 / 255.0, 140 / 255.0)
    litmap = {(0, 1): 0.95, (1, 0): 0.7, (1, 2): 0.85}     # (floor from top, bay) -> brightness
    ww, wh, fx, fy = 64, 112, 4, 5
    for fl, y0 in ((0, 72), (1, 328)):
        for bay in range(4):
            x0 = 32 + 128 * bay
            window_surround((R, G, B), W, x0, y0, ww, wh, 6, 0.97)
    for fl, y0 in ((0, 72), (1, 328)):
        for bay in range(4):
            x0 = 32 + 128 * bay
            lit = (warm, litmap[(fl, bay)]) if (fl, bay) in litmap else None
            paint_window((R, G, B), E, W, x0, y0, ww, wh, fx, fy, True, True, 2,
                         rng.uniform(0.145, 0.17), lit, rng.uniform(0.3, 0.6))
    save_png('facade_brick.png', W, H, R, G, B)
    save_png('facade_brick_emit.png', W, H, *E, dither=False)


# -------------------------------------------------------------------- glass
def tex_glass():
    rng = random.Random(7707)
    W = H = 512
    n = W * H
    M, SP = 64, 36.0                       # mullion pitch (1 m), half spandrel height (0.45 m)
    lows = zn(fbm(rng, W, H, 3, 3, 3))
    amp = [clamp(0.6 + 0.5 * z, 0.05, 1.4) for z in lows]
    hi = []
    for y in range(H):
        for x in range(W):
            s1 = (2.0 * (x + 0.5) / W + 2.0 * (y + 0.5) / H) % 1.0
            s2 = (3.0 * (x + 0.5) / W + 1.0 * (y + 0.5) / H) % 1.0
            hi.append(0.06 * math.exp(-((s1 - 0.5) / 0.09) ** 2) +
                      0.028 * math.exp(-((s2 - 0.5) / 0.05) ** 2))
    hi = [a * b for a, b in zip(hi, amp)]
    gt, st, mt = GLASS_T, norm_tint((0.985, 1.0, 1.02)), norm_tint((0.99, 1.0, 1.01))
    Lp = [[rng.uniform(0.200, 0.238) for _ in range(8)] for _ in range(2)]
    spv = [rng.uniform(-0.015, 0.015) for _ in range(8)]
    lit = {(0, 1): 0.9, (0, 4): 0.7, (0, 6): 1.0, (1, 0): 0.8, (1, 3): 0.65}   # 5 of 16 panels
    warm = (1.0, 225 / 255.0, 170 / 255.0)
    cm, gk, col = [], [], []
    for x in range(W):
        m = (x + 0.5) % M
        d = min(m, M - m)
        cm.append(clamp(2.65 - d))
        gk.append(1.0 - 0.28 * (1.0 - sstep(2.0, 4.5, d)))
        col.append(x // M)
    R, G, B = [0.0] * n, [0.0] * n, [0.0] * n
    ER, EG, EB = [0.0] * n, [0.0] * n, [0.0] * n
    for y in range(H):
        yy = y + 0.5
        ctr = min((0.0, 256.0, 512.0), key=lambda c: abs(yy - c))
        d0 = abs(yy - ctr)
        cs = clamp(SP + 0.6 - d0)
        gy = 1.0 - 0.28 * (1.0 - sstep(SP, SP + 3.0, d0))
        fl = 0 if yy < 256.0 else 1
        t = clamp((yy - (36.0 if fl == 0 else 292.0)) / 184.0)
        vg = 1.10 - 0.20 * t
        sp = 0.86 - 0.06 * clamp((yy - ctr) / SP, -1.0, 1.0)
        egrad = 0.65 + 0.35 * (1.0 - t)
        Lr = Lp[fl]
        for x in range(W):
            i = y * W + x
            c = col[x]
            gl = Lr[c] * vg * gk[x] * gy + hi[i] + lows[i] * 0.004
            r, g, b = gl * gt[0], gl * gt[1], gl * gt[2]
            if cs > 0.0:
                s = sp + spv[c] + lows[i] * 0.006
                r += (s * st[0] - r) * cs
                g += (s * st[1] - g) * cs
                b += (s * st[2] - b) * cs
            cx = cm[x]
            if cx > 0.0:
                r += (0.90 * mt[0] - r) * cx
                g += (0.90 * mt[1] - g) * cx
                b += (0.90 * mt[2] - b) * cx
            R[i], G[i], B[i] = r, g, b
            br = lit.get((fl, c))
            if br and cs < 1.0 and cx < 1.0:
                k = br * egrad * (1.0 - cs) * (1.0 - cx)
                ER[i], EG[i], EB[i] = warm[0] * k, warm[1] * k, warm[2] * k
    save_png('facade_glass.png', W, H, R, G, B)
    save_png('facade_glass_emit.png', W, H, ER, EG, EB, dither=False)


# --------------------------------------------------------------- industrial
def tex_industrial():
    rng = random.Random(8808)
    W = H = 512
    n = W * H
    NR = 80                                # ribs every 0.1 m
    rjit = [rng.uniform(-0.015, 0.015) for _ in range(NR)]
    rib = []
    for x in range(W):
        th = TAU * (x + 0.5) * NR / W
        rib.append(0.84 + 0.085 * math.sin(th) + 0.03 * math.sin(2 * th + 0.9) + rjit[int(x * NR / W)])
    streak = zn(fbm(rng, W, H, 64, 3, 2))
    streak2 = zn(vnoise(rng, W, H, 200, 2))
    low = zn(fbm(rng, W, H, 4, 4, 3))
    nz = lin(0.0, (streak, 0.016), (streak2, 0.01), (low, 0.01), (white(rng, n), 0.014))
    sheet = [rng.uniform(-0.03, 0.03) for _ in range(4)]
    g = []
    for y in range(H):
        yy = y + 0.5
        m = yy % 128.0
        d = min(m, 128.0 - m)
        seam = clamp(1.4 - d)
        lip = clamp(1.0 - abs(m - 3.0) / 1.5) * 0.045
        sh = 1.0 + sheet[int(y // 128) % 4] - 0.05 * clamp(1.0 - (m - 2.0) / 30.0) * (m > 2.0)
        nzr = nz[y * W:(y + 1) * W]
        g += [(rb * sh + nn + lip) * (1.0 - 0.38 * seam) for rb, nn in zip(rib, nzr)]
    for _ in range(16):                    # dirt / rust runs starting at the seams
        x0, w0 = rng.uniform(0, W), rng.uniform(2.0, 9.0)
        y0, ln = rng.choice((0, 128, 256, 384)) + 2, rng.uniform(50, 125)
        a = rng.uniform(0.03, 0.065)
        for k in range(int(ln)):
            f = 1.0 - a * (1.0 - k / ln) ** 1.3
            row = ((y0 + k) % H) * W
            for xx in range(int(x0 - w0 - 2), int(x0 + w0 + 2) + 1):
                e = clamp(1.2 - (abs(xx + 0.5 - x0) - w0 * 0.5) / 2.0)
                if e > 0.0:
                    g[row + xx % W] *= 1.0 - (1.0 - f) * e
    g = fit_mean(g, 0.83)
    t = norm_tint((0.99, 1.0, 1.01))
    R, G, B = [v * t[0] for v in g], [v * t[1] for v in g], [v * t[2] for v in g]
    E = ([0.0] * n, [0.0] * n, [0.0] * n)
    cold = (230 / 255.0, 235 / 255.0, 1.0)
    litmap = {1: 0.9, 4: 0.75}
    ww, wh, y0 = 58, 40, 104
    for i in range(6):
        x0 = int(round(i * W / 6 + W / 12 - ww / 2))
        window_surround((R, G, B), W, x0, y0, ww, wh, 3, 0.95)
    for i in range(6):
        x0 = int(round(i * W / 6 + W / 12 - ww / 2))
        lit = (cold, litmap[i]) if i in litmap else None
        paint_window((R, G, B), E, W, x0, y0, ww, wh, 3, 3, True, False, 2,
                     rng.uniform(0.14, 0.17), lit, rng.uniform(0.3, 0.6))
    save_png('facade_industrial.png', W, H, R, G, B)
    save_png('facade_industrial_emit.png', W, H, *E, dither=False)


def main():
    t_all = time.time()
    every = (tex_asphalt, tex_sidewalk, tex_ground, tex_water, tex_roof, tex_brick, tex_glass, tex_industrial,
             tex_lawn, tex_house)
    only = sys.argv[1:]                    # e.g. `make_textures.py sidewalk lawn house`: just those
    for fn in [f for f in every if not only or f.__name__[4:] in only]:
        t0 = time.time()
        fn()
        print('%-14s %.1fs' % (fn.__name__[4:], time.time() - t0))
    print('total %.1fs -> %s' % (time.time() - t_all, OUT))


if __name__ == '__main__':
    main()
