#!/usr/bin/env python3
"""Перевіряє структуру JSON-даних у app/src/main/assets/models та виводить статистику.

Запуск:  python3 tools/validate_data.py
"""
import glob
import json
import os
import sys

ROOT = os.path.join(os.path.dirname(__file__), "..", "app", "src", "main", "assets", "models")

ERAS = [
    ("1929–1945", 0, 1945),
    ("1950–1960-ті", 1946, 1969),
    ("1970-ті", 1970, 1979),
    ("1980-ті", 1980, 1989),
    ("1990-ті", 1990, 1999),
    ("2000-ні", 2000, 2009),
    ("2010-ні", 2010, 2019),
    ("2020-ні", 2020, 2099),
]

REQUIRED = ["id", "name", "series", "code", "from", "body", "hist", "int"]
ENGINE_KEYS = {"n", "cc", "cyl", "lay", "hp", "nm", "fuel", "y", "note"}
MODEL_KEYS = {"id", "name", "series", "code", "from", "to", "body", "hist", "int", "facts", "eng",
              "tr", "acc", "top", "isM", "m", "cat", "q", "match", "img"}
MV_KEYS = {"name", "years", "desc", "eng", "tr", "acc", "top", "facts"}

errors = []
warnings = []


def err(msg):
    errors.append(msg)


def check_engine(where, e):
    if not isinstance(e, dict):
        err(f"{where}: двигун не є об'єктом")
        return
    extra = set(e) - ENGINE_KEYS
    if extra:
        err(f"{where}: невідомі ключі двигуна {extra}")
    if "n" not in e or "hp" not in e:
        err(f"{where}: потрібні поля n та hp ({e})")
        return
    if not isinstance(e["hp"], int) or not (1 <= e["hp"] <= 1200):
        err(f"{where}/{e['n']}: підозріла потужність {e['hp']}")
    cc = e.get("cc")
    if cc is not None and not (200 <= cc <= 7000):
        err(f"{where}/{e['n']}: підозрілий об'єм {cc}")
    cyl = e.get("cyl")
    if cyl is not None and cyl not in (1, 2, 3, 4, 5, 6, 8, 10, 12):
        err(f"{where}/{e['n']}: підозріла кількість циліндрів {cyl}")
    nm = e.get("nm")
    if nm is not None and not (10 <= nm <= 1500):
        err(f"{where}/{e['n']}: підозрілий момент {nm}")
    if cc is None and cyl is None and e.get("fuel") not in ("електро",):
        warnings.append(f"{where}/{e['n']}: немає об'єму/циліндрів, але паливо не «електро»")


def main():
    files = sorted(glob.glob(os.path.join(ROOT, "*.json")))
    if not files:
        print("Немає JSON-файлів у", ROOT)
        return 1
    ids = set()
    per_era = {name: [] for name, _, _ in ERAS}
    total_engines = 0
    total_m = 0
    for f in files:
        with open(f, encoding="utf-8") as fh:
            data = json.load(fh)
        for m in data:
            mid = m.get("id", "?")
            where = f"{os.path.basename(f)}:{mid}"
            for k in REQUIRED:
                if k not in m or m[k] in (None, ""):
                    err(f"{where}: немає поля {k}")
            extra = set(m) - MODEL_KEYS
            if extra:
                err(f"{where}: невідомі ключі {extra}")
            if mid in ids:
                err(f"{where}: дублікат id")
            ids.add(mid)
            y0, y1 = m.get("from", 0), m.get("to")
            if y1 is not None and y1 < y0:
                err(f"{where}: to < from")
            if not (1929 <= y0 <= 2030):
                err(f"{where}: дивний рік {y0}")
            for name, lo, hi in ERAS:
                if lo <= y0 <= hi:
                    per_era[name].append(m["name"])
            if not m.get("eng"):
                err(f"{where}: немає двигунів")
            for e in m.get("eng", []):
                check_engine(where, e)
                total_engines += 1
            if not m.get("tr"):
                err(f"{where}: немає коробок передач")
            if not m.get("facts"):
                warnings.append(f"{where}: немає цікавих фактів")
            if m.get("isM"):
                total_m += 1
            for v in m.get("m", []):
                extra = set(v) - MV_KEYS
                if extra:
                    err(f"{where}/{v.get('name')}: невідомі ключі {extra}")
                if not v.get("eng"):
                    err(f"{where}/{v.get('name')}: M-версія без двигунів")
                for e in v.get("eng", []):
                    check_engine(where + "/" + v.get("name", "M"), e)
                    total_engines += 1
                total_m += 1
    print(f"Файлів: {len(files)}; моделей: {len(ids)}; двигунів: {total_engines}; M-позицій: {total_m}\n")
    for name, _, _ in ERAS:
        print(f"{name:14} {len(per_era[name]):3} моделей")
    if warnings:
        print(f"\nПопередження ({len(warnings)}):")
        for w in warnings[:40]:
            print("  -", w)
    if errors:
        print(f"\nПОМИЛКИ ({len(errors)}):")
        for e in errors:
            print("  -", e)
        return 1
    print("\nOK: дані валідні.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
