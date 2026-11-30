"""Coordinate systems of the twin pipeline (Python standard library only).

All geographic layers meet in ONE frame, the game's local frame:  x = east (m), z = SOUTH (m), origin = the
centre of the map (data/world/meta.osmc), equirectangular with cos(lat0) - the same projection convert.py uses
for OSM and dem_build.py uses to sample the DEM.  A layer in any other system (WGS84 lat/lon, UTM 18N metres, the
City's Pennsylvania South State Plane in US feet) is first converted to lat/lon and then to the local frame -
never by adding an offset to UTM.  Datum: NAD83 (GRS80) = WGS84 to well under a metre here, so they are treated
as the same.

    EPSG:4326 / 4269   lat, lon degrees
    EPSG:26918         NAD83 / UTM zone 18N, metres  (USGS 3DEP DEM and LiDAR)
    EPSG:2272          NAD83 / Pennsylvania South, US survey feet (City of Philadelphia datasets)
"""
import math

A = 6378137.0                       # GRS80 / WGS84 semi-major axis
F = 1.0 / 298.257222101             # GRS80 flattening
E2 = F * (2.0 - F)
E = math.sqrt(E2)
EARTH_R = 6378137.0                 # the sphere radius convert.py's local frame uses
FT_US = 1200.0 / 3937.0             # metres per US survey foot


class Local:
    """The game's local frame (identical to convert.Projection, but with an inverse)."""

    def __init__(self, lat0, lon0):
        self.lat0, self.lon0 = lat0, lon0
        self.cos0 = math.cos(math.radians(lat0))

    def to_local(self, lat, lon):
        return (EARTH_R * math.radians(lon - self.lon0) * self.cos0, -EARTH_R * math.radians(lat - self.lat0))

    def to_latlon(self, x, z):
        return (self.lat0 - math.degrees(z / EARTH_R), self.lon0 + math.degrees(x / (EARTH_R * self.cos0)))


class UTM:
    """Transverse Mercator (Krueger series, mm accuracy inside the zone)."""

    def __init__(self, zone=18, k0=0.9996, fe=500000.0, fn=0.0):
        self.lon0 = (zone - 1) * 6 - 180 + 3
        self.k0, self.fe, self.fn = k0, fe, fn
        n = F / (2.0 - F)
        self.a_hat = A / (1 + n) * (1 + n * n / 4 + n ** 4 / 64)
        self.alpha = [n / 2 - 2 * n * n / 3 + 5 * n ** 3 / 16, 13 * n * n / 48 - 3 * n ** 3 / 5, 61 * n ** 3 / 240]
        self.beta = [n / 2 - 2 * n * n / 3 + 37 * n ** 3 / 96, n * n / 48 + n ** 3 / 15, 17 * n ** 3 / 480]
        self.delta = [2 * n - 2 * n * n / 3 - 2 * n ** 3, 7 * n * n / 3 - 8 * n ** 3 / 5, 56 * n ** 3 / 15]
        self.n = n

    def forward(self, lat, lon):
        phi, lam = math.radians(lat), math.radians(lon - self.lon0)
        n = self.n
        c = 2.0 * math.sqrt(n) / (1.0 + n)
        t = math.sinh(math.atanh(math.sin(phi)) - c * math.atanh(c * math.sin(phi)))
        xi = math.atan2(t, math.cos(lam))
        eta = math.atanh(math.sin(lam) / math.sqrt(1.0 + t * t))
        e = eta + sum(self.alpha[j] * math.cos(2 * (j + 1) * xi) * math.sinh(2 * (j + 1) * eta) for j in range(3))
        nn = xi + sum(self.alpha[j] * math.sin(2 * (j + 1) * xi) * math.cosh(2 * (j + 1) * eta) for j in range(3))
        return self.fe + self.k0 * self.a_hat * e, self.fn + self.k0 * self.a_hat * nn

    def inverse(self, easting, northing):
        xi = (northing - self.fn) / (self.k0 * self.a_hat)
        eta = (easting - self.fe) / (self.k0 * self.a_hat)
        xi_p = xi - sum(self.beta[j] * math.sin(2 * (j + 1) * xi) * math.cosh(2 * (j + 1) * eta) for j in range(3))
        eta_p = eta - sum(self.beta[j] * math.cos(2 * (j + 1) * xi) * math.sinh(2 * (j + 1) * eta) for j in range(3))
        chi = math.asin(math.sin(xi_p) / math.cosh(eta_p))
        phi = chi + sum(self.delta[j] * math.sin(2 * (j + 1) * chi) for j in range(3))
        lam = math.atan2(math.sinh(eta_p), math.cos(xi_p))
        return math.degrees(phi), self.lon0 + math.degrees(lam)


class LambertCC:
    """Lambert conformal conic, two standard parallels (EPSG method 9802); the default is EPSG:2272."""

    def __init__(self, lat1=40.0 + 58 / 60.0, lat2=39.0 + 56 / 60.0, lat0=39.0 + 20 / 60.0, lon0=-77.75,
                 fe=600000.0, fn=0.0):
        def m(phi):
            return math.cos(phi) / math.sqrt(1.0 - E2 * math.sin(phi) ** 2)

        def t(phi):
            s = math.sin(phi)
            return math.tan(math.pi / 4 - phi / 2) / ((1.0 - E * s) / (1.0 + E * s)) ** (E / 2)

        p1, p2, p0 = math.radians(lat1), math.radians(lat2), math.radians(lat0)
        self.n = (math.log(m(p1)) - math.log(m(p2))) / (math.log(t(p1)) - math.log(t(p2)))
        self.f = m(p1) / (self.n * t(p1) ** self.n)
        self.r0 = A * self.f * t(p0) ** self.n
        self.lon0, self.fe, self.fn = math.radians(lon0), fe, fn
        self._t = t

    def forward(self, lat, lon):
        r = A * self.f * self._t(math.radians(lat)) ** self.n
        th = self.n * (math.radians(lon) - self.lon0)
        return self.fe + r * math.sin(th), self.fn + self.r0 - r * math.cos(th)

    def inverse(self, x, y):
        dx, dy = x - self.fe, self.r0 - (y - self.fn)
        r = math.copysign(math.hypot(dx, dy), self.n)
        th = math.atan2(dx * math.copysign(1, self.n), dy * math.copysign(1, self.n))
        t = (r / (A * self.f)) ** (1.0 / self.n)
        phi = math.pi / 2 - 2.0 * math.atan(t)
        for _ in range(8):
            s = math.sin(phi)
            phi = math.pi / 2 - 2.0 * math.atan(t * ((1.0 - E * s) / (1.0 + E * s)) ** (E / 2))
        return math.degrees(phi), math.degrees(th / self.n + self.lon0)


UTM18 = UTM(18)
PA_SOUTH = LambertCC()              # metres; multiply by 1/FT_US for US survey feet


def pa_south_ft(lat, lon):
    x, y = PA_SOUTH.forward(lat, lon)
    return x / FT_US, y / FT_US


def pa_south_ft_inverse(x_ft, y_ft):
    return PA_SOUTH.inverse(x_ft * FT_US, y_ft * FT_US)


# names the registry / readers use for a layer's declared system
SYSTEMS = {
    "EPSG:4326": ("latlon", lambda x, y: (y, x)),                       # file order is lon, lat
    "EPSG:4269": ("latlon", lambda x, y: (y, x)),
    "EPSG:26918": ("utm18", lambda x, y: UTM18.inverse(x, y)),
    "EPSG:2272": ("spcs_ft", lambda x, y: pa_south_ft_inverse(x, y)),
    "EPSG:6565": ("spcs_m", lambda x, y: PA_SOUTH.inverse(x, y)),
}


def to_latlon(system, x, y):
    """(x, y) in a declared system -> (lat, lon)."""
    if system not in SYSTEMS:
        raise ValueError("unsupported coordinate system %r (have %s)" % (system, ", ".join(SYSTEMS)))
    return SYSTEMS[system][1](x, y)


# ---------------------------------------------------------------- MGRS 100 km square + USGS LPC tile names
_ROWS = "ABCDEFGHJKLMNPQRSTUV"


def mgrs_100k(easting, northing, zone=18):
    """The two letters of the 100 km grid square (AA scheme)."""
    col_set = (zone - 1) % 3                       # 0: A-H, 1: J-R, 2: S-Z
    col = "ABCDEFGHJKLMNPQRSTUVWXYZ"[col_set * 8 + int(easting // 100000) - 1]
    row = _ROWS[(int(northing // 100000) + (5 if zone % 2 == 0 else 0)) % 20]
    return col + row


def lpc_tile_name(easting, northing, project="PA_17County_D24", zone=18, band="T"):
    """USGS 3DEP point-cloud tile that contains a UTM point: 1 km tiles named by their SW corner."""
    sq = mgrs_100k(easting, northing, zone)
    return "USGS_LPC_%s_%d%s%s%03d%03d" % (project, zone, band, sq, int(easting // 1000) % 1000, int(northing // 1000) % 1000)


def dem_tile_name(easting, northing, project="PA_17County_D24"):
    """USGS 3DEP 1 m DEM GeoTIFF: 10 x 10 km, named x<E/10000>y<N/10000 of the NORTH edge>."""
    return "USGS_1M_18_x%dy%d_%s.tif" % (int(easting // 10000), int(northing // 10000) + 1, project)
