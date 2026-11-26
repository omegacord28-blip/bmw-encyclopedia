#!/usr/bin/env python3
"""Підбирає фото з Wikimedia Commons і ЗАПИСУЄ прямі посилання в JSON-файли моделей.

Навіщо: за замовчуванням застосунок сам шукає фото через Commons API під час першого
перегляду моделі (і кешує результат). Цей скрипт — необов'язковий: він «запікає» знайдені фото
(поле "img": прямий URL, автор, ліцензія, сторінка файлу) у assets/models/*.json, щоб застосунок
не залежав від пошуку. Запускайте на комп'ютері з доступом в інтернет.

Використання:
    python3 tools/resolve_commons.py                 # усі моделі без "img"
    python3 tools/resolve_commons.py --only bmw-e30  # одна модель
    python3 tools/resolve_commons.py --force         # перезаписати наявні "img"
    python3 tools/resolve_commons.py --report        # лише звіт: що знайдено, нічого не записувати

Алгоритм збігається з app/.../GalleryRepository.kt:
 1) файли з категорій Commons (поле "cat"), 2) пошук по кожному ракурсу
    (front / rear / side / interior) у категорії та за назвою ("q"),
 3) відфільтровуються двигуни, колеса, логотипи тощо, беруться лише JPG/PNG ширше за 640 px.
"""
import argparse
import glob
import html
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

ROOT = os.path.join(os.path.dirname(__file__), "..", "app", "src", "main", "assets", "models")
API = "https://commons.wikimedia.org/w/api.php"
UA = "BMWEncyclopediaTools/1.0 (educational data preparation script)"

LABEL = {"front": "Спереду", "rear": "Ззаду", "side": "Збоку", "interior": "Салон"}
INTERIOR = re.compile(r"\b(interior|interieur|innenraum|innenansicht|cockpit|dashboard|cabin|inside|seats?|innen)\b")
FRONT = re.compile(r"\b(front|vorne|vorderansicht|frontansicht)\b")
REAR = re.compile(r"\b(rear|back|heck|hinten|heckansicht)\b")
SIDE = re.compile(r"\b(side|profile|seite|seitenansicht|seitlich)\b")
BAD = re.compile(
    r"\b(engine|motor|wheels?|rims?|logo|emblem|badge|key|map|drawing|diagram|blueprint|brochure|poster|"
    r"advert\w*|tyres?|tires?|crash|wreck|accident|taillights?|headlights?|detail|undercarriage|chassis|exhaust)\b"
)


def is_bad(title):
    t = title.lower()
    return not INTERIOR.search(t) and bool(BAD.search(t))


def angle_of(title):
    t = title.lower()
    if INTERIOR.search(t):
        return "interior"
    hits = []
    for name, rx in (("front", FRONT), ("rear", REAR), ("side", SIDE)):
        m = rx.search(t)
        if m:
            hits.append((m.start(), name))
    return min(hits)[1] if hits else None


def api(**params):
    base = {
        "format": "json", "formatversion": "2", "action": "query", "prop": "imageinfo",
        "iiprop": "url|mime|size|extmetadata", "iiurlwidth": "1280",
        "iiextmetadatafilter": "Artist|LicenseShortName",
    }
    base.update(params)
    url = API + "?" + urllib.parse.urlencode(base)
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.load(r)
    except Exception as ex:  # noqa: BLE001
        print("   ! помилка запиту:", ex, file=sys.stderr)
        return None
    finally:
        time.sleep(0.4)  # ввічливо до серверів Wikimedia


def clean(s):
    s = re.sub(r"<[^>]*>", "", s or "")
    return re.sub(r"\s+", " ", html.unescape(s)).strip()


def parse(resp):
    pages = ((resp or {}).get("query") or {}).get("pages") or []
    out = []
    for i, p in enumerate(pages):
        info = (p.get("imageinfo") or [None])[0]
        if not info or info.get("mime") not in ("image/jpeg", "image/png"):
            continue
        w, h = info.get("width", 0), info.get("height", 0)
        if w < 640:
            continue
        meta = info.get("extmetadata") or {}
        out.append({
            "idx": p.get("index", i),
            "title": p.get("title", "").removeprefix("File:"),
            "url": info.get("thumburl") or info.get("url"),
            "w": w, "h": h,
            "author": clean((meta.get("Artist") or {}).get("value"))[:70] or "невідомий автор",
            "lic": clean((meta.get("LicenseShortName") or {}).get("value")) or "вільна ліцензія",
            "page": info.get("descriptionurl", ""),
        })
    return sorted(out, key=lambda c: c["idx"])


def best(cands, used):
    pool = [c for c in cands if c["title"] not in used]
    pool.sort(key=lambda c: (-(c["w"] >= c["h"]), -c["w"]))
    return pool[0] if pool else None


def resolve(model):
    cats = model.get("cat") or [f"BMW {model['code']}"]
    q = model.get("q") or f"BMW {model['code']}"
    tokens = [t.lower() for t in (model.get("match") or [model["code"]])]
    pool = {}
    for c in cats:
        for cand in parse(api(generator="categorymembers", gcmtitle=f"Category:{c}", gcmtype="file", gcmlimit="50")):
            pool.setdefault(cand["title"], cand)
    used, chosen = set(), {}
    for a in ("front", "rear", "side", "interior"):
        pick = best([c for c in pool.values() if angle_of(c["title"]) == a], used)
        if pick:
            chosen[a] = pick
            used.add(pick["title"])
    for a in ("front", "rear", "side", "interior"):
        if a in chosen:
            continue
        deep = [c for c in parse(api(generator="search", gsrnamespace="6", gsrlimit="15",
                                     gsrsearch=f'deepcategory:"{cats[0]}" {a} filetype:bitmap'))
                if not is_bad(c["title"]) and angle_of(c["title"]) == a]
        pick = best(deep, used)
        if not pick:
            text = [c for c in parse(api(generator="search", gsrnamespace="6", gsrlimit="15",
                                         gsrsearch=f"{q} {a} filetype:bitmap"))
                    if not is_bad(c["title"]) and angle_of(c["title"]) == a
                    and any(t in c["title"].lower() for t in tokens)]
            pick = best(text, used)
        if pick:
            chosen[a] = pick
            used.add(pick["title"])
    photos = []
    for a in ("front", "rear", "side", "interior"):
        c = chosen.get(a)
        if c:
            photos.append({"a": a, "u": c["url"], "t": c["title"], "au": c["author"], "lic": c["lic"], "p": c["page"]})
    extras = [c for c in pool.values() if c["title"] not in used and not is_bad(c["title"]) and c["w"] >= c["h"]]
    extras.sort(key=lambda c: -c["w"])
    for c in extras[: (4 if len(photos) < 4 else 3)]:
        photos.append({"a": angle_of(c["title"]) or "other", "u": c["url"], "t": c["title"],
                       "au": c["author"], "lic": c["lic"], "p": c["page"]})
    return photos


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--report", action="store_true")
    args = ap.parse_args()

    for f in sorted(glob.glob(os.path.join(ROOT, "*.json"))):
        with open(f, encoding="utf-8") as fh:
            data = json.load(fh)
        changed = False
        for m in data:
            if args.only and m["id"] != args.only:
                continue
            if m.get("img") and not args.force:
                continue
            print(f"→ {m['id']} ({m['name']})")
            photos = resolve(m)
            have = {p["a"] for p in photos}
            missing = [LABEL[a] for a in ("front", "rear", "side", "interior") if a not in have]
            print(f"   знайдено {len(photos)} фото; немає ракурсів: {', '.join(missing) or '—'}")
            if photos and not args.report:
                m["img"] = photos
                changed = True
        if changed:
            with open(f, "w", encoding="utf-8") as fh:
                json.dump(data, fh, ensure_ascii=False, indent=2)
                fh.write("\n")
            print(f"   записано {os.path.basename(f)}")


if __name__ == "__main__":
    main()
