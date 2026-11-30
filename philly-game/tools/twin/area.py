"""Map bounds from the OSM PBF and the test areas (stage 23).

A test area is a block of whole 250 m game chunks, so the area's data can be shipped as a separate resource
pack and replace exactly those chunks.  Everything about it is derived here, once, in every coordinate system a
source may use: local metres, lat/lon, UTM 18N, Pennsylvania South State Plane (US feet), the USGS point-cloud
and DEM tile names.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import pbf  # noqa: E402
from twin import crs  # noqa: E402

CHUNK = 250.0
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
PBF = os.path.join(ROOT, "source", "northeast-philadelphia.osm.pbf")
META = os.path.join(ROOT, "data", "world", "meta.osmc")


def pbf_bounds(path=PBF, scan_nodes=True):
    """The map's extent read from the PBF itself: the header bbox (what the extract was cut with) and, as a
    check, the extent of the nodes actually in the file.  Returns {"header": [s, w, n, e] | None, "nodes":
    [s, w, n, e] | None, "used": [s, w, n, e]}  (the header wins when present)."""
    header = pbf.header_bbox(path)
    nodes = None
    if scan_nodes:
        s = w = 1e9
        n = e = -1e9
        for el in pbf.elements(path):
            if el["type"] != "node":
                continue
            s, n = min(s, el["lat"]), max(n, el["lat"])
            w, e = min(w, el["lon"]), max(e, el["lon"])
        nodes = [s, w, n, e] if s < 1e9 else None
    used = list(header) if header else nodes
    return {"header": list(header) if header else None, "nodes": nodes, "used": used}


def map_origin(meta_path=META):
    """(lat0, lon0) of the game's local frame, from data/world/meta.osmc."""
    m = json.load(open(meta_path))
    return float(m["origin"]["lat"]), float(m["origin"]["lon"])


def local_frame(meta_path=META):
    return crs.Local(*map_origin(meta_path))


class TestArea:
    """A rectangle of whole chunks: chunk (cx0, cz0) is its north-west one."""

    def __init__(self, key, name, cx0, cz0, nx, nz, why, frame=None):
        self.key, self.name, self.why = key, name, why
        self.cx0, self.cz0, self.nx, self.nz = cx0, cz0, nx, nz
        self.frame = frame or local_frame()

    # local rectangle (x east, z south), metres
    @property
    def rect(self):
        return (self.cx0 * CHUNK, self.cz0 * CHUNK, (self.cx0 + self.nx) * CHUNK, (self.cz0 + self.nz) * CHUNK)

    @property
    def size(self):
        return (self.nx * CHUNK, self.nz * CHUNK)

    def chunks(self):
        return [(self.cx0 + i, self.cz0 + j) for j in range(self.nz) for i in range(self.nx)]

    def contains(self, x, z):
        x0, z0, x1, z1 = self.rect
        return x0 <= x < x1 and z0 <= z < z1

    def corners_local(self):
        x0, z0, x1, z1 = self.rect
        return {"NW": (x0, z0), "NE": (x1, z0), "SE": (x1, z1), "SW": (x0, z1)}

    def corners(self):
        """Every corner in every system a source may use."""
        out = {}
        for k, (x, z) in self.corners_local().items():
            lat, lon = self.frame.to_latlon(x, z)
            e, n = crs.UTM18.forward(lat, lon)
            sx, sy = crs.pa_south_ft(lat, lon)
            out[k] = {"local_m": [x, z], "lat": round(lat, 7), "lon": round(lon, 7),
                      "utm18_e": round(e, 2), "utm18_n": round(n, 2),
                      "pa_south_ft_x": round(sx, 1), "pa_south_ft_y": round(sy, 1)}
        return out

    def bbox_latlon(self):
        c = self.corners().values()
        return [min(v["lat"] for v in c), min(v["lon"] for v in c), max(v["lat"] for v in c), max(v["lon"] for v in c)]

    def bbox_utm(self):
        c = self.corners().values()
        return [min(v["utm18_e"] for v in c), min(v["utm18_n"] for v in c), max(v["utm18_e"] for v in c), max(v["utm18_n"] for v in c)]

    def bbox_pa_south_ft(self):
        c = self.corners().values()
        return [min(v["pa_south_ft_x"] for v in c), min(v["pa_south_ft_y"] for v in c),
                max(v["pa_south_ft_x"] for v in c), max(v["pa_south_ft_y"] for v in c)]

    def lpc_tiles(self, project="PA_17County_D24"):
        """1 km USGS point-cloud tiles that touch the area."""
        e0, n0, e1, n1 = self.bbox_utm()
        names = []
        for e in range(int(e0 // 1000), int(e1 // 1000) + 1):
            for n in range(int(n0 // 1000), int(n1 // 1000) + 1):
                names.append(crs.lpc_tile_name(e * 1000 + 1, n * 1000 + 1, project) + ".laz")
        return names

    def dem_tiles(self, project="PA_17County_D24"):
        e0, n0, e1, n1 = self.bbox_utm()
        names = set()
        for e in (e0, e1):
            for n in (n0, n1):
                names.add(crs.dem_tile_name(e, n, project))
        return sorted(names)

    def as_dict(self):
        x0, z0, x1, z1 = self.rect
        return {
            "key": self.key, "name": self.name, "why": self.why,
            "chunks": [list(c) for c in self.chunks()],
            "local_rect_m": {"x0": x0, "z0": z0, "x1": x1, "z1": z1, "x_east": True, "z_south": True},
            "size_m": list(self.size),
            "origin_latlon": list(map_origin()),
            "bbox_latlon_s_w_n_e": self.bbox_latlon(),
            "bbox_utm18n_e0_n0_e1_n1": self.bbox_utm(),
            "bbox_pa_south_ft_x0_y0_x1_y1": self.bbox_pa_south_ft(),
            "corners": self.corners(),
            "usgs_lpc_tiles": self.lpc_tiles(),
            "usgs_dem_tiles": self.dem_tiles(),
        }


def test_areas():
    return {
        "ta1": TestArea("ta1", "TA-1 Woodhaven Road / Thornton Road, Somerton (ZIP 19116)", 8, 13, 2, 2,
                        "a motorway overpass (cars drive over and under), a stream, woods, rows of houses, "
                        "apartments with a parking lot - about 260 buildings in 500 x 500 m"),
    }


def main():
    for k, a in test_areas().items():
        print(json.dumps(a.as_dict(), indent=1))


if __name__ == "__main__":
    main()
