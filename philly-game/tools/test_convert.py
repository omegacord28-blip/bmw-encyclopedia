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


class FlatField:
    """A fake terrain: height = 0.01 * x (a steady 1 % grade towards +x), with a 12 m deep valley at 40 < x < 60."""
    def height(self, x, z):
        return 0.01 * x - (12.0 if 40 < x < 60 else 0.0)


class TestTerrain(unittest.TestCase):
    def way(self, wid, pts, ids, br=1, tunnel=False):
        return {"id": wid, "name": "", "pts": pts, "ids": ids, "tunnel": tunnel,
                "prm": {"hw": "primary", "w": 10.0, "l": 2, "o": 0, "sw": 1, "sd": 3, "br": br}}

    def test_bridge_made_of_two_ways_has_one_straight_deck(self):
        # one bridge across the valley, split into two OSM ways at a junction node (id 2) in the middle
        a = self.way(1, [(30.0, 0.0), (50.0, 0.0)], [1, 2])
        b = self.way(2, [(50.0, 0.0), (70.0, 0.0)], [2, 3])
        ground = self.way(3, [(0.0, 0.0), (30.0, 0.0)], [0, 1], br=0)
        ground2 = self.way(4, [(70.0, 0.0), (100.0, 0.0)], [3, 4], br=0)
        import collections
        convert.structure_heights([ground, a, b, ground2], FlatField(), collections.Counter())
        # the abutments are at ground height (0.30 and 0.70), the joint is on the straight line between them
        self.assertAlmostEqual(a["z"][0], 0.30, places=2)
        self.assertAlmostEqual(b["z"][-1], 0.70, places=2)
        self.assertAlmostEqual(a["z"][1], 0.50, places=2)       # NOT the 12 m deeper valley floor
        self.assertAlmostEqual(b["z"][0], 0.50, places=2)
        self.assertEqual(a["st"], 1)
        self.assertEqual((a["prm"]["sd"], a["prm"]["sw"]), (0, 0))     # structures get no sidewalks
        self.assertNotIn("z", ground)

    def test_tunnel_floor_uses_the_ground_outside_the_portals(self):
        import collections
        # the OSM end nodes sit on a 5 m embankment; the road outside is at 0.30 / 0.60
        class Embankment:
            def height(self, x, z):
                return 5.0 if 31 < x < 59 else 0.01 * x
        t = self.way(7, [(30.0, 0.0), (60.0, 0.0)], [5, 6], br=0, tunnel=True)
        feats = convert.structure_heights([t], Embankment(), collections.Counter())
        self.assertEqual(len(feats), 1)
        self.assertLess(t["z"][0], 0.4)
        self.assertLess(t["z"][-1], 0.7)
        self.assertGreaterEqual(feats[0]["top"][0], t["z"][0] + 6.4)     # slab with clearance

    def test_lattice_carves_a_polygon_and_a_corridor(self):
        import tempfile, os, struct, array
        import terrain_field as tf
        with tempfile.TemporaryDirectory() as d:
            info = {"chunk_size": 250.0, "cell": 250.0 / 64, "bounds": [0, 0, 0, 0], "min": 10, "max": 10}
            with open(os.path.join(d, "index.json"), "w") as f:
                json.dump(info, f)
            tile = array.array("h", [1000] * (65 * 65))
            with open(os.path.join(d, "t_0_0.ter"), "wb") as f:
                f.write(b"TRN1" + struct.pack("<Hh", 65, 0) + tile.tobytes())
            lat = tf.Lattice(d)
            lat.carve_polygon([(40, 40), (120, 40), (120, 120), (40, 120)], 8.0)       # a pond bed at 8 m
            lat.carve_corridor([(150.0, 200.0), (200.0, 200.0)], [6.0, 6.0], 5.0)       # a tunnel cut at 6 m
            out = os.path.join(d, "out")
            lat.write(out, {})
            back = tf.TerrainField.load(out)
            self.assertAlmostEqual(back.height(80, 80), 8.0, places=2)
            self.assertAlmostEqual(back.height(10, 10), 10.0, places=2)               # untouched
            self.assertAlmostEqual(back.height(175, 200), 6.0, places=2)

    def test_road_corridor_is_levelled_and_blends_into_the_hill(self):
        import tempfile, os, struct, array
        import terrain_field as tf
        with tempfile.TemporaryDirectory() as d:
            info = {"chunk_size": 250.0, "cell": 250.0 / 64, "bounds": [0, 0, 0, 0], "min": 0, "max": 40}
            with open(os.path.join(d, "index.json"), "w") as f:
                json.dump(info, f)
            cell = 250.0 / 64
            # a hillside: the ground rises 0.3 m per metre towards +z
            tile = array.array("h", [int(round((j * cell * 0.3) * 100)) for j in range(65) for i in range(65)])
            with open(os.path.join(d, "t_0_0.ter"), "wb") as f:
                f.write(b"TRN1" + struct.pack("<Hh", 65, 0) + tile.tobytes())
            lat = tf.Lattice(d)
            natural = lat.height_at(125.0, 100.0)
            n = lat.carve_roads([{"p": [(20.0, 100.0), (230.0, 100.0)], "flat": 9.0, "blend": 5.0, "w": 7.0}])
            self.assertGreater(n, 100)
            out = os.path.join(d, "out")
            lat.write(out, {})
            back = tf.TerrainField.load(out)
            centre = back.height(125.0, 100.0)
            self.assertAlmostEqual(centre, natural, delta=0.35)                         # the road keeps its level
            for off in (-5.0, -3.5, 3.5, 5.0):                                           # level across the carriageway + pavements
                self.assertAlmostEqual(back.height(125.0, 100.0 + off), centre, delta=0.12)
            self.assertAlmostEqual(back.height(125.0, 100.0 + 40.0), natural + 12.0, delta=0.2)   # far away: untouched

    def test_overpass_road_does_not_drag_the_road_below(self):
        import tempfile, os, struct, array
        import terrain_field as tf
        with tempfile.TemporaryDirectory() as d:
            info = {"chunk_size": 250.0, "cell": 250.0 / 64, "bounds": [0, 0, 0, 0], "min": 0, "max": 40}
            with open(os.path.join(d, "index.json"), "w") as f:
                json.dump(info, f)
            tile = array.array("h", [1000] * (65 * 65))                                 # flat at 10 m
            with open(os.path.join(d, "t_0_0.ter"), "wb") as f:
                f.write(b"TRN1" + struct.pack("<Hh", 65, 0) + tile.tobytes())
            lat = tf.Lattice(d)
            # a wide road on an embankment at 10 m is simulated by raising a strip of ground first (embankment road)
            for j in range(0, 65):
                for i in range(30, 36):
                    lat.g[j * lat.gw + i] = 1600                                         # 16 m
            lat.carve_roads([{"p": [(0.0, 125.0), (250.0, 125.0)], "flat": 8.0, "blend": 5.0, "w": 7.0},        # runs along z=125 at its own height
                             {"p": [(117.0, 0.0), (117.0, 250.0)], "flat": 8.0, "blend": 5.0, "w": 7.0}])
            out = os.path.join(d, "out")
            lat.write(out, {})
            back = tf.TerrainField.load(out)
            # the strip road keeps the embankment height along itself, the cross road keeps 10 m / 16 m where each is centred
            self.assertGreater(back.height(117.0, 40.0), 14.0)
            self.assertLess(back.height(40.0, 125.0), 11.0)


class TestHouses(unittest.TestCase):
    def square(self, x, z, w, d):
        return [(x, z), (x + w, z), (x + w, z + d), (x, z + d)]

    def test_front_edge_lawn_and_attached_houses(self):
        import houses
        from collections import Counter
        # a street along z = 0 (north of the houses); pavement reaches 3.4 + 2.3 m from its centre line
        street = [([(-100.0, 0.0), (100.0, 0.0)], 5.7)]
        a = {"i": 1}
        b = {"i": 2}
        c = {"i": 3}
        ring_a = self.square(0.0, 14.0, 12.0, 8.0)              # detached, front faces -z (the street)
        ring_b = self.square(30.0, 14.0, 10.0, 8.0)             # row house pair: b and c share the wall x = 40
        ring_c = self.square(40.0, 14.0, 10.0, 8.0)
        stats = Counter()
        houses.annotate([(a, ring_a), (b, ring_b), (c, ring_c)],
                        [(1, ring_a), (2, ring_b), (3, ring_c)], street, stats)
        self.assertEqual(a["t"], 1)
        self.assertEqual((b["t"], c["t"]), (2, 2))
        self.assertEqual(stats["houses_detached"], 1)
        # the front of the detached house is the edge nearest the street: from (0, 14) to (12, 14) is edge 0
        self.assertEqual(a["f"], 0)
        lw = a["lw"]
        self.assertEqual(len(lw), 8)
        # the lawn spans the front edge and ends at the outer pavement edge, 5.7 m from the street centre line
        self.assertAlmostEqual(lw[5], 5.75, delta=0.2)
        self.assertAlmostEqual(lw[7], 5.75, delta=0.2)
        self.assertEqual((lw[0], lw[1], lw[2], lw[3]), (0.0, 14.0, 12.0, 14.0))
        # the rows face the street on their free front edge too, but never use the shared wall as the front
        self.assertIn(b.get("f", 0), (0,))
        self.assertIn(c.get("f", 0), (0,))

    def test_no_lawn_without_a_street(self):
        import houses
        from collections import Counter
        rec = {"i": 9}
        ring = self.square(0.0, 0.0, 10.0, 8.0)
        houses.annotate([(rec, ring)], [(9, ring)], [([(500.0, 500.0), (600.0, 500.0)], 5.7)], Counter())
        self.assertEqual(rec["t"], 1)
        self.assertNotIn("lw", rec)
        self.assertNotIn("f", rec)


if __name__ == "__main__":
    unittest.main()
