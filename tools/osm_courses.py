#!/usr/bin/env python3
"""Turns OpenStreetMap golf course maps into Dimple's real-course holes.

    python3 tools/osm_courses.py fetch   # download each course's map into tools/osm/<key>.json (golf features only)
    python3 tools/osm_courses.py land    # elevation (USGS 3DEP via AWS Terrain Tiles) and trees (Meta/WRI canopy
                                         # height map) into tools/osm/<key>.dem.png/.dem.json and <key>.trees.json
                                         # (needs: pip install rasterio pillow numpy)
    python3 tools/osm_courses.py photo   # ground cover (grass, trees, desert, rock, houses) read from USDA NAIP aerial
                                         # photos (USGS National Map, or the newest year on Microsoft Planetary Computer) into tools/osm/<key>.cover.png/.cover.json
    python3 tools/osm_courses.py build   # write Sources/DivotCore/RealCourseData.swift and tools/osm/<key>.svg previews

Map data © OpenStreetMap contributors, available under the Open Database License (ODbL).
Elevation: AWS Terrain Tiles (USGS 3DEP and others, see github.com/tilezen/joerd/blob/master/docs/attribution.md).
Ground cover: USDA NAIP orthoimagery via the USGS National Map and Microsoft Planetary Computer (public domain).
Trees: High Resolution Canopy Height Maps by WRI and Meta (CC BY 4.0).
Holes keep their real shape, scaled down to Dimple's shorter shots. Greens, fairway width and hills stay
Dimple's own; bunkers and water are real, approximated by circles (the game's hazards are circles).
"""
import json, math, os, sys, time, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
OSM = os.path.join(HERE, "osm")
OUT = os.path.join(HERE, "..", "Sources", "DivotCore", "RealCourseData.swift")

# The courses. `osm` is the golf course's own way/relation; `holes` the refs played, in order.
COURSES = [
    # `holes`: every hole, in order (hole numbers 1, 2, ...). `nine`: the nine played when no choice is made.
    dict(key="goldmill", name="Gold Mill", city="Salt Lake City", theme="wasatch", osm=("way", 147995828),
         holes=[str(i) for i in range(1, 19)]),
    dict(key="bonnieville", name="Bonnieville", city="Salt Lake City", theme="wasatch", osm=("way", 33631463),
         holes=[str(i) for i in range(1, 19)]),
    # Dixie Red Hills is a nine-hole course.
    dict(key="pixieredhills", name="Pixie Red Hills", city="St. George", theme="redrock", osm=("way", 266602645),
         holes=[str(i) for i in range(1, 10)]),
    # OSM tags hole 9 as a par 3, but it is a 568-yard par 5 (the course is a par 73).
    dict(key="stgorge", name="St. Gorge", city="St. George", theme="redrock", osm=("relation", 3580118),
         holes=[str(i) for i in range(1, 19)], par={"9": 5}),
    dict(key="pillowcreek", name="Pillow Creek", city="Sandy", theme="wasatch", osm=("relation", 3580055),
         holes=[str(i) for i in range(1, 19)]),
    # White sand, like the real course's bunkers.
    dict(key="blackdessert", name="Black Dessert", city="Ivins", theme="redrock", osm=("way", 1180990815),
         holes=["Black Desert %d" % i for i in range(1, 19)], sand="white", photo="naip-latest"),   # the USGS mosaic predates the course
    # Sand Hollow has two courses mapped: the Championship 18 and the Links nine (also 1-9, ways skipped here).
    # The Championship back nine has the red cliff holes.
    dict(key="sandswallow", name="Sand Swallow", city="Hurricane", theme="redrock", osm=("relation", 3580189),
         holes=[str(i) for i in range(1, 19)], nine="back", cover_fix={7: 4},   # pale rock reads as houses
         skip_ways=set(range(1171329915, 1171329924))),
    # Famous courses. Wink names, like the Utah ones. The Peter Hay par-3 course next door also uses
    # refs 1-9 (ways skipped here).
    dict(key="pebblebreach", name="Pebble Breach", city="Carmel Bay", theme="coast", osm=("relation", 3741806),
         holes=[str(i) for i in range(1, 19)], nine="back", skip_ways=set(range(1065983040, 1065983050)), sea=True, sand="white"),   # Carmel Bay plays as water
    # The Stadium and Valley courses share refs 1-18: pick by name.
    dict(key="sawgrassisle", name="Sawgrass Isle", city="Ponte Vedra Beach", theme="lowcountry", osm=("relation", 1783123),
         holes=["Stadium %d" % i for i in range(1, 19)], nine="back", by_name=True, sand="white", lakes="near"),
]


def picked():
    """The courses named on the command line (all when none are)."""
    keys = sys.argv[2:]
    return [c for c in COURSES if not keys or c["key"] in keys]

SCALE = 0.75          # real yards -> Dimple yards
SIDE, BACK, PAST = 110, 75, 80   # drawn ground: yards beside the widest point, behind the tee, past the cup (Grid in WorldBuilder.swift)
TREES = 240           # most trees drawn per hole
GREEN_R = 12          # Dimple's green radius (Hole.greenRadius)
YD = 0.9144

KEEP_TAGS = ("golf", "natural", "water", "leisure")

# Filled by build(): each course's map projection and each hole's frame, for comparison drawings.
FRAMES = {}


def get(url):
    for i in range(6):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "dimple-course-builder/0.1"})
            return json.loads(urllib.request.urlopen(req, timeout=120).read())
        except Exception as e:  # flaky proxy: back off and retry
            print("retry", url, e, file=sys.stderr)
            time.sleep(5 * (i + 1))
    raise SystemExit("could not fetch " + url)


def fetch():
    os.makedirs(OSM, exist_ok=True)
    for c in picked():
        t, i = c["osm"]
        full = get(f"https://api.openstreetmap.org/api/0.6/{t}/{i}/full.json")["elements"]
        lat = [n["lat"] for n in full if n["type"] == "node"]
        lon = [n["lon"] for n in full if n["type"] == "node"]
        pad = 0.002
        m = get("https://api.openstreetmap.org/api/0.6/map.json?bbox=%.5f,%.5f,%.5f,%.5f"
                % (min(lon) - pad, min(lat) - pad, max(lon) + pad, max(lat) + pad))["elements"]
        nodes = {e["id"]: e for e in m if e["type"] == "node"}
        ways = []
        keepn = set()
        W = {e["id"]: e for e in m if e["type"] == "way"}

        def tags(tg):
            return {k: v for k, v in tg.items() if k.split(":")[0] in KEEP_TAGS or k in ("ref", "par", "landuse")}

        for e in m:
            tg = e.get("tags", {})
            if e["type"] == "way" and (tg.get("golf") or shape_kind(tg)):
                t2 = tags(tg)
                if c.get("by_name") and tg.get("golf") == "hole" and tg.get("name"):
                    t2["ref"] = tg["name"]   # holes picked by name: the name stands in for the ref
                ways.append({"id": e["id"], "tags": t2, "nodes": e["nodes"]})
                keepn.update(e["nodes"])
            if e["type"] == "relation" and tg.get("type") == "multipolygon" and shape_kind(tg):
                # Multipolygons (fairways, grass, woods drawn with holes in them): each outer ring as a way,
                # with the inner rings (the holes) that sit inside it.
                outer = [mm["ref"] for mm in e["members"] if mm["type"] == "way" and mm.get("role") != "inner"]
                inner = [mm["ref"] for mm in e["members"] if mm["type"] == "way" and mm.get("role") == "inner"]
                inn = [r for r in rings([W[i]["nodes"] for i in inner if i in W]) if r[0] == r[-1]]
                pt = lambda i: (nodes[i]["lon"], nodes[i]["lat"])
                for k, r in enumerate(rings([W[i]["nodes"] for i in outer if i in W])):
                    if r[0] == r[-1]:
                        ring = [pt(i) for i in r if i in nodes]
                        mine = [h for h in inn if h[0] in nodes and inside(pt(h[0]), ring)]
                        ways.append({"id": f"r{e['id']}.{k}", "tags": tags(tg), "nodes": r, "inner": mine})
                        keepn.update(r)
                        for h in mine: keepn.update(h)
        pins = [{"lat": n["lat"], "lon": n["lon"]} for n in nodes.values() if n.get("tags", {}).get("golf") == "pin"]
        trees = [[round(n["lat"], 7), round(n["lon"], 7)] for n in nodes.values() if n.get("tags", {}).get("natural") == "tree"]
        out = {"osm": f"{t}/{i}", "fetched": time.strftime("%Y-%m-%d"),
               "nodes": {str(k): [round(nodes[k]["lat"], 7), round(nodes[k]["lon"], 7)] for k in keepn if k in nodes},
               "ways": ways, "pins": pins, "trees": trees}
        with open(os.path.join(OSM, c["key"] + ".json"), "w") as f:
            json.dump(out, f, separators=(",", ":"))
        print(c["key"], len(ways), "ways", len(keepn), "nodes")


# ---------- land: elevation and trees ----------

TERRAIN = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
CHM = "/vsicurl/https://dataforgood-fb-data.s3.amazonaws.com/forests/v1/alsgedi_global_v6_float/chm/{tile}.tif"
DEM_Z = 15


def merc_px(lat, lon, z):
    """Global pixel coordinates (256-px tiles) of a point in Web Mercator at zoom z."""
    n = 256 * 2 ** z
    x = (lon + 180) / 360 * n
    y = (1 - math.log(math.tan(math.radians(lat)) + 1 / math.cos(math.radians(lat))) / math.pi) / 2 * n
    return x, y


def course_bounds(d, refs, pad=0.005):
    """The played holes' area, padded so every hole's whole drawn ground is inside."""
    ids = [n for w in d["ways"] if w["tags"].get("golf") == "hole" and w["tags"].get("ref") in refs for n in w["nodes"]]
    la = [d["nodes"][str(n)][0] for n in ids]; lo = [d["nodes"][str(n)][1] for n in ids]
    return min(la) - pad, min(lo) - pad, max(la) + pad, max(lo) + pad


def quadkey(lat, lon, z):
    x, y = merc_px(lat, lon, z)
    tx, ty = int(x // 256), int(y // 256)
    return "".join(str(((tx >> i) & 1) + 2 * ((ty >> i) & 1)) for i in range(z - 1, -1, -1))


def land():
    import io
    import numpy as np
    from PIL import Image
    import rasterio
    from rasterio.warp import transform_bounds
    from rasterio.windows import from_bounds
    os.environ.setdefault("GDAL_DISABLE_READDIR_ON_OPEN", "EMPTY_DIR")
    for c in picked():
        d = json.load(open(os.path.join(OSM, c["key"] + ".json")))
        s, w, nn, e = course_bounds(d, c["holes"])
        # Elevation: a mosaic of terrarium tiles, cropped to the course, stored as decimetres in a 16-bit PNG.
        x0, y1 = merc_px(s, w, DEM_Z); x1, y0 = merc_px(nn, e, DEM_Z)
        tx0, ty0, tx1, ty1 = int(x0 // 256), int(y0 // 256), int(x1 // 256), int(y1 // 256)
        mos = np.zeros(((ty1 - ty0 + 1) * 256, (tx1 - tx0 + 1) * 256), np.float32)
        for ty in range(ty0, ty1 + 1):
            for tx in range(tx0, tx1 + 1):
                for i in range(6):
                    try:
                        req = urllib.request.Request(TERRAIN.format(z=DEM_Z, x=tx, y=ty), headers={"User-Agent": "dimple-course-builder/0.1"})
                        img = np.asarray(Image.open(io.BytesIO(urllib.request.urlopen(req, timeout=60).read())).convert("RGB"), np.float32)
                        break
                    except Exception as ex:
                        print("retry tile", ex, file=sys.stderr); time.sleep(4 * (i + 1))
                else:
                    raise SystemExit("terrain tile failed")
                mos[(ty - ty0) * 256:(ty - ty0 + 1) * 256, (tx - tx0) * 256:(tx - tx0 + 1) * 256] = img[:, :, 0] * 256 + img[:, :, 1] + img[:, :, 2] / 256 - 32768
        cx0, cy0 = int(x0 - tx0 * 256), int(y0 - ty0 * 256)
        crop = mos[cy0:int(y1 - ty0 * 256) + 2, cx0:int(x1 - tx0 * 256) + 2]
        Image.fromarray(np.clip(crop * 10, 0, 65535).astype(np.uint16)).save(os.path.join(OSM, c["key"] + ".dem.png"))
        json.dump({"z": DEM_Z, "px0": tx0 * 256 + cx0, "py0": ty0 * 256 + cy0, "unit": "decimetres"},
                  open(os.path.join(OSM, c["key"] + ".dem.json"), "w"))
        # Trees: tree tops in the canopy height map (local highest points at least 4 m tall, ~6 m apart).
        tile = quadkey((s + nn) / 2, (w + e) / 2, 9)
        with rasterio.open(CHM.format(tile=tile)) as ds:
            b = transform_bounds("EPSG:4326", ds.crs, w, s, e, nn)
            win = from_bounds(*b, ds.transform)
            a = ds.read(1, window=win).astype(np.float32)
            tr = ds.window_transform(win)
        k = 5
        pad_a = np.pad(a, k // 2, mode="edge")
        mx = np.max(np.stack([pad_a[i:i + a.shape[0], j:j + a.shape[1]] for i in range(k) for j in range(k)]), axis=0)
        ys, xs = np.nonzero((a >= mx) & (a >= 4))
        order = np.argsort(-a[ys, xs])
        taken = []
        grid = {}
        for i in order:
            y, x = ys[i], xs[i]
            cell = (x // 5, y // 5)
            if any(math.hypot(x - qx, y - qy) < 5 for gx in (-1, 0, 1) for gy in (-1, 0, 1) for qx, qy in grid.get((cell[0] + gx, cell[1] + gy), [])):
                continue
            grid.setdefault(cell, []).append((x, y))
            mx_, my_ = tr * (x + 0.5, y + 0.5)
            lon = mx_ / 6378137 * 180 / math.pi
            lat = math.degrees(2 * math.atan(math.exp(my_ / 6378137)) - math.pi / 2)
            taken.append([round(lat, 7), round(lon, 7), int(a[y, x])])
        json.dump(taken, open(os.path.join(OSM, c["key"] + ".trees.json"), "w"), separators=(",", ":"))
        print(c["key"], "dem", crop.shape, "%.0f-%.0f m" % (crop.min(), crop.max()), "trees", len(taken), "tile", tile)


# ---------- ground cover from aerial photos ----------

PHOTO_Z = 17   # ~0.9 m a pixel in Utah
PHOTO = ("https://basemap.nationalmap.gov/arcgis/rest/services/USGSImageryOnly/MapServer/export?"
         "bbox={a},{b},{c},{d}&bboxSR=3857&imageSR=3857&size={w},{h}&format=jpg&f=image")
# Cover classes (RealCover in RealCourses.swift): 0 none, 1 grass, 2 dry grass/scrub, 3 trees,
# 4 desert, 5 red dirt, 6 dark rock, 7 houses and roads.
COVER_N = 8
DARK = {"lowcountry": 112}   # trees darker than this (brightest channel), per look


def cover_classes(a, dark=70):
    """Classes for each pixel of an RGB photo, by colour. `dark`: how dark green must be to count as trees
    (Florida's woods photograph lighter than Utah's)."""
    import numpy as np
    a = a.astype(np.float32)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    v = a.max(-1); sat = (v - a.min(-1)) / np.maximum(v, 1)
    exg = 2 * g - r - b                                   # "excess green": how much greener than grey
    c = np.full(r.shape, 7, np.uint8)                     # light grey: roofs, roads, concrete
    c[(r > b + 10) & (r >= g)] = 4                        # tan soil, sand, desert
    c[(r - g > 30) & (sat > 0.3)] = 5                     # red dirt
    c[(v < 115) & (exg <= 6)] = 6                         # dark grey: lava rock, shade
    c[(exg > 6) & (v < 200)] = 2                          # a little green: dry grass, scrub
    c[(exg > 22) & (v >= dark)] = 1                       # watered grass
    c[(exg > 6) & (v < dark)] = 3                         # dark green: trees
    return c


PC = "https://planetarycomputer.microsoft.com/api"


def naip_rgb(lat, lon):
    """RGB at each latitude/longitude from the newest USDA NAIP year covering the area (Microsoft Planetary Computer)."""
    import numpy as np
    import rasterio
    from rasterio.warp import transform
    from rasterio.windows import from_bounds
    os.environ.setdefault("GDAL_DISABLE_READDIR_ON_OPEN", "EMPTY_DIR")
    q = {"collections": ["naip"], "bbox": [float(lon.min()), float(lat.min()), float(lon.max()), float(lat.max())], "limit": 200}
    req = urllib.request.Request(PC + "/stac/v1/search", data=json.dumps(q).encode(), headers={"Content-Type": "application/json"})
    fs = json.load(urllib.request.urlopen(req, timeout=120))["features"]
    year = max(f["properties"]["datetime"][:4] for f in fs)
    tok = json.load(urllib.request.urlopen(PC + "/sas/v1/token/naip", timeout=60))["token"]
    out = np.zeros(lat.shape + (3,), np.uint8)
    for f in fs:
        if f["properties"]["datetime"][:4] != year: continue
        with rasterio.open("/vsicurl/" + f["assets"]["image"]["href"] + "?" + tok) as ds:
            xs, ys = transform("EPSG:4326", ds.crs, lon.ravel(), lat.ravel())
            xs = np.asarray(xs).reshape(lat.shape); ys = np.asarray(ys).reshape(lat.shape)
            l, b, r, t = ds.bounds
            m = (xs >= l) & (xs < r) & (ys > b) & (ys <= t)
            if not m.any(): continue
            win = from_bounds(xs[m].min() - 2, ys[m].min() - 2, xs[m].max() + 2, ys[m].max() + 2, ds.transform).round_offsets().round_lengths()
            a = ds.read([1, 2, 3], window=win, boundless=True)
            tr = ds.window_transform(win)
            col = ((xs - tr.c) / tr.a).astype(int); row = ((ys - tr.f) / tr.e).astype(int)
            ok = m & (col >= 0) & (col < a.shape[2]) & (row >= 0) & (row < a.shape[1])
            out[ok] = a[:, row[ok], col[ok]].T
    return out, year


def photo():
    import io
    import numpy as np
    from PIL import Image
    R = 6378137

    def m(x, y):   # global pixel -> Web Mercator metres
        n = 256 * 2 ** PHOTO_Z
        return x / n * 2 * math.pi * R - math.pi * R, math.pi * R - y / n * 2 * math.pi * R
    for c in picked():
        d = json.load(open(os.path.join(OSM, c["key"] + ".json")))
        s, w, nn, e = course_bounds(d, c["holes"])
        x0, y1 = merc_px(s, w, PHOTO_Z); x1, y0 = merc_px(nn, e, PHOTO_Z)
        x0, y0, x1, y1 = int(x0), int(y0), int(x1) + 1, int(y1) + 1
        W, H = x1 - x0, y1 - y0
        if c.get("photo") == "naip-latest":
            # Pixel centres of the course's Web Mercator grid as latitude/longitude, coloured from the newest NAIP year.
            n = 256 * 2 ** PHOTO_Z
            lon = (np.arange(x0, x1) + 0.5) / n * 360 - 180
            lat = np.degrees(np.arctan(np.sinh(np.pi * (1 - 2 * (np.arange(y0, y1) + 0.5) / n))))
            rgb, year = naip_rgb(*np.meshgrid(lat, lon, indexing="ij"))
            print(c["key"], "NAIP", year)
            cls = cover_classes(rgb, DARK.get(c["theme"], 70))
        else:   # the USGS National Map's NAIP mosaic: older in places, but evenly coloured
            cls = np.zeros((H, W), np.uint8)
            C = 2000
            for oy in range(0, H, C):
                for ox in range(0, W, C):
                    w_, h_ = min(C, W - ox), min(C, H - oy)
                    a, b = m(x0 + ox, y0 + oy + h_); cc, dd = m(x0 + ox + w_, y0 + oy)
                    url = PHOTO.format(a=a, b=b, c=cc, d=dd, w=w_, h=h_)
                    for i in range(6):
                        try:
                            req = urllib.request.Request(url, headers={"User-Agent": "dimple-course-builder/0.1"})
                            im = Image.open(io.BytesIO(urllib.request.urlopen(req, timeout=120).read())).convert("RGB")
                            break
                        except Exception as ex:
                            print("retry photo", ex, file=sys.stderr); time.sleep(4 * (i + 1))
                    else:
                        raise SystemExit("photo failed")
                    cls[oy:oy + h_, ox:ox + w_] = cover_classes(np.asarray(im), DARK.get(c["theme"], 70))
        # Smooth: count each class in 4x4-pixel cells, then over 5x5 cells (about 18 m). Mostly houses and
        # roads around a cell makes it all neighbourhood; otherwise the commonest class nearby wins.
        k = 4
        H2, W2 = H // k, W // k
        cnt = np.stack([(cls[:H2 * k, :W2 * k] == i).reshape(H2, k, W2, k).sum((1, 3)) for i in range(COVER_N)], -1).astype(np.float32)

        def box(a, r):
            p = np.pad(a, ((r, r), (r, r), (0, 0)), mode="edge").cumsum(0).cumsum(1)
            p = np.pad(p, ((1, 0), (1, 0), (0, 0)))
            n = 2 * r + 1
            return p[n:, n:] - p[:-n, n:] - p[n:, :-n] + p[:-n, :-n]
        near = box(cnt, 1)
        wide = box(cnt, 2)
        out = near.argmax(-1).astype(np.uint8)
        f = wide / wide.sum(-1, keepdims=True)
        # Neighbourhoods are a patchwork (roofs, yards, shade); golf grass and desert are even.
        patchy = (f[..., 7] > 0.1) & (f.max(-1) < 0.6) & (f[..., 3] + f[..., 6] + f[..., 7] > 0.25)
        if c["theme"] in ("redrock", "coast"):
            out[out == 7] = 4          # even pale ground in the desert (or a beach) is pale rock or sand, unless it's patchy
            out[patchy] = 7
            if c["theme"] == "coast":
                out[out == 6] = 3      # dark ground by the sea is cypress shade
        else:
            out[(f[..., 7] > 0.4) | patchy] = 7
            out[out == 6] = 3          # dark patches up north are deep shade under trees
            out[out == 2] = 1          # and the duller grass is mown rough and lawns, not dry grass
        for a, b in c.get("cover_fix", {}).items():
            out[out == a] = b
        for _ in range(2):   # tidy specks: each cell takes its neighbourhood's commonest class
            out = box(np.stack([(out == i) for i in range(COVER_N)], -1).astype(np.float32), 1).argmax(-1).astype(np.uint8)
        Image.fromarray(out).save(os.path.join(OSM, c["key"] + ".cover.png"))
        json.dump({"z": PHOTO_Z, "px0": x0, "py0": y0, "cell": k}, open(os.path.join(OSM, c["key"] + ".cover.json"), "w"))
        print(c["key"], "cover", out.shape, np.round(np.bincount(out.ravel(), minlength=COVER_N) / out.size, 2))


# ---------- shapes ----------

# Ground kinds Dimple plays, in priority order where they overlap (first wins). Same letters as RealShape.Kind.
KINDS = "gtbwfrxsk"   # green, tee, bunker, water, fairway, rough, woods, scrub, rock


def shape_kind(t):
    g, n, lu = t.get("golf"), t.get("natural"), t.get("landuse")
    if g == "green": return "g"
    if g == "tee": return "t"
    if g == "bunker": return "b"   # natural=sand is desert, not a bunker: it falls back to the outside ground
    if g in ("water_hazard", "lateral_water_hazard") or n == "water": return "w"
    if g == "fairway": return "f"
    if g == "rough" or lu == "grass": return "r"
    if n == "wood" or lu == "forest": return "x"
    if n == "scrub": return "s"
    if n == "bare_rock": return "k"
    return None


def rings(segs):
    """Joins way node lists end to end into closed rings."""
    segs = [list(s) for s in segs]
    out = []
    while segs:
        r = segs.pop(0)
        changed = True
        while r[0] != r[-1] and changed:
            changed = False
            for j, sg in enumerate(segs):
                if sg[0] == r[-1]: r += sg[1:]
                elif sg[-1] == r[-1]: r += sg[::-1][1:]
                elif sg[-1] == r[0]: r = sg + r[1:]
                elif sg[0] == r[0]: r = sg[::-1] + r[1:]
                else: continue
                segs.pop(j); changed = True; break
        out.append(r)
    return out


def clip(poly, x0, z0, x1, z1):
    """Sutherland-Hodgman: the part of a polygon inside a rectangle."""
    def cut(pts, inside, cross):
        out = []
        for i in range(len(pts)):
            a, b = pts[i - 1], pts[i]
            if inside(b):
                if not inside(a): out.append(cross(a, b))
                out.append(b)
            elif inside(a):
                out.append(cross(a, b))
        return out
    def lerpx(a, b, x): t = (x - a[0]) / (b[0] - a[0]); return (x, a[1] + (b[1] - a[1]) * t)
    def lerpz(a, b, z): t = (z - a[1]) / (b[1] - a[1]); return (a[0] + (b[0] - a[0]) * t, z)
    p = poly
    for inside, cross in ((lambda q: q[0] >= x0, lambda a, b: lerpx(a, b, x0)), (lambda q: q[0] <= x1, lambda a, b: lerpx(a, b, x1)),
                          (lambda q: q[1] >= z0, lambda a, b: lerpz(a, b, z0)), (lambda q: q[1] <= z1, lambda a, b: lerpz(a, b, z1))):
        if not p: break
        p = cut(p, inside, cross)
    return p


def simplify_ring(pts, tol):
    if len(pts) < 8: return pts
    k = max(range(len(pts)), key=lambda i: math.hypot(pts[i][0] - pts[0][0], pts[i][1] - pts[0][1]))
    a = simplify(pts[:k + 1], tol); b = simplify(pts[k:] + [pts[0]], tol)
    return a[:-1] + b[:-1]


# ---------- geometry ----------

def dist_seg(p, a, b):
    ex, ez = b[0] - a[0], b[1] - a[1]
    l2 = ex * ex + ez * ez or 1e-9
    t = max(0, min(1, ((p[0] - a[0]) * ex + (p[1] - a[1]) * ez) / l2))
    return math.hypot(p[0] - a[0] - ex * t, p[1] - a[1] - ez * t)


def dist_path(p, path):
    return min(dist_seg(p, path[i - 1], path[i]) for i in range(1, len(path)))


def simplify(pts, tol):
    if len(pts) < 3:
        return pts
    d = [dist_seg(p, pts[0], pts[-1]) for p in pts[1:-1]]
    k = max(range(len(d)), key=lambda i: d[i])
    if d[k] < tol:
        return [pts[0], pts[-1]]
    return simplify(pts[:k + 2], tol)[:-1] + simplify(pts[k + 1:], tol)


def inside(p, poly):
    x, z = p
    c = False
    for i in range(len(poly)):
        a, b = poly[i - 1], poly[i]
        if (a[1] > z) != (b[1] > z) and x < (b[0] - a[0]) * (z - a[1]) / (b[1] - a[1]) + a[0]:
            c = not c
    return c


def green_middle(poly):
    """A point well inside a green: the deepest spot on a 1-yard grid, so curved greens still get the cup on them."""
    xs = [p[0] for p in poly]; zs = [p[1] for p in poly]
    best, bd = None, -1
    x = min(xs)
    while x <= max(xs):
        z = min(zs)
        while z <= max(zs):
            if inside((x, z), poly):
                d = edge_dist((x, z), poly)
                if d > bd: best, bd = (x, z), d
            z += 1
        x += 1
    return best or (sum(xs) / len(xs), sum(zs) / len(zs))


def area(poly):
    return abs(sum(poly[i - 1][0] * poly[i][1] - poly[i][0] * poly[i - 1][1] for i in range(len(poly)))) / 2


def edge_dist(p, poly):
    return min(dist_seg(p, poly[i - 1], poly[i]) for i in range(len(poly)))


def circles(poly, step, max_n, min_r, rest=0.25):
    """Covers a polygon with a few circles: each time the biggest circle that fits, until most is covered."""
    xs = [p[0] for p in poly]; zs = [p[1] for p in poly]
    pts = []
    x = min(xs) + step / 2
    while x < max(xs):
        z = min(zs) + step / 2
        while z < max(zs):
            if inside((x, z), poly):
                pts.append(((x, z), edge_dist((x, z), poly)))
            z += step
        x += step
    if not pts:
        cx, cz = sum(xs) / len(xs), sum(zs) / len(zs)
        return [(cx, cz, max(min_r, (max(xs) - min(xs) + max(zs) - min(zs)) / 4))]
    total = len(pts)
    left = list(pts)
    out = []
    while left and len(out) < max_n and len(left) > total * rest:
        (c, r) = max(left, key=lambda q: q[1])
        r = max(r * 1.15, min_r)   # a little past the inscribed circle, so neighbours overlap like one bunker
        out.append((c[0], c[1], r))
        left = [q for q in left if math.hypot(q[0][0] - c[0], q[0][1] - c[1]) > r]
    return out


SEA_M = 1.3   # the height map has open sea flat at about 1.2 m


def sea_ponds(win, is_sea, cup, step=4.0, max_n=24):
    """The sea inside a hole's drawn ground as pond circles (game yards): each time the biggest circle that
    stays off the land, until nearly all the sea is covered. Circles stop at the shore, so the cliffs stay put."""
    import numpy as np
    xs = np.arange(win[0] + step / 2, win[2], step); zs = np.arange(win[1] + step / 2, win[3], step)
    X, Z = np.meshgrid(xs, zs)
    m = np.array([[is_sea(x, z) for x in xs] for z in zs])
    if m.sum() < 6:
        return []
    sea = np.stack([X[m], Z[m]], -1); land = np.stack([X[~m], Z[~m]], -1)
    if len(land):
        d = np.sqrt(((sea[:, None, :] - land[None, :, :]) ** 2).sum(-1)).min(1) - step / 2
    else:
        d = np.full(len(sea), 200.0)
    d = np.minimum(d, 70)
    out, left = [], np.ones(len(sea), bool)
    while left.sum() > len(sea) * 0.03 and len(out) < max_n:
        k = int(np.argmax(np.where(left, d, -1)))
        x, z, r = float(sea[k, 0]), float(sea[k, 1]), float(d[k])
        r = min(r, math.hypot(x - cup[0], z - cup[1]) - GREEN_R - 5, math.hypot(x, z) - 14)
        if r < 4:
            left[k] = False
            continue
        out.append((x, z, r))
        left &= np.hypot(sea[:, 0] - x, sea[:, 1] - z) > r + step / 2
    return out


# ---------- build ----------

def build():
    swift = []
    for c in COURSES:
        d = json.load(open(os.path.join(OSM, c["key"] + ".json")))
        N = d["nodes"]
        lat0 = sum(v[0] for v in N.values()) / len(N); lon0 = sum(v[1] for v in N.values()) / len(N)
        kx = math.cos(math.radians(lat0)) * 111320 / YD; kz = 110540 / YD
        FRAMES[c["key"]] = dict(lat0=lat0, lon0=lon0, kx=kx, kz=kz, holes={})

        def P(nid):
            la, lo = N[str(nid)]
            return ((lo - lon0) * kx, (la - lat0) * kz)   # x east, z north, in yards

        def PL(la, lo):
            return ((lo - lon0) * kx, (la - lat0) * kz)

        ways = d["ways"]
        holes = {}
        for w in ways:
            if w["tags"].get("golf") == "hole" and w["tags"].get("ref") in c["holes"]:
                if w["id"] in c.get("skip_ways", ()):
                    continue
                holes.setdefault(w["tags"]["ref"], w)
        missing = [h for h in c["holes"] if h not in holes]
        if missing:
            raise SystemExit(f"{c['key']}: holes not mapped: {missing}")
        pins = [PL(p["lat"], p["lon"]) for p in d["pins"]]
        greens = [[P(n) for n in w["nodes"] if str(n) in N] for w in ways if w["tags"].get("golf") == "green"]

        def polys(pred):
            out = []
            for w in ways:
                if pred(w["tags"]) and len(w["nodes"]) > 3 and w["nodes"][0] == w["nodes"][-1]:
                    pts = [P(n) for n in w["nodes"][:-1] if str(n) in N]
                    if len(pts) > 2:
                        out.append(pts)
            return out

        shapes = [(shape_kind(w["tags"]), [P(n) for n in w["nodes"][:-1] if str(n) in N]) for w in ways
                  if shape_kind(w["tags"]) and len(w["nodes"]) > 3 and w["nodes"][0] == w["nodes"][-1]]
        holes_in = [[[P(n) for n in r[:-1] if str(n) in N] for r in w.get("inner", [])] for w in ways
                    if shape_kind(w["tags"]) and len(w["nodes"]) > 3 and w["nodes"][0] == w["nodes"][-1]]
        trees = [PL(a, b) for a, b in d.get("trees", [])]
        bunkers = polys(lambda t: t.get("golf") == "bunker")
        cartpaths = [[P(n) for n in w["nodes"] if str(n) in N] for w in ways if w["tags"].get("golf") == "cartpath"]
        waters = polys(lambda t: t.get("golf") in ("water_hazard", "lateral_water_hazard") or t.get("natural") == "water")
        bunker_c = [circles(p, 1.2, 4, 3 / SCALE) for p in bunkers]
        water_c = [circles(p, 2, 24, 4 / SCALE, 0.05) for p in waters]

        # Elevation and canopy trees, if `land` has been run.
        dem = None
        if os.path.exists(os.path.join(OSM, c["key"] + ".dem.png")):
            from PIL import Image
            img = Image.open(os.path.join(OSM, c["key"] + ".dem.png"))
            dem_w, dem_h = img.size
            import numpy as np
            dem_v = np.asarray(img).ravel().tolist()
            dm = json.load(open(os.path.join(OSM, c["key"] + ".dem.json")))

            def elev(lat, lon):
                x, y = merc_px(lat, lon, dm["z"])
                x -= dm["px0"]; y -= dm["py0"]
                x = max(0, min(dem_w - 1.001, x)); y = max(0, min(dem_h - 1.001, y))
                i, j = int(x), int(y); fx, fy = x - i, y - j
                v = lambda a, b: dem_v[b * dem_w + a] / 10
                return (v(i, j) * (1 - fx) + v(i + 1, j) * fx) * (1 - fy) + (v(i, j + 1) * (1 - fx) + v(i + 1, j + 1) * fx) * fy
            dem = elev
        cover = None
        if os.path.exists(os.path.join(OSM, c["key"] + ".cover.png")):
            from PIL import Image
            import numpy as np
            cov = np.asarray(Image.open(os.path.join(OSM, c["key"] + ".cover.png")))
            cm = json.load(open(os.path.join(OSM, c["key"] + ".cover.json")))

            def cover(lat, lon):
                x, y = merc_px(lat, lon, cm["z"])
                i = int((x - cm["px0"]) / cm["cell"]); j = int((y - cm["py0"]) / cm["cell"])
                return int(cov[j, i]) if 0 <= j < cov.shape[0] and 0 <= i < cov.shape[1] else 0
        if c.get("sea") and dem and cover:
            photo_cover = cover

            def cover(lat, lon):   # the sea (flat at sea level in the height map) is class 0, drawn as open water
                return 0 if dem(lat, lon) < SEA_M else photo_cover(lat, lon)
        canopy = []
        if os.path.exists(os.path.join(OSM, c["key"] + ".trees.json")):
            canopy = [(PL(a, b), h) for a, b, h in json.load(open(os.path.join(OSM, c["key"] + ".trees.json")))]

        def latlon(p):
            return (lat0 + p[1] / kz, lon0 + p[0] / kx)

        all_paths = {}
        for ref, w in holes.items():
            all_paths[ref] = [P(n) for n in w["nodes"] if str(n) in N]

        out_holes = []
        svg = []
        for hi, ref in enumerate(c["holes"]):
            w = holes[ref]
            par = int(c.get("par", {}).get(ref) or w["tags"]["par"])
            path = all_paths[ref]
            # Finish at the pin if one is mapped on this green, else at the green's middle, else the way's end.
            end = path[-1]
            near = [p for p in pins if math.hypot(p[0] - end[0], p[1] - end[1]) < 30]
            g = [gp for gp in greens if inside(end, gp) or edge_dist(end, gp) < 12]
            if near:
                end = min(near, key=lambda p: math.hypot(p[0] - end[0], p[1] - end[1]))
            elif g:
                gp = min(g, key=lambda q: -1 if inside(end, q) else edge_dist(end, q))
                end = green_middle(gp)
            path = path[:-1] + [end]
            path = simplify(path, 6)
            while len(path) > 6:   # up to five legs (real doglegs and S-bends): drop the straightest bend
                k = min(range(1, len(path) - 1), key=lambda i: dist_seg(path[i], path[i - 1], path[i + 1]))
                path.pop(k)
            tee = path[0]
            dx, dz = end[0] - tee[0], end[1] - tee[1]
            L = math.hypot(dx, dz); ux, uz = dx / L, dz / L
            FRAMES[c["key"]]["holes"][ref] = dict(tee=tee, ux=ux, uz=uz)

            def T(p):   # real yards -> this hole's game frame: tee at 0, pin straight ahead (+z), x to the right
                px, pz = p[0] - tee[0], p[1] - tee[1]
                return ((px * uz - pz * ux) * SCALE, (px * ux + pz * uz) * SCALE)

            gpath = [T(p) for p in path]
            others = [all_paths[r] for r in all_paths if r != ref]

            def mine(x, z, r):
                dm = dist_path((x, z), path)
                if dm - r > 45:
                    return False
                return all(dm <= dist_path((x, z), o) + 15 for o in others)

            cup = gpath[-1]
            # The part of the real ground Dimple draws round this hole (the app's ground grid uses the same box).
            xs = [p[0] for p in gpath]; zs = [p[1] for p in gpath]
            m = max(abs(x) for x in xs)
            win = (-m - SIDE, -BACK, m + SIDE, max(zs) + PAST)
            # This hole's green, in the game frame: bunkers beside it keep their real spot, just off its edge.
            gpoly = None
            if g:
                gpoly = [T(p) for p in min(g, key=lambda q: -1 if inside(path[-1], q) else edge_dist(path[-1], q))]
            gb, gw = [], []
            for cs in bunker_c:
                if not any(mine(x, z, r) for x, z, r in cs):
                    continue
                for x, z, r in cs:
                    X, Z = T((x, z)); R = max(2.5, r * SCALE)
                    if gpoly:
                        if inside((X, Z), gpoly):
                            continue
                        R = min(R, edge_dist((X, Z), gpoly) + 1)   # the sand's lip touches the green, as on the real hole
                        if R < 1.5:
                            continue
                        if math.hypot(X - cup[0], Z - cup[1]) < R + 2:
                            continue
                    else:
                        dc = math.hypot(X - cup[0], Z - cup[1])
                        if dc < GREEN_R + R - 1:   # no mapped green: keep clear of Dimple's round one
                            k = (GREEN_R + R - 1) / max(dc, 0.1)
                            X, Z = cup[0] + (X - cup[0]) * k, cup[1] + (Z - cup[1]) * k
                    if math.hypot(X, Z) < 14 + R:
                        continue
                    gb.append((X, Z, R))
            for cs in water_c:
                # Every pond on the drawn ground plays as water, even one that belongs to a neighbouring hole.
                if not any(win[0] < T((x, z))[0] < win[2] and win[1] < T((x, z))[1] < win[3] for x, z, r in cs):
                    continue
                for x, z, r in cs:
                    X, Z = T((x, z)); R = r * SCALE
                    R = min(R, math.hypot(X - cup[0], Z - cup[1]) - GREEN_R - 5, math.hypot(X, Z) - 14)
                    # Far from play the lake is only drawn (the outline): fewer circles keep busy holes quick to load.
                    if c.get("lakes") == "near" and dist_path((X, Z), gpath) - R > 50:
                        continue
                    if R > 3:
                        gw.append((X, Z, R))
            def G(gx, gz):   # game frame -> real yards
                rx, rz = gx / SCALE, gz / SCALE
                return (tee[0] + rx * uz + rz * ux, tee[1] - rx * ux + rz * uz)
            if c.get("sea") and dem:
                gw += sea_ponds(win, lambda x, z: dem(*latlon(G(x, z))) < SEA_M, cup)
            # The real ground around this hole, clipped to the part Dimple draws.
            enc = []
            def ring(pts, box=win):
                q = clip([T(p) for p in pts], *box)
                if len(q) < 3: return None
                q = simplify_ring(q, 0.7)
                if len(q) < 3 or abs(sum(q[i-1][0]*q[i][1]-q[i][0]*q[i-1][1] for i in range(len(q)))) < 4: return None
                return " ".join(f"{n(x)},{n(z)}" for x, z in q)
            # Only this hole's own tee box: the one the tee is on, else the nearest.
            tees = [pts for kk, pts in shapes if kk == "t"]
            my_tee = min(tees, key=lambda q: 0 if inside(tee, q) else edge_dist(tee, q)) if tees else None
            for k in KINDS:
                for (kk, pts), hs in zip(shapes, holes_in):
                    if kk != k: continue
                    # Only this hole's own tee box: the others' rows of tee boxes look like stepping stones.
                    if k == "t" and (pts is not my_tee or not (inside(tee, pts) or edge_dist(tee, pts) < 8)): continue
                    q = ring(pts)
                    if not q: continue
                    if k == "t" and area([T(p) for p in pts]) > 80:
                        # A long tee complex (all the tee boxes as one strip) looms in front of the camera:
                        # draw just this tee's part of it.
                        q = ring(pts, (-5, -4, 5, 5))
                        if not q: continue
                    # Holes in the outline (a clearing in a wood, say) follow after "/": they show the ground below.
                    enc.append(k + "/".join([q] + [h for h in map(ring, hs) if h]))
                if k == "t" and not any(e[0] == "t" and inside((0, 0), [tuple(map(float, v.split(","))) for v in e[1:].split("/")[0].split(" ")]) for e in enc):
                    # The map has no tee box under this tee: paint a small one so the ball doesn't sit on bare ground.
                    enc.append("t" + " ".join(f"{n(x)},{n(z)}" for x, z in [(-5, -4), (5, -4), (5, 5), (-5, 5)]))
            # Cart paths, as lines (pieces inside the drawn ground).
            for cp in cartpaths:
                piece = []
                for p in [T(q) for q in cp] + [None]:
                    if p and win[0] < p[0] < win[2] and win[1] < p[1] < win[3]:
                        piece.append(p); continue
                    if len(piece) > 1:
                        piece = simplify(piece, 0.7)
                        enc.append("P" + " ".join(f"{n(x)},{n(z)}" for x, z in piece))
                    piece = []
            if canopy:
                # Tree tops from the canopy height map, kept off fairways, greens, tees, bunkers and water.
                clear = []
                for kk, pts in shapes:
                    if kk in "gtbwf":
                        q = clip([T(p) for p in pts], *win)
                        if len(q) > 2: clear.append(q)
                ct = []
                for p, h in canopy:
                    q = T(p)
                    if win[0] < q[0] < win[2] and win[1] < q[1] < win[3] and not any(inside(q, cp) for cp in clear):
                        ct.append((q, h))
                # The trees that line this hole first (nearest the line of play), then the tallest further out.
                near = [t for t in ct if dist_path(t[0], gpath) < 45]
                near.sort(key=lambda t: dist_path(t[0], gpath))
                far = sorted([t for t in ct if dist_path(t[0], gpath) >= 45], key=lambda t: -t[1])
                ct = (near + far)[:TREES]
                if ct: enc.append("U" + " ".join(f"{n(q[0])},{n(q[1])},{h}" for q, h in ct))
            else:
                tp = [T(p) for p in trees]
                tp = [p for p in tp if win[0] < p[0] < win[2] and win[1] < p[1] < win[3]]
                if tp: enc.append("T" + " ".join(f"{n(x)},{n(z)}" for x, z in tp))
            covers = ""
            if cover:
                # Ground cover from aerial photos on a 3-yard grid, for the ground no outline covers:
                # "x0,z0,step,nx,nz|" + base64 of runs along x, one byte each: class | (run - 1) << 3.
                import base64
                st = 3.0
                nx, nz = int((win[2] - win[0]) / st) + 1, int((win[3] - win[1]) / st) + 1
                vals = [cover(*latlon(G(win[0] + (i + 0.5) * st, win[1] + (j + 0.5) * st))) for j in range(nz) for i in range(nx)]
                rle = bytearray()
                k = 0
                while k < len(vals):
                    r = 1
                    while r < 32 and k + r < len(vals) and vals[k + r] == vals[k]: r += 1
                    rle.append(vals[k] | (r - 1) << 3); k += r
                covers = f"{n(win[0])},{n(win[1])},{n(st)},{nx},{nz}|" + base64.b64encode(bytes(rle)).decode()
            heights = ""
            if dem:
                # Real ground heights on a 5-yard grid in the hole's frame, scaled like the distances,
                # relative to the tee. "x0,z0,step,nx,nz|" + base64 of little-endian int16 in 1/20 yard.
                import base64, struct
                hx0, hx1, hz0, hz1, st = win[0] - 5, win[2] + 5, win[1] - 5, win[3] + 5, 5.0
                nx, nz = int((hx1 - hx0) / st) + 2, int((hz1 - hz0) / st) + 2

                e0 = dem(*latlon(tee))
                vals = []
                for j in range(nz):
                    for i in range(nx):
                        e = dem(*latlon(G(hx0 + i * st, hz0 + j * st)))
                        vals.append(max(-32000, min(32000, round((e - e0) / YD * SCALE * 20))))
                heights = f"{n(hx0)},{n(hz0)},{n(st)},{nx},{nz}|" + base64.b64encode(struct.pack("<%dh" % len(vals), *vals)).decode()
            real_len = sum(math.hypot(path[i][0] - path[i - 1][0], path[i][1] - path[i - 1][1]) for i in range(1, len(path)))
            # Where the hole sits on the course, for the surroundings (tools/vistas.py): the tee in the course's
            # yards (x east, z north), the direction to the pin, and the tee's height in metres.
            frame = "%.1f,%.1f,%.5f,%.5f,%.1f" % (tee[0], tee[1], ux, uz, dem(*latlon(tee)) if dem else 0)
            out_holes.append(dict(frame=frame, number=hi + 1, par=par, real=round(real_len), path=gpath, bunkers=gb, ponds=gw, shapes=";".join(enc), heights=heights, cover=covers, white=c.get("sand") == "white"))
            svg.append(hole_svg(ref, par, gpath, gb, gw))
        write_svg(c, svg)
        swift.append(course_swift(c, d["osm"], out_holes))
        print(c["key"], [(h["par"], h["real"], round(sum(math.hypot(h["path"][i][0] - h["path"][i - 1][0], h["path"][i][1] - h["path"][i - 1][1]) for i in range(1, len(h["path"])))), len(h["bunkers"]), len(h["ponds"])) for h in out_holes])
    with open(OUT, "w") as f:
        f.write("// Generated by tools/osm_courses.py from OpenStreetMap data. Do not edit by hand.\n"
                "// Map data © OpenStreetMap contributors, available under the Open Database License (ODbL).\n\n"
                "extension RealCourses {\n    static let data: [RealCourse] = [\n" + ",\n".join(swift) + ",\n    ]\n}\n")


def n(v):
    return ("%.1f" % v).replace("-0.0", "0.0")


def course_swift(c, osm, holes):
    hs = []
    for h in holes:
        path = ", ".join(f"({n(x)}, {n(z)})" for x, z in h["path"])
        b = ", ".join(f"({n(x)}, {n(z)}, {n(r)})" for x, z, r in h["bunkers"])
        p = ", ".join(f"({n(x)}, {n(z)}, {n(r)})" for x, z, r in h["ponds"])
        hs.append(f"            RealHole(number: {h['number']}, par: {h['par']}, realYards: {h['real']},\n"
                  f"                     path: [{path}],\n"
                  f"                     bunkers: [{b}],\n"
                  f"                     ponds: [{p}],\n"
                  f"                     shapes: \"{h['shapes']}\",\n"
                  f"                     heights: \"{h['heights']}\",\n"
                  f"                     cover: \"{h['cover']}\"" + (", whiteSand: true" if h["white"] else "")
                  + f", frame: \"{h['frame']}\")")
    return (f"        RealCourse(id: \"{c['key']}\", name: \"{c['name']}\", city: \"{c['city']}\", theme: \"{c['theme']}\", osm: \"{osm}\",\n"
            f"                   nine: .{c.get('nine', 'front')}, holes: [\n"
            + ",\n".join(hs) + ",\n        ])")


def hole_svg(ref, par, path, bunkers, ponds):
    xs = [p[0] for p in path] + [b[0] for b in bunkers + ponds]
    zs = [p[1] for p in path] + [b[1] for b in bunkers + ponds]
    lo, hi = min(xs) - 30, max(xs) + 30
    s = []
    for x, z, r in ponds:
        s.append(f'<circle cx="{x:.1f}" cy="{-z:.1f}" r="{r:.1f}" fill="#2d6f9a"/>')
    s.append('<polyline points="%s" fill="none" stroke="#78db6a" stroke-width="34" stroke-linecap="round" stroke-linejoin="round"/>'
             % " ".join(f"{x:.1f},{-z:.1f}" for x, z in path))
    for x, z, r in bunkers:
        s.append(f'<circle cx="{x:.1f}" cy="{-z:.1f}" r="{r:.1f}" fill="#ffe399" stroke="#2b2541" stroke-width="0.6"/>')
    cx, cz = path[-1]
    s.append(f'<circle cx="{cx:.1f}" cy="{-cz:.1f}" r="{GREEN_R}" fill="#a8f088" stroke="#2b2541"/>')
    s.append(f'<circle cx="0" cy="0" r="3" fill="#fff" stroke="#2b2541"/>')
    vb = (lo, -(max(zs) + 30), hi - lo, max(zs) - min(min(zs), 0) + 60)
    return vb, ref, par, "".join(s)


def write_svg(c, holes):
    cells = []
    W = 180
    for i, (vb, ref, par, body) in enumerate(holes):
        sc = min(W / vb[2], 420 / vb[3])
        cells.append(f'<g transform="translate({i * (W + 10) + 5},30)"><text x="0" y="-10" font-family="sans-serif" font-size="13">'
                     f'{ref} · par {par}</text><g transform="scale({sc:.4f}) translate({-vb[0]:.1f},{-vb[1]:.1f})">{body}</g></g>')
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{len(holes) * (W + 10)}" height="470" style="background:#4caa5c">'
           + "".join(cells) + "</svg>")
    with open(os.path.join(OSM, c["key"] + ".svg"), "w") as f:
        f.write(svg)


if __name__ == "__main__":
    {"fetch": fetch, "land": land, "photo": photo, "build": build}[sys.argv[1] if len(sys.argv) > 1 else "build"]()
