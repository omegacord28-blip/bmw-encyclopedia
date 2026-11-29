"""Adds the touch-button icons to the UI atlas (font.png / font.txt).

Re-running replaces the icon row, so the script is idempotent.
Usage: python3 tools/add_hud_icons.py android/src/main/assets
"""
import math, sys
from PIL import Image, ImageDraw, ImageFilter

BASE_H = 780            # height of the glyph atlas without this row
S = 128                 # icon cell size
K = 4                   # supersampling


def canvas():
    return Image.new("L", (S * K, S * K), 0)


def finish(mask, blur=0):
    m = mask.resize((S, S), Image.LANCZOS)
    if blur:
        m = m.filter(ImageFilter.GaussianBlur(blur))
    img = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    img.putalpha(m)
    return img


def disc():
    m = canvas(); d = ImageDraw.Draw(m)
    p = 2 * K
    d.ellipse([p, p, S * K - p, S * K - p], fill=255)
    return finish(m)


def ring():
    m = canvas(); d = ImageDraw.Draw(m)
    p = 2 * K; w = 6 * K
    d.ellipse([p, p, S * K - p, S * K - p], fill=255)
    d.ellipse([p + w, p + w, S * K - p - w, S * K - p - w], fill=0)
    return finish(m)


def gloss():
    # soft highlight on the upper part of a sphere
    img = Image.new("L", (S, S), 0)
    px = img.load()
    for y in range(S):
        for x in range(S):
            dx = (x + 0.5 - S / 2) / (S / 2); dy = (y + 0.5 - S / 2) / (S / 2)
            r = math.hypot(dx, dy)
            if r > 0.94:
                continue
            hy = (dy + 0.42) / 0.5            # ellipse centred high
            h = math.hypot(dx / 0.75, hy)
            a = max(0.0, 1.0 - h) ** 1.4
            # brighter towards the top edge
            px[x, y] = int(255 * min(1.0, a * (0.6 + 0.4 * max(0.0, -dy))))
    out = Image.new("RGBA", (S, S), (255, 255, 255, 0)); out.putalpha(img)
    return out


def shade():
    m = canvas(); d = ImageDraw.Draw(m)
    p = 14 * K
    d.ellipse([p, p, S * K - p, S * K - p], fill=255)
    return finish(m, blur=5)


def chevrons(up=True):
    m = canvas(); d = ImageDraw.Draw(m)
    c = S * K / 2
    w = 34 * K; t = 13 * K
    for off in (-17 * K, 17 * K):
        cy = c + off
        s = 1 if up else -1
        pts = [(c - w, cy - s * w * 0.55 + s * 0), (c, cy - s * w * 0.55 - s * w * 0.75 + s * 0)]
        # build a thick chevron as polygon
        tip = (c, cy + s * (-w * 0.5))
        l = (c - w, cy + s * (w * 0.5))
        r = (c + w, cy + s * (w * 0.5))
        poly = [l, tip, r, (r[0], r[1] + s * t), tip[0:1] + (tip[1] + s * t * 1.45,), (l[0], l[1] + s * t)]
        d.polygon(poly, fill=255)
    return finish(m)


def flame():
    m = canvas(); d = ImageDraw.Draw(m)
    c = S * K / 2
    def blob(scale, dy, fill):
        pts = []
        for i in range(120):
            t = i / 120 * 2 * math.pi
            # teardrop: pointy top
            x = math.sin(t) * (1 - 0.0) * scale * (0.55 + 0.45 * math.cos(t) * 0.0)
            y = -math.cos(t) * scale * 1.25
            width = (1 - math.cos(t)) * 0.5   # 0 at top, 1 at bottom
            x = math.sin(t) * scale * (0.08 + 0.92 * width ** 0.7)
            y = -math.cos(t) * scale * 1.15 + scale * 0.1
            # flicker on the sides
            x += math.sin(t * 3) * scale * 0.06
            pts.append((c + x, c + y + dy))
        d.polygon(pts, fill=fill)
    blob(42 * K, 0, 255)
    blob(21 * K, 22 * K, 0)
    return finish(m)


def circ_arrow(sx=1.0, sy=1.0):
    m = canvas(); d = ImageDraw.Draw(m)
    c = S * K / 2
    R = 36 * K; t = 11 * K
    a0, a1 = math.radians(-60), math.radians(235)
    pts_o, pts_i = [], []
    n = 90
    for i in range(n + 1):
        a = a0 + (a1 - a0) * i / n
        pts_o.append((c + math.cos(a) * (R + t / 2) * sx, c + math.sin(a) * (R + t / 2) * sy))
        pts_i.append((c + math.cos(a) * (R - t / 2) * sx, c + math.sin(a) * (R - t / 2) * sy))
    d.polygon(pts_o + pts_i[::-1], fill=255)
    # arrow head at a1 pointing along the tangent
    a = a1
    px, py = c + math.cos(a) * R * sx, c + math.sin(a) * R * sy
    tx, ty = -math.sin(a) * sx, math.cos(a) * sy
    l = math.hypot(tx, ty); tx /= l; ty /= l
    nx, ny = -ty, tx
    hl = 24 * K * min(1.0, sy + 0.3); hw = 20 * K * min(1.0, sy + 0.3)
    d.polygon([(px + tx * hl, py + ty * hl), (px + nx * hw, py + ny * hw), (px - nx * hw, py - ny * hw)], fill=255)
    return finish(m)


def main(assets):
    atlas = Image.open(f"{assets}/font.png").convert("RGBA")
    W = atlas.width
    icons = [("btn", disc()), ("ring", ring()), ("gloss", gloss()), ("shade", shade()),
             ("gas", chevrons(True)), ("brake", chevrons(False)), ("turbo", flame()),
             ("flip", circ_arrow(1.0, 1.0)), ("roll", circ_arrow(1.0, 0.45))]
    out = Image.new("RGBA", (W, BASE_H + S + 8), (0, 0, 0, 0))
    out.paste(atlas.crop((0, 0, W, BASE_H)), (0, 0))
    lines = [l for l in open(f"{assets}/font.txt", encoding="utf-8").read().splitlines()
             if not (l.startswith("i ") and l.split()[1] in dict(icons))]
    x = 4
    for name, img in icons:
        out.paste(img, (x, BASE_H + 4))
        lines.append(f"i {name} {x} {BASE_H + 4} {S} {S}")
        x += S + 4
    out.save(f"{assets}/font.png")
    open(f"{assets}/font.txt", "w", encoding="utf-8").write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "android/src/main/assets")
