"""GeoTIFF reading and the Philadelphia land cover legend (stage 23).  Needs Pillow and numpy.

A GeoTIFF here is a north-up raster with ModelPixelScale (33550) and ModelTiepoint (33922) tags and the EPSG code in
the GeoKey directory (34735, key 3072 projected / 2048 geographic).  Only that is read; rotated or tie-point-grid files
are refused rather than guessed.
"""
import numpy as np

from . import crs

# 2018 Land Cover (UVM Spatial Analysis Laboratory with the City): the seven classes
LANDCOVER_LEGEND = {1: "tree canopy", 2: "grass / shrub", 3: "bare earth", 4: "water", 5: "buildings", 6: "roads", 7: "other paved"}


class GeoRaster:
    def __init__(self, data, x0, y0, sx, sy, system):
        self.data, self.x0, self.y0, self.sx, self.sy, self.system = data, x0, y0, sx, sy, system

    @classmethod
    def open(cls, path):
        from PIL import Image
        Image.MAX_IMAGE_PIXELS = None
        im = Image.open(path)
        tags = im.tag_v2
        scale, tie, keys = tags.get(33550), tags.get(33922), tags.get(34735)
        if not scale or not tie or len(tie) < 6:
            raise ValueError("%s: not a north-up GeoTIFF (no pixel scale / tie point)" % path)
        epsg = None
        if keys:
            for k in range(int(keys[3])):
                key, _loc, _cnt, val = keys[4 + 4 * k: 8 + 4 * k]
                if key in (3072, 2048):
                    epsg = "EPSG:%d" % val
        if epsg is None:
            raise ValueError("%s: no EPSG code in the GeoKey directory" % path)
        return cls(np.array(im), tie[3], tie[4], scale[0], scale[1], epsg)

    def value_at_latlon(self, lat, lon):
        if self.system in ("EPSG:4326", "EPSG:4269"):
            x, y = lon, lat
        elif self.system == "EPSG:26918":
            x, y = crs.UTM18.forward(lat, lon)
        elif self.system == "EPSG:2272":
            x, y = crs.pa_south_ft(lat, lon)
        else:
            raise ValueError("unsupported raster system %s" % self.system)
        i = int((x - self.x0) / self.sx)
        j = int((self.y0 - y) / self.sy)
        if 0 <= j < self.data.shape[0] and 0 <= i < self.data.shape[1]:
            return self.data[j, i]
        return None

    def to_local_grid(self, frame, rect, cell=2.0):
        """Resamples (nearest neighbour) to a local grid: array [rows (z), cols (x)] of values, -1 outside the raster."""
        w = int((rect[2] - rect[0]) / cell)
        h = int((rect[3] - rect[1]) / cell)
        out = np.full((h, w), -1, dtype=np.int32)
        for j in range(h):
            z = rect[1] + (j + 0.5) * cell
            for i in range(w):
                lat, lon = frame.to_latlon(rect[0] + (i + 0.5) * cell, z)
                v = self.value_at_latlon(lat, lon)
                if v is not None:
                    out[j, i] = int(v)
        return out


def class_shares(grid):
    """{class name: share of the cells that have data} of a land-cover grid."""
    valid = grid[grid >= 0]
    if valid.size == 0:
        return {}
    return {LANDCOVER_LEGEND.get(int(k), str(int(k))): round(float((valid == k).mean()), 3) for k in np.unique(valid)}
