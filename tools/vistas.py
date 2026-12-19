"""Real surroundings for Dimple's real courses: the land, sea and buildings around each course.

    python3 tools/vistas.py [course keys...]

For each course in osm_courses.COURSES, writes into App/DailyDivot/Vistas/:
  vista-<key>.json      the course's frame, two height grids (near and far) and the buildings near it
  vista-<key>-near.jpg  aerial photo over the near grid (a few km round the course)
  vista-<key>-far.jpg   aerial photo over the far grid (about 45 km across), for the skyline

Grids are in the course's own yards (x east, z north, from the middle of its OpenStreetMap nodes, the same
origin tools/osm_courses.py uses for each hole's `frame`). Heights are metres above sea level.
The app lays them round each hole (WorldBuilder+Vista.swift), pulling the far land in so it fits inside
the sky while keeping how high it looks from the course.

Sources: elevation AWS Terrain Tiles (USGS 3DEP and others), photos USGS National Map (USDA NAIP and
others, public domain), buildings OpenStreetMap (ODbL) via the Overpass API.
"""
import io, json, math, os, sys, time, urllib.parse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import osm_courses as oc   # noqa: E402

OUT = os.path.join(HERE, "..", "App", "DailyDivot", "Vistas")
YD = oc.YD
NEAR_PAD = 1600      # metres of land round the course's holes in the near grid
NEAR_STEP = 25       # metres between near grid points
FAR_HALF = 24000     # metres from the course to the far grid's edge
FAR_STEP = 240       # metres between far grid points
BUILDINGS_MAX = 2500
PHOTO_4326 = ("https://basemap.nationalmap.gov/arcgis/rest/services/USGSImageryOnly/MapServer/export?"
              "bbox={w},{s},{e},{n}&bboxSR=4326&imageSR=4326&size={W},{H}&format=jpg&f=image")
OVERPASS = "https://overpass-api.de/api/interpreter"


def fetch(url, data=None, tries=6):
    for i in range(tries):
        try:
            req = urllib.request.Request(url, data=data, headers={"User-Agent": "dimple-course-builder/0.1"})
            return urllib.request.urlopen(req, timeout=180).read()
        except Exception as e:
            print("retry", url[:90], e, file=sys.stderr)
            time.sleep(5 * (i + 1))
    raise SystemExit("could not fetch " + url[:120])


class Terrain:
    """Heights (metres) from Terrarium tiles at one zoom, fetched as needed."""

    def __init__(self, z):
        self.z, self.tiles = z, {}

    def tile(self, tx, ty):
        import numpy as np
        from PIL import Image
        if (tx, ty) not in self.tiles:
            img = np.asarray(Image.open(io.BytesIO(fetch(oc.TERRAIN.format(z=self.z, x=tx, y=ty)))).convert("RGB"), np.float32)
            self.tiles[(tx, ty)] = img[:, :, 0] * 256 + img[:, :, 1] + img[:, :, 2] / 256 - 32768
        return self.tiles[(tx, ty)]

    def grid(self, lat, lon):
        """Heights at arrays of latitude/longitude (bilinear)."""
        import numpy as np
        n = 256 * 2 ** self.z
        x = (lon + 180) / 360 * n
        lr = np.radians(lat)
        y = (1 - np.log(np.tan(lr) + 1 / np.cos(lr)) / math.pi) / 2 * n
        out = np.zeros(lat.shape, np.float32)
        x0, y0 = np.floor(x - 0.5).astype(int), np.floor(y - 0.5).astype(int)
        fx, fy = (x - 0.5) - x0, (y - 0.5) - y0

        def at(px, py):
            v = np.zeros(px.shape, np.float32)
            tx, ty = px // 256, py // 256
            for key in set(zip(tx.ravel().tolist(), ty.ravel().tolist())):
                m = (tx == key[0]) & (ty == key[1])
                t = self.tile(*key)
                v[m] = t[py[m] - key[1] * 256, px[m] - key[0] * 256]
            return v
        out = (at(x0, y0) * (1 - fx) + at(x0 + 1, y0) * fx) * (1 - fy) + (at(x0, y0 + 1) * (1 - fx) + at(x0 + 1, y0 + 1) * fx) * fy
        return out


def photo(s, w, n, e, W, H):
    """An aerial photo over a latitude/longitude box, north up, linear in latitude and longitude,
    graded towards Dimple's look (a little more colour and contrast, fine speckle softened)."""
    from PIL import Image, ImageEnhance, ImageFilter
    C = 2000
    out = Image.new("RGB", (W, H))
    for oy in range(0, H, C):
        for ox in range(0, W, C):
            w_, h_ = min(C, W - ox), min(C, H - oy)
            a = w + (e - w) * ox / W; b = w + (e - w) * (ox + w_) / W
            top = n - (n - s) * oy / H; bot = n - (n - s) * (oy + h_) / H
            im = Image.open(io.BytesIO(fetch(PHOTO_4326.format(w=a, s=bot, e=b, n=top, W=w_, H=h_)))).convert("RGB")
            out.paste(im.resize((w_, h_)), (ox, oy))
    out = out.filter(ImageFilter.MedianFilter(3))
    out = ImageEnhance.Color(out).enhance(1.3)
    out = ImageEnhance.Contrast(out).enhance(1.08)
    return out


SEA_COLOR = {"coast": (42, 127, 168), "lowcountry": (45, 111, 154)}   # the game's own sea and lake blues


def sea_tint(img, terr, s, w, n, e, theme):
    """Paints the open sea in the game's blue so it matches the water on the holes: aerial photos show
    the deep sea near-black, and the far photos have no picture at all (white) well offshore.
    Sea = blank, or blue-ish dark water lying within a few metres of sea level (height tiles alone
    don't mark the sea reliably next to the shore)."""
    import numpy as np
    from PIL import Image, ImageFilter
    if theme not in SEA_COLOR:
        return img
    W, H = img.size
    w4, h4 = max(2, W // 4), max(2, H // 4)
    lat = n - (n - s) * (np.arange(h4) + 0.5) / h4
    lon = w + (e - w) * (np.arange(w4) + 0.5) / w4
    LON, LAT = np.meshgrid(lon, lat)
    low = Image.fromarray(((terr.grid(LAT, LON) < 4) * 255).astype(np.uint8)).resize((W, H), Image.BILINEAR)
    a = np.asarray(img, np.float32)
    r, g, b = a[:, :, 0], a[:, :, 1], a[:, :, 2]
    water = ((b > r + 6) & (b > g - 25) & (a.mean(2) < 150)) | (a.mean(2) < 55)
    m = (water & (np.asarray(low) > 127)) | (a.min(2) > 245)
    m = Image.fromarray((m * 255).astype(np.uint8)).filter(ImageFilter.MedianFilter(5)).filter(ImageFilter.GaussianBlur(1.5))
    m = np.asarray(m, np.float32)[:, :, None] / 255 * 0.82
    m = np.where((a.min(2) > 245)[:, :, None], 1.0, m)
    col = np.array(SEA_COLOR[theme], np.float32)
    # Keep a little of the photo's light and dark (swell, kelp, surf) under the blue, but not its overall
    # level, so different photo tiles and the blank sea all come out the same blue.
    lum = a.mean(2)
    local = np.asarray(Image.fromarray(np.clip(lum, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(12)), np.float32)
    tex = col * np.clip(1 + (lum - local) / 200, 0.85, 1.25)[:, :, None]
    tex = np.where((a.min(2) > 245)[:, :, None], col, tex)
    return Image.fromarray(np.clip(a * (1 - m) + tex * m, 0, 255).astype(np.uint8))


def buildings(s, w, n, e):
    q = f'[out:json][timeout:120];way["building"]({s},{w},{n},{e});out geom tags;'
    for i in range(5):
        try:
            d = json.loads(fetch(OVERPASS, data=urllib.parse.urlencode({"data": q}).encode(), tries=2))
            return d["elements"]
        except SystemExit:
            time.sleep(10 * (i + 1))
    print("no buildings (Overpass unavailable)", file=sys.stderr)
    return []


def main():
    import base64
    import numpy as np
    os.makedirs(OUT, exist_ok=True)
    near_t, far_t = Terrain(14), Terrain(11)
    keys = sys.argv[1:]
    for c in [c for c in oc.COURSES if not keys or c["key"] in keys]:
        d = json.load(open(os.path.join(oc.OSM, c["key"] + ".json")))
        N = d["nodes"]
        lat0 = sum(v[0] for v in N.values()) / len(N); lon0 = sum(v[1] for v in N.values()) / len(N)
        kx = math.cos(math.radians(lat0)) * 111320 / YD; kz = 110540 / YD   # yards per degree, as osm_courses.build
        s, w, nn, e = oc.course_bounds(d, c["holes"], pad=0)
        mlat, mlon = NEAR_PAD / 110540, NEAR_PAD / (111320 * math.cos(math.radians(lat0)))
        near = (s - mlat, w - mlon, nn + mlat, e + mlon)
        flat, flon = FAR_HALF / 110540, FAR_HALF / (111320 * math.cos(math.radians(lat0)))
        far = (lat0 - flat, lon0 - flon, lat0 + flat, lon0 + flon)
        out = {"key": c["key"], "lat0": lat0, "lon0": lon0, "credit": "Elevation: AWS Terrain Tiles (USGS 3DEP). Imagery: USGS National Map. Buildings: © OpenStreetMap contributors"}
        for name, box, step, terr, px in (("near", near, NEAR_STEP, near_t, 2.5), ("far", far, FAR_STEP, far_t, 45)):
            bs, bw, bn, be = box
            x0, x1 = (bw - lon0) * kx, (be - lon0) * kx
            z0, z1 = (bs - lat0) * kz, (bn - lat0) * kz
            st = step / YD
            nx, nz = int((x1 - x0) / st) + 1, int((z1 - z0) / st) + 1
            xs = x0 + np.arange(nx) * st; zs = z0 + np.arange(nz) * st
            X, Z = np.meshgrid(xs, zs)
            h = terr.grid(lat0 + Z / kz, lon0 + X / kx)
            h = np.maximum(h, -1)   # sea floor: the sea's surface
            vals = np.clip(np.round(h * 4), -32000, 32000).astype("<i2")
            # Photo over exactly the grid's box (the last row/column of points is its far edge).
            gs, gn = lat0 + z0 / kz, lat0 + (z0 + (nz - 1) * st) / kz
            gw, ge = lon0 + x0 / kx, lon0 + (x0 + (nx - 1) * st) / kx
            W = min(4096, int((ge - gw) * 111320 * math.cos(math.radians(lat0)) / px))
            H = min(4096, int((gn - gs) * 110540 / px))
            if name == "far":
                W = H = 1024
            img = sea_tint(photo(gs, gw, gn, ge, W, H), terr, gs, gw, gn, ge, c["theme"])
            img.save(os.path.join(OUT, f"vista-{c['key']}-{name}.jpg"), quality=80 if name == "far" else 74)
            out[name] = {"x0": round(x0, 1), "z0": round(z0, 1), "step": round(st, 3), "nx": nx, "nz": nz,
                         "heights": base64.b64encode(vals.tobytes()).decode()}
            print(c["key"], name, nx, "x", nz, "photo", W, "x", H, "heights %.0f-%.0f m" % (h.min(), h.max()))
        # Buildings round the holes (not the whole near box: the neighbourhoods behind the course are enough).
        bs_, bw_, bn_, be_ = oc.course_bounds(d, c["holes"], pad=0.006)
        bl = []
        for el in buildings(bs_, bw_, bn_, be_):
            g = el.get("geometry") or []
            if len(g) < 4:
                continue
            ring = [(round((p["lon"] - lon0) * kx, 1), round((p["lat"] - lat0) * kz, 1)) for p in g[:-1]]
            t = el.get("tags", {})
            try:
                hm = float(str(t.get("height", "")).replace("m", "").strip())
            except ValueError:
                hm = 3.2 * float(t.get("building:levels", 0) or 0) or (3.5 if t.get("building") in ("garage", "shed", "roof", "carport") else 7)
            hm = max(3, min(hm, 60))
            a = oc.area(ring)
            if a < 30:   # sheds and kiosks: too small to see
                continue
            bl.append([round(hm, 1)] + [v for p in ring for v in p])
        bl.sort(key=lambda b: -oc.area(list(zip(b[1::2], b[2::2]))))
        out["buildings"] = bl[:BUILDINGS_MAX]
        with open(os.path.join(OUT, f"vista-{c['key']}.json"), "w") as f:
            json.dump(out, f, separators=(",", ":"))
        print(c["key"], "buildings", len(out["buildings"]), "of", len(bl))


if __name__ == "__main__":
    main()
