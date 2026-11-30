#!/usr/bin/env python3
"""Unit tests of the twin import system:  python3 tools/test_twin.py   (the LiDAR / GeoTIFF tests need numpy, laspy, Pillow)."""
import json
import math
import os
import struct
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import dem_fetch  # noqa: E402
from twin import area as areamod  # noqa: E402
from twin import crs, footprints, provenance, registry  # noqa: E402

try:
    import numpy as np
    import laspy
    from twin import lidar
    HAVE_LIDAR = True
except ImportError:                                     # pragma: no cover
    HAVE_LIDAR = False
try:
    from PIL import Image, TiffImagePlugin
    from twin import raster
    HAVE_RASTER = True
except ImportError:                                     # pragma: no cover
    HAVE_RASTER = False

FRAME = crs.Local(40.1315, -75.012)


class CrsTests(unittest.TestCase):
    def test_utm_matches_the_dem_tool_and_round_trips(self):
        for lat, lon in [(40.1315, -75.012), (40.0993, -74.9856), (39.9526, -75.1652), (40.209, -74.966)]:
            e, n = crs.UTM18.forward(lat, lon)
            e2, n2 = dem_fetch.utm18(lat, lon)
            self.assertAlmostEqual(e, e2, 3)
            self.assertAlmostEqual(n, n2, 3)
            la, lo = crs.UTM18.inverse(e, n)
            self.assertLess(abs(la - lat) * 111000, 0.001)
            self.assertLess(abs(lo - lon) * 85000, 0.001)

    def test_state_plane_round_trip_and_scale(self):
        la, lo = 40.0993, -74.9856
        x, y = crs.pa_south_ft(la, lo)
        self.assertGreater(x, 2.6e6)
        self.assertLess(x, 2.8e6)
        back = crs.pa_south_ft_inverse(x, y)
        self.assertLess(abs(back[0] - la) * 111000, 0.001)
        self.assertLess(abs(back[1] - lo) * 85000, 0.001)
        # the conformal scale factor of EPSG:2272 here is within 1e-4 of 1 (between its standard parallels)
        a = crs.UTM18.forward(la, lo)
        b = crs.UTM18.forward(la, lo + 0.01)
        sa = crs.PA_SOUTH.forward(la, lo)
        sb = crs.PA_SOUTH.forward(la, lo + 0.01)
        ratio = math.hypot(sb[0] - sa[0], sb[1] - sa[1]) / math.hypot(b[0] - a[0], b[1] - a[1])
        self.assertAlmostEqual(ratio, 1.0 / 0.9996, delta=0.0004)

    def test_local_frame_is_the_converters(self):
        import convert
        proj = convert.Projection(40.1315, -75.012)
        for lat, lon in [(40.1, -74.99), (40.15, -75.03)]:
            x, z = proj(lat, lon)
            lx, lz = FRAME.to_local(lat, lon)
            self.assertAlmostEqual(x, lx, 1)
            self.assertAlmostEqual(z, lz, 1)
            la, lo = FRAME.to_latlon(lx, lz)
            self.assertAlmostEqual(la, lat, 7)
            self.assertAlmostEqual(lo, lon, 7)

    def test_usgs_tile_names(self):
        # tiles that exist in the real USGS listing of PA_17County_D24
        e, n = crs.UTM18.forward(40.0993, -74.9856)
        self.assertEqual(crs.lpc_tile_name(e, n), "USGS_LPC_PA_17County_D24_18TWK501438")
        e, n = crs.UTM18.forward(40.1315 - 3500 / 111320.0, -75.012)
        self.assertEqual(crs.lpc_tile_name(e, n), "USGS_LPC_PA_17County_D24_18TVK498438")
        self.assertEqual(crs.mgrs_100k(498727, 4442352), "VK")
        self.assertEqual(crs.dem_tile_name(501227, 4438778), "USGS_1M_18_x50y444_PA_17County_D24.tif")


class AreaTests(unittest.TestCase):
    def test_ta1(self):
        a = areamod.test_areas()["ta1"]
        self.assertEqual(a.size, (500.0, 500.0))
        self.assertEqual(sorted(a.chunks()), [(8, 13), (8, 14), (9, 13), (9, 14)])
        d = a.as_dict()
        self.assertEqual(d["usgs_lpc_tiles"], ["USGS_LPC_PA_17County_D24_18TWK500438.laz", "USGS_LPC_PA_17County_D24_18TWK500439.laz",
                                              "USGS_LPC_PA_17County_D24_18TWK501438.laz", "USGS_LPC_PA_17County_D24_18TWK501439.laz"])
        e0, n0, e1, n1 = d["bbox_utm18n_e0_n0_e1_n1"]
        self.assertAlmostEqual(e1 - e0, 500.0, delta=2.0)
        self.assertAlmostEqual(n1 - n0, 500.0, delta=2.0)
        self.assertTrue(a.contains(2164.0, 3576.0))
        self.assertFalse(a.contains(1999.0, 3576.0))

    def test_bounds_from_the_pbf_header(self):
        b = areamod.pbf_bounds(scan_nodes=False)
        s, w, n, e = b["used"]
        self.assertAlmostEqual(s, 40.054, 3)
        self.assertAlmostEqual(e, -74.966, 3)

    def test_registry(self):
        sources = registry.load()
        ids = {s["id"] for s in sources}
        self.assertTrue({"osm", "usgs_3dep_dem", "usgs_3dep_lpc", "phl_footprints", "phl_3d", "phl_imagery", "phl_landcover"} <= ids)
        for s in sources:
            self.assertIn(s["commercial"], ("yes", "verify", "no"))
            self.assertTrue(s["licence"])
            self.assertTrue(s["hosts"])
        # nothing whose licence was not read may claim "yes"
        for s in sources:
            if s["licence_checked"].startswith("no"):
                self.assertEqual(s["commercial"], "verify", s["id"])

    def test_provenance_reads_the_chunks(self):
        d = tempfile.mkdtemp()
        p = os.path.join(d, "c.osmc")
        json.dump({"pv": {"b": 10, "b_h2": 2, "b_h1": 1, "tr_s1": 8, "tr_s2": 2, "r": 4, "r_w2": 3}}, open(p, "w"))
        pct = provenance.percentages(provenance.sum_pv([p, p]))
        self.assertEqual(pct["buildings"], 20)
        self.assertEqual(pct["height_mapped_pct"], 70.0)
        self.assertEqual(pct["trees_mapped_pct"], 0.0)
        self.assertEqual(pct["road_width_class_default_pct"], 75.0)


def _utm(x, z):
    lat, lon = FRAME.to_latlon(x, z)
    return crs.UTM18.forward(lat, lon)


@unittest.skipUnless(HAVE_LIDAR, "numpy / laspy not installed")
class LidarTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        rng = np.random.default_rng(7)
        cls.rect = (0.0, 0.0, 200.0, 200.0)
        pts = []                                              # (x, z, height, class)

        def add(x, z, y, c):
            pts.append((x, z, y, c))
        for gx in np.arange(0.0, 200.0, 0.7):                 # ground: a 2 % slope, 40 m at x = 0
            for gz in np.arange(0.0, 200.0, 0.7):
                add(gx, gz, 40.0 + 0.02 * gx, 2)
        cls.houses = {1: [(50, 50), (60, 50), (60, 58), (50, 58)],            # gabled house: ridge along x
                      2: [(100, 100), (112, 100), (112, 110), (100, 110)]}    # flat roof
        for x in np.arange(50.2, 60.0, 0.4):                  # gable: eave 4.5 m, ridge 7 m above the ground
            for z in np.arange(50.2, 58.0, 0.4):
                add(x, z, 40.0 + 0.02 * x + 4.5 + (1.0 - abs(z - 54.0) / 4.0) * 2.5, 6)
        for x in np.arange(100.2, 112.0, 0.4):                # flat roof 6 m
            for z in np.arange(100.2, 110.0, 0.4):
                add(x, z, 40.0 + 0.02 * x + 6.0, 6)
        for x in np.arange(-2.0, 2.01, 0.3):                  # a tree 9 m tall at (150, 150)
            for z in np.arange(-2.0, 2.01, 0.3):
                r = math.hypot(x, z)
                if r < 2.0:
                    add(150 + x, 150 + z, 40.0 + 0.02 * (150 + x) + 9.0 - r * 1.2, 5)
        for t in np.arange(0.0, 30.0, 0.4):                   # a bridge deck at 52 m along x = 20 .. 50, z = 170
            for w in np.arange(-3.0, 3.01, 0.5):
                add(20.0 + t, 170.0 + w, 52.0, 17)
        a = np.array(pts)
        e, n = zip(*(_utm(x, z) for x, z in a[:, :2]))
        cls.path = os.path.join(tempfile.mkdtemp(), "synthetic.las")
        las = laspy.create(point_format=6, file_version="1.4")
        las.header.scales = np.array([0.001, 0.001, 0.001])
        las.header.offsets = np.array([min(e), min(n), 30.0])
        las.x, las.y, las.z = np.array(e), np.array(n), a[:, 2]
        las.classification = a[:, 3].astype(np.uint8)
        las.return_number = np.ones(len(a), np.uint8)
        las.number_of_returns = np.ones(len(a), np.uint8)
        las.write(cls.path)
        cls.pts = lidar.read_points(cls.path, cls.rect, FRAME)

    def test_points_land_where_they_were_put(self):
        p = self.pts
        self.assertGreater(len(p["x"]), 80000)
        self.assertAlmostEqual(float(p["x"].min()), 0.0, delta=0.3)
        self.assertAlmostEqual(float(p["z"].max()), 200.0, delta=0.5)

    def test_vectorised_projection_matches_the_scalar_one(self):
        x, z = lidar.utm_to_local(FRAME, np.array([498977.651]), np.array([4442352.667]))
        sx, sz = FRAME.to_local(*crs.UTM18.inverse(498977.651, 4442352.667))
        self.assertAlmostEqual(float(x[0]), sx, 4)
        self.assertAlmostEqual(float(z[0]), sz, 4)

    def test_building_heights_and_roofs(self):
        dtm = lidar.ground_model(self.pts, self.rect)
        res = lidar.building_heights(self.houses, self.pts, dtm)
        self.assertAlmostEqual(res[1]["h"], 7.0, delta=0.5)
        self.assertAlmostEqual(res[1]["eave"], 4.7, delta=0.7)
        self.assertEqual(res[1]["roof"], "gabled")
        self.assertAlmostEqual(res[2]["h"], 6.0, delta=0.4)
        self.assertEqual(res[2]["roof"], "flat")

    def test_a_building_without_points_is_left_out(self):
        dtm = lidar.ground_model(self.pts, self.rect)
        res = lidar.building_heights({9: [(170, 20), (180, 20), (180, 30), (170, 30)]}, self.pts, dtm)
        self.assertEqual(res, {})

    def test_tree_position_and_height(self):
        trees = lidar.find_trees(self.pts, self.rect, self.houses)
        near = [t for t in trees if math.hypot(t["x"] - 150, t["z"] - 150) < 2.0]
        self.assertEqual(len(near), 1)
        self.assertAlmostEqual(near[0]["h"], 9.0, delta=0.8)
        self.assertEqual([t for t in trees if math.hypot(t["x"] - 55, t["z"] - 54) < 8], [])     # none on a roof

    def test_derive_and_apply_to_the_converted_chunks(self):
        from twin import derive
        src = tempfile.mkdtemp()
        os.makedirs(os.path.join(src, "usgs_3dep_lpc"))
        import shutil
        shutil.copy(self.path, os.path.join(src, "usgs_3dep_lpc", "t.las"))

        class Area:
            rect = (0.0, 0.0, 200.0, 200.0)

            @staticmethod
            def contains(x, z):
                return 0 <= x < 200 and 0 <= z < 200
        chunk = {"b": [{"i": 11, "p": [list(p) for p in self.houses[1]], "h": 7.0, "hs": 2, "rs": 1},
                       {"i": 12, "p": [list(p) for p in self.houses[2]], "h": 7.0, "hs": 2}],
                 "tr": [[150.0, 150.0, 1.0, 0, 0, 2], [180.0, 20.0, 1.0, 0, 0, 2], [999.0, 999.0, 1.0, 0, 0, 2]]}
        cf = os.path.join(src, "c.osmc")
        json.dump(chunk, open(cf, "w"))
        out = os.path.join(src, "derived")
        res = derive.derive(Area, [cf], src, out, FRAME, log=lambda *_: None)
        self.assertEqual(res["buildings"], 2)
        self.assertGreaterEqual(res["trees"], 1)
        chunks = {(0, 0): {"b": chunk["b"], "tr": chunk["tr"]}}
        stats = {}
        derive.apply_twin(chunks, out, Area.rect, stats)
        b1, b2 = chunks[(0, 0)]["b"]
        self.assertEqual((b1["hs"], b2["hs"]), (3, 3))
        self.assertEqual(b1["r"], "g")
        self.assertNotIn("rs", b1)
        self.assertAlmostEqual(b1["h"] + b1["rh"], 7.0, delta=0.6)
        self.assertNotIn("r", b2)
        self.assertAlmostEqual(b2["h"], 6.0, delta=0.4)
        trs = chunks[(0, 0)]["tr"]
        self.assertTrue(all(t[5] in (2, 3) for t in trs))
        self.assertTrue(any(t[5] == 3 and abs(t[0] - 150) < 2 for t in trs))              # the LiDAR tree replaced the guessed one
        self.assertFalse(any(t[5] == 2 and abs(t[0] - 150) < 1 for t in trs))
        self.assertTrue(any(t[0] == 999.0 for t in trs))                                   # outside the area: untouched

    def test_bridge_deck_profile(self):
        prof = lidar.bridge_deck(self.pts, [(20.0, 170.0), (50.0, 170.0)])
        hs = [h for _a, h in prof if h is not None]
        self.assertGreater(len(hs), 5)
        self.assertAlmostEqual(sum(hs) / len(hs), 52.0, delta=0.1)


class FootprintTests(unittest.TestCase):
    def _geojson(self, polys):
        feats = []
        for i, (ring, props) in enumerate(polys):
            ll = [[lo, la] for la, lo in (FRAME.to_latlon(x, z) for x, z in ring + [ring[0]])]
            feats.append({"type": "Feature", "id": i, "properties": props, "geometry": {"type": "Polygon", "coordinates": [ll]}})
        p = os.path.join(tempfile.mkdtemp(), "f.geojson")
        json.dump({"type": "FeatureCollection", "features": feats}, open(p, "w"))
        return p

    def test_geojson_heights_and_matching(self):
        a = [(10, 10), (20, 10), (20, 18), (10, 18)]
        b = [(40, 10), (52, 10), (52, 20), (40, 20)]
        path = self._geojson([(a, {"HEIGHT": 21.0}), (b, {"MAX_ELEV": 130.0, "MIN_ELEV": 100.0}), ([(80, 80), (90, 80), (90, 90), (80, 90)], {})])
        recs = footprints.read_geojson(path, FRAME, height_unit="ft")
        self.assertAlmostEqual(recs[0]["h"], 21.0 * 1200 / 3937, 2)
        self.assertAlmostEqual(recs[1]["h"], 30.0 * 1200 / 3937, 2)
        self.assertIsNone(recs[2]["h"])
        osm = {101: [(10.2, 10.1), (19.8, 10.1), (19.8, 17.9), (10.2, 17.9)], 102: [(41, 11), (51, 11), (51, 19), (41, 19)],
               103: [(200, 200), (210, 200), (210, 210), (200, 210)]}
        match, lonely = footprints.match_osm(osm, recs)
        self.assertEqual(sorted(match), [101, 102])
        self.assertEqual(lonely, 1)

    def test_shapefile_in_state_plane_feet(self):
        d = tempfile.mkdtemp()
        ring_local = [(10, 10), (20, 10), (20, 18), (10, 18)]
        sp = [crs.pa_south_ft(*FRAME.to_latlon(x, z)) for x, z in ring_local]
        sp_cw = list(reversed(sp + [sp[0]]))                                     # shapefile outer rings are clockwise
        if footprints._area(sp_cw) > 0:
            sp_cw = list(reversed(sp_cw))
        pts = sp_cw
        body = struct.pack("<i4d2i", 5, min(p[0] for p in pts), min(p[1] for p in pts), max(p[0] for p in pts), max(p[1] for p in pts), 1, len(pts))
        body += struct.pack("<i", 0) + b"".join(struct.pack("<2d", *p) for p in pts)
        rec = struct.pack(">2i", 1, len(body) // 2) + body
        shp = struct.pack(">i5ii", 9994, 0, 0, 0, 0, 0, (100 + len(rec)) // 2) + struct.pack("<2i8d", 1000, 5, 0, 0, 0, 0, 0, 0, 0, 0) + rec
        open(os.path.join(d, "b.shp"), "wb").write(shp)
        header = struct.pack("<4BIHH20x", 3, 24, 1, 1, 1, 32 + 32 + 1, 1 + 10)
        field = b"HEIGHT\0\0\0\0\0" + b"N" + b"\0\0\0\0" + bytes([10, 0]) + b"\0" * 14
        open(os.path.join(d, "b.dbf"), "wb").write(header + field + b"\r" + b" " + b"      30.00" + b"\x1a")
        recs = footprints.read_shapefile(os.path.join(d, "b.shp"), FRAME)
        self.assertEqual(len(recs), 1)
        self.assertAlmostEqual(recs[0]["h"], 30.0 * 1200 / 3937, 2)
        cx = sum(p[0] for p in recs[0]["ring"]) / 4
        self.assertAlmostEqual(cx, 15.0, delta=0.05)


@unittest.skipUnless(HAVE_RASTER, "Pillow / numpy not installed")
class RasterTests(unittest.TestCase):
    def test_geotiff_to_local_grid(self):
        # a 40 x 40 m patch in State Plane feet, 1 ft pixels: class 1 on the west half, 2 on the east half
        origin = crs.pa_south_ft(*FRAME.to_latlon(-30.0, -30.0))        # the north-west corner
        arr = np.full((300, 300), 2, np.uint8)
        arr[:, :100] = 1
        im = Image.fromarray(arr)
        ifd = TiffImagePlugin.ImageFileDirectory_v2()
        ifd[33550] = (1.0, 1.0, 0.0)
        ifd[33922] = (0.0, 0.0, 0.0, origin[0], origin[1], 0.0)
        ifd[34735] = (1, 1, 0, 1, 3072, 0, 1, 2272)
        ifd.tagtype[33550] = 12
        ifd.tagtype[33922] = 12
        path = os.path.join(tempfile.mkdtemp(), "lc.tif")
        im.save(path, tiffinfo=ifd)
        g = raster.GeoRaster.open(path)
        self.assertEqual(g.system, "EPSG:2272")
        grid = g.to_local_grid(FRAME, (-20.0, -20.0, 20.0, 20.0), 4.0)
        self.assertEqual(grid.shape, (10, 10))
        shares = raster.class_shares(grid)
        self.assertEqual(set(shares), {"tree canopy", "grass / shrub"})
        self.assertGreater(shares["tree canopy"], 0.2)
        self.assertGreater(grid[:, 9].max(), 1)


if __name__ == "__main__":
    unittest.main(verbosity=1)
