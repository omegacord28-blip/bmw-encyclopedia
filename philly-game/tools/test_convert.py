import json
import math
import os
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import convert  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))


class TestTags(unittest.TestCase):
    def test_parse_length(self):
        self.assertEqual(convert.parse_length("12"), 12)
        self.assertEqual(convert.parse_length("12 m"), 12)
        self.assertAlmostEqual(convert.parse_length("40 ft"), 12.192)
        self.assertIsNone(convert.parse_length("tall"))

    def test_height_priority(self):
        self.assertEqual(convert.building_params({"height": "20", "building:levels": "3"})["h"], 20)
        self.assertAlmostEqual(convert.building_params({"building:levels": "3"})["h"], 9.6)
        self.assertEqual(convert.building_params({})["h"], 7.0)

    def test_roof_height_subtracted_from_height_tag(self):
        p = convert.building_params({"height": "10", "roof:shape": "gabled", "roof:height": "3"})
        self.assertEqual((p["h"], p["rh"], p["r"]), (7, 3, "g"))

    def test_road_width(self):
        self.assertEqual(convert.road_params({"highway": "primary", "lanes": "6"})["w"], 21.0)
        self.assertEqual(convert.road_params({"highway": "residential"})["w"], 7.0)
        self.assertEqual(convert.road_params({"highway": "motorway"})["o"], 1)


class TestPipeline(unittest.TestCase):
    def test_sample_roundtrip(self):
        with tempfile.TemporaryDirectory() as td:
            raw = os.path.join(td, "s.json")
            out = os.path.join(td, "world")
            subprocess.check_call([sys.executable, "-I", os.path.join(HERE, "make_sample.py"), "--out", raw],
                                  stdout=subprocess.DEVNULL)
            subprocess.check_call([sys.executable, "-I", os.path.join(HERE, "convert.py"), raw, "--out", out],
                                  stderr=subprocess.DEVNULL)
            meta = json.load(open(os.path.join(out, "meta.osmc")))
            self.assertTrue(meta["synthetic"])
            self.assertIn("OpenStreetMap contributors", meta["attribution"])
            self.assertGreater(meta["stats"]["buildings"], 1000)
            self.assertGreater(meta["stats"]["signals"], 5)
            for cx, cz, _ in meta["chunks"]:
                c = json.load(open(os.path.join(out, "chunks", f"c_{cx}_{cz}.osmc")))
                for b in c["b"]:  # buildings are assigned to the chunk of their centroid
                    cen = convert.centroid([tuple(p) for p in b["p"]])
                    self.assertEqual(convert.chunk_of(*cen), (cx, cz))
                for r in c["r"]:
                    self.assertGreaterEqual(len(r["p"]), 2)
                    self.assertTrue(all(0 <= j < len(r["p"]) for j in r.get("j", [])))
            g = json.load(open(os.path.join(out, "graph.osmc")))
            pos = {n[0]: (n[1], n[2]) for n in g["nodes"]}
            self.assertGreater(len(g["edges"]), 50)
            for e in g["edges"]:  # edges start/end exactly on their nodes
                self.assertEqual(tuple(e["p"][0]), pos[e["a"]])
                self.assertEqual(tuple(e["p"][-1]), pos[e["b"]])
            self.assertGreater(sum(1 for n in g["nodes"] if n[3] >= 0), 5)   # signalised nodes
            self.assertGreater(sum(1 for n in g["nodes"] if n[4] == 1), 5)   # stop signs
            streets = json.load(open(os.path.join(out, "streets.osmc")))
            self.assertTrue(any(s["n"] == "Sample Boulevard" for s in streets))


def _to_overpass_xml(elements):
    """Overpass-style XML (as `out geom;` writes it) for the elements of a JSON download."""
    from xml.sax.saxutils import quoteattr
    fake = [-1]

    def nds(geom, refs):
        out = []
        for i, g in enumerate(geom):
            if refs:
                ref = refs[i]
            else:
                fake[0] -= 1
                ref = fake[0]
            out.append(f'<nd ref="{ref}" lat="{g["lat"]}" lon="{g["lon"]}"/>')
        return "".join(out)

    def tags(el):
        return "".join(f"<tag k={quoteattr(k)} v={quoteattr(str(v))}/>" for k, v in el.get("tags", {}).items())

    parts = ['<?xml version="1.0" encoding="UTF-8"?><osm version="0.6">']
    for el in elements:
        if el["type"] == "node":
            parts.append(f'<node id="{el["id"]}" lat="{el["lat"]}" lon="{el["lon"]}">{tags(el)}</node>')
        elif el["type"] == "way":
            parts.append(f'<way id="{el["id"]}">{nds(el["geometry"], el.get("nodes"))}{tags(el)}</way>')
        else:
            mem = "".join(f'<member type="{m["type"]}" ref="{m["ref"]}" role="{m["role"]}">'
                          f'{nds(m.get("geometry", []), None)}</member>' for m in el["members"])
            parts.append(f'<relation id="{el["id"]}">{mem}{tags(el)}</relation>')
    parts.append("</osm>")
    return "".join(parts)


class TestMerge(unittest.TestCase):
    def test_xml_tiles_convert_like_the_json(self):
        import merge_osm
        with tempfile.TemporaryDirectory() as td:
            raw = os.path.join(td, "s.json")
            subprocess.check_call([sys.executable, "-I", os.path.join(HERE, "make_sample.py"), "--out", raw],
                                  stdout=subprocess.DEVNULL)
            data = json.load(open(raw))
            els = data["elements"]
            half = len(els) // 2
            tiles = []
            for i, part in enumerate([els[: half + 40], els[half - 40:]]):   # overlapping tiles
                path = os.path.join(td, f"tile{i}")
                with open(path, "w", encoding="utf-8") as f:
                    f.write(_to_overpass_xml(part))
                tiles.append(path)
            merged, _ = merge_osm.merge(tiles)
            self.assertEqual(len(merged), len(els))
            ref_meta = convert.convert(data)[0]
            new_meta = convert.convert({"_bbox": data["_bbox"], "elements": merged})[0]
            self.assertEqual(ref_meta["stats"], new_meta["stats"])
            self.assertEqual(ref_meta["chunks"], new_meta["chunks"])


if __name__ == "__main__":
    unittest.main()
