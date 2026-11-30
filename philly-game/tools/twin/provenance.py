"""What is real and what is a reconstruction (stage 23).

convert.py counts, per chunk (`pv`), how many of the things the game builds come from a mapped value and how many from a
rule.  This module adds them up for a test area and says, layer by layer, which source would replace the rule."""
import json
import os

LAYERS = [
    # key in pv, title, what is real, what is reconstructed, source that would improve it
    ("buildings", "Building footprints", "OSM footprints", "-", "phl_footprints (cross-check)"),
    ("height", "Building heights", "OSM `height` tag (the City's import)", "levels x 3.2 m, or a 7 m default", "usgs_3dep_lpc"),
    ("roofs", "Roof shapes", "OSM `roof:shape` where mapped", "rule: flat for big / row buildings, gable for houses", "usgs_3dep_lpc / phl_3d"),
    ("architecture", "Doors, garages, porches, lawns, driveways, yard props", "-", "rule-based, deterministic per building id", "phl_imagery"),
    ("trees", "Trees", "OSM tree nodes", "scattered in mapped woods / parks / lawns; yard and street trees by rule", "usgs_3dep_lpc"),
    ("road_width", "Road widths", "OSM `width`", "lanes x 3.5 m, or a default for the road class", "phl_imagery / usgs_3dep_lpc"),
    ("objects", "Fences, walls, hedges, lamps, signs, hydrants, benches, bumps, stairs", "OSM (every one drawn is mapped)", "street lamps along streets and utility poles are rule-based", "-"),
    ("terrain", "Terrain", "USGS 3DEP 1 m DEM, resampled to 3.9 m", "ground under bridges rebuilt from the roads below", "usgs_3dep_dem (1 m lattice)"),
]


def sum_pv(chunk_files):
    tot = {}
    for path in chunk_files:
        with open(path, encoding="utf-8") as f:
            pv = json.load(f).get("pv", {})
        for k, v in pv.items():
            tot[k] = tot.get(k, 0) + v
    return tot


def percentages(tot):
    b = max(tot.get("b", 0), 1)
    t = max(tot.get("tr_s0", 0) + tot.get("tr_s1", 0) + tot.get("tr_s2", 0) + tot.get("tr_s3", 0), 1)
    r = max(tot.get("r", 0), 1)
    return {
        "buildings": tot.get("b", 0),
        "height_mapped_pct": round(100.0 * (b - tot.get("b_h1", 0) - tot.get("b_h2", 0) - tot.get("b_h3", 0) - tot.get("b_h4", 0)) / b, 1),
        "height_from_lidar_pct": round(100.0 * tot.get("b_h3", 0) / b, 1),
        "height_from_city_footprints_pct": round(100.0 * tot.get("b_h4", 0) / b, 1),
        "height_from_levels_pct": round(100.0 * tot.get("b_h1", 0) / b, 1),
        "height_guessed_pct": round(100.0 * tot.get("b_h2", 0) / b, 1),
        "roof_inferred_pct": round(100.0 * tot.get("b_roof_inferred", 0) / b, 1),
        "houses_dressed_by_rule_pct": round(100.0 * tot.get("b_dressed", 0) / b, 1),
        "trees": t if tot else 0,
        "trees_mapped_pct": round(100.0 * tot.get("tr_s0", 0) / t, 1),
        "trees_from_lidar_pct": round(100.0 * tot.get("tr_s3", 0) / t, 1),
        "trees_in_mapped_woods_pct": round(100.0 * tot.get("tr_s1", 0) / t, 1),
        "trees_decoration_pct": round(100.0 * tot.get("tr_s2", 0) / t, 1),
        "road_pieces": tot.get("r", 0),
        "road_width_class_default_pct": round(100.0 * tot.get("r_w2", 0) / r, 1),
        "road_width_from_lanes_pct": round(100.0 * tot.get("r_w1", 0) / r, 1),
        "mapped_barriers": tot.get("fe", 0),
        "mapped_objects": tot.get("ob", 0),
    }


def report_markdown(area, pct, sources, status):
    L = ["# %s - what is real, what is reconstructed" % area["name"], "",
         "Area: %d x %d m, chunks %s, local x %.0f..%.0f, z %.0f..%.0f." % (
             area["size_m"][0], area["size_m"][1], area["chunks"], area["local_rect_m"]["x0"], area["local_rect_m"]["x1"],
             area["local_rect_m"]["z0"], area["local_rect_m"]["z1"]), "",
         "Why this area: " + area["why"] + ".", "",
         "## Numbers (from the converted chunks)", ""]
    for k, v in pct.items():
        L.append("- %s: %s" % (k.replace("_", " "), v))
    L += ["", "## Layer by layer", "", "| layer | real | reconstructed (approximate) | would be replaced by |", "|---|---|---|---|"]
    for _k, title, real, approx, src in LAYERS:
        L.append("| %s | %s | %s | %s |" % (title, real, approx, src))
    L += ["", "## Sources", "", "| source | status | licence | commercial use |", "|---|---|---|---|"]
    for s in sources:
        L.append("| %s | %s | %s | %s |" % (s["name"], status.get(s["id"], s.get("status", "")), s["licence"], s["commercial"]))
    L.append("")
    return "\n".join(L)


def manual_downloads(area, sources):
    c = area["corners"]
    L = ["# Files to download by hand for %s" % area["name"], "",
         "The build machine could not reach these hosts (the network policy of the environment refuses them), so the files "
         "have to be fetched elsewhere and put into `source/twin/<source id>/` (the folder is not part of the game).",
         "", "## The area", "",
         "- local frame (m, x east, z south, origin 40.1315 N, -75.012 E): x %.0f..%.0f, z %.0f..%.0f" % (
             area["local_rect_m"]["x0"], area["local_rect_m"]["x1"], area["local_rect_m"]["z0"], area["local_rect_m"]["z1"]),
         "- WGS84 (south, west, north, east): %s" % ", ".join("%.6f" % v for v in area["bbox_latlon_s_w_n_e"]),
         "- UTM 18N (EPSG:26918) E0 N0 E1 N1: %s" % ", ".join("%.1f" % v for v in area["bbox_utm18n_e0_n0_e1_n1"]),
         "- Pennsylvania South, US feet (EPSG:2272) x0 y0 x1 y1: %s" % ", ".join("%.1f" % v for v in area["bbox_pa_south_ft_x0_y0_x1_y1"]),
         "", "| corner | lat | lon | UTM E | UTM N | SPCS x (ft) | SPCS y (ft) |", "|---|---|---|---|---|---|---|"]
    for k in ("NW", "NE", "SE", "SW"):
        v = c[k]
        L.append("| %s | %.7f | %.7f | %.2f | %.2f | %.1f | %.1f |" % (k, v["lat"], v["lon"], v["utm18_e"], v["utm18_n"], v["pa_south_ft_x"], v["pa_south_ft_y"]))
    L += ["", "## USGS LiDAR point cloud (public domain)", ""]
    for t in area["usgs_lpc_tiles"]:
        L.append("- `%s` -> `source/twin/usgs_3dep_lpc/`  https://rockyweb.usgs.gov/vdelivery/Datasets/Staged/Elevation/LPC/Projects/PA_17County_D24/PA_17Co_5_D24/LAZ/%s" % (t, t))
    L += ["", "(reading them: `pip install laspy lazrs numpy`)", "", "## City of Philadelphia data (licence to be read before shipping)", ""]
    for s in sources:
        if s["id"] in ("phl_footprints", "phl_3d", "phl_imagery", "phl_landcover"):
            L.append("- **%s**: %s" % (s["name"], s.get("page") or s["download"][0]))
            for d in s["download"]:
                L.append("  - %s" % d)
            if s.get("notes"):
                L.append("  - note: %s" % s["notes"])
    L += ["", "For the imagery and the land cover use the EPSG:2272 box above to pick the tile(s) from the tile index "
          "(the 2022 and 2023 tile indexes are on PASDA next to the TIFFs).", ""]
    return "\n".join(L)
