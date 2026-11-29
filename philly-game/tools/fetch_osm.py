#!/usr/bin/env python3
"""Download OpenStreetMap data for a bounding box from the Overpass API.

Usage:
    python tools/fetch_osm.py --bbox 40.040,-75.070,40.060,-75.040 --out raw/osm.json

--bbox is  south,west,north,east  (decimal degrees, the Overpass order).

Only OpenStreetMap data is used (ODbL, (c) OpenStreetMap contributors).
Please be polite to the public Overpass servers: keep boxes small, cache the result.
"""
import argparse
import json
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

ENDPOINTS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
]
USER_AGENT = "osm-city-game/0.1 (hobby project; offline map converter)"

AMENITIES = ("fuel|restaurant|fast_food|cafe|bank|pharmacy|school|hospital|clinic|"
             "police|fire_station|place_of_worship")


def parse_bbox(text):
    try:
        s, w, n, e = (float(v) for v in text.split(","))
    except ValueError:
        raise argparse.ArgumentTypeError("bbox must be 'south,west,north,east'")
    if not (-90 <= s < n <= 90 and -180 <= w < e <= 180):
        raise argparse.ArgumentTypeError("bbox out of range or south>=north / west>=east")
    return s, w, n, e


def build_query(bbox, timeout, fmt="json"):
    s, w, n, e = bbox
    b = f"({s},{w},{n},{e})"
    # `out geom` returns node coordinates inline for ways/relations, plus the node-id list.
    return f"""[out:{fmt}][timeout:{timeout}];
(
  way["building"]{b};
  relation["building"]["type"="multipolygon"]{b};
  way["highway"]{b};
  node["highway"~"^(traffic_signals|stop|crossing)$"]{b};
  way["landuse"]{b};
  way["leisure"~"^(park|garden|playground|pitch|nature_reserve|golf_course)$"]{b};
  way["natural"~"^(water|wood|scrub|grassland)$"]{b};
  relation["natural"="water"]["type"="multipolygon"]{b};
  way["waterway"="riverbank"]{b};
  nwr["amenity"~"^({AMENITIES})$"]{b};
  nwr["shop"]{b};
  way["railway"~"^(rail|light_rail|tram|subway|narrow_gauge)$"]{b};
);
out geom qt;
"""


def fetch(query, retries=3):
    body = urllib.parse.urlencode({"data": query}).encode()
    last = None
    for attempt in range(retries):
        for url in ENDPOINTS:
            req = urllib.request.Request(url, data=body, headers={"User-Agent": USER_AGENT})
            try:
                print(f"POST {url} (attempt {attempt + 1})", file=sys.stderr)
                with urllib.request.urlopen(req, timeout=300) as resp:
                    return json.load(resp)
            except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
                last = exc
                print(f"  failed: {exc}", file=sys.stderr)
        time.sleep(5 * (attempt + 1))
    raise SystemExit(f"Overpass request failed: {last}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--bbox", type=parse_bbox, default="40.040,-75.070,40.060,-75.040",
                    help="south,west,north,east (default: ~2x2 km in Northeast Philadelphia)")
    ap.add_argument("--out", default="raw/osm.json")
    ap.add_argument("--timeout", type=int, default=180, help="server-side query timeout, s")
    ap.add_argument("--dry-run", action="store_true", help="print the Overpass query and exit")
    ap.add_argument("--print-urls", type=int, metavar="N",
                    help="split the box into N strips (south to north) and print one download URL each "
                         "(XML, for a browser); merge the files with tools/merge_osm.py")
    ap.add_argument("--endpoint", type=int, default=0, help="index into ENDPOINTS for --print-urls")
    args = ap.parse_args()
    bbox = parse_bbox(args.bbox) if isinstance(args.bbox, str) else args.bbox

    query = build_query(bbox, args.timeout)
    if args.dry_run:
        print(query)
        return
    if args.print_urls:
        s, w, n, e = bbox
        for i in range(args.print_urls):
            lo = round(s + (n - s) * i / args.print_urls, 5)
            hi = round(s + (n - s) * (i + 1) / args.print_urls, 5)
            q = " ".join(build_query((lo, w, hi, e), args.timeout, "xml").split())
            print(ENDPOINTS[args.endpoint] + "?" + urllib.parse.urlencode({"data": q}, quote_via=urllib.parse.quote))
        return
    data = fetch(query)
    data["_bbox"] = list(bbox)  # convert.py uses it as the projection centre
    import os
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False)
    print(f"saved {len(data.get('elements', []))} elements -> {args.out}", file=sys.stderr)


if __name__ == "__main__":
    main()
