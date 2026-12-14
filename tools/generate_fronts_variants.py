"""Generate Fronts V2 map options: ridges, hills, ravines and thick woodlines round the fixed Fronts skeleton.

Blue's half (x < 1415 m) is generated and mirrored for Red (x' = 2830 - x). Sites, hubs, roads, rails, export links,
the friendly corridors, capture points, resources and the rare-earth massifs keep their places; ground there is
flattened and kept clear of new woods. Per option it writes <name>.json (feature list, woods outlines, stats),
<name>_height.png (16-bit, 5 m/px, centimetres + 100 m) and <name>.png; contact_sheet.png adds the current map.
Run: python tools/generate_fronts_variants.py [out_dir]
"""
import json
import math
import random
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
MAP = json.loads((ROOT / "shared/two_site_map.json").read_text())
X0, X1, Y0, Y1 = -3585, 6415, -1250, 4750
MIRROR_X = 2830
RES = 5.0
W, H = int((X1 - X0) / RES), int((Y1 - Y0) / RES)
HALF = W // 2
X, Y = np.meshgrid(X0 + RES * (np.arange(HALF) + 0.5), Y0 + RES * (np.arange(H) + 0.5))

L, P = MAP["layout"], MAP["placement"]
EDIT, HUB = P["map_edit_20261126"], P["map_edit_20261127"]
BLUE_SITES = [s["center"] for s in L["sites"] if s["faction"] == "blue"]
CAPTURES = L["capture_points"]
BLUE_HUB = next(h["center"] for h in HUB["hubs"] if h["side"] == "blue")
CLEAR_LINES = [(c["line_m"], c["clear_m"]) for c in HUB["clear_lines"] if c["side"] == "blue"]
FORWARD = ("neutral_west_", "neutral_east_")
RESOURCES = [n["position_m"] for n in P["neutral_nodes"] if not n["id"].startswith(FORWARD)]
RESOURCES += [r["position_m"] for r in HUB["resources"] if r["side"] == "blue"]
MOUNTAINS = [m["proposed_mountain_extent_m"] for m in EDIT["mountains"]]
MOUNTAINS += [n["proposed_mountain_extent_m"] for n in P["neutral_nodes"]
              if n["kind"] == "rare_earth" and not n["id"].startswith(FORWARD)]
MOUNTAINS += [r["proposed_mountain_extent_m"] for r in HUB["resources"] if r["kind"] == "rare_earth"]


def smooth(edge0, edge1, v):
    t = np.clip((v - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def polyline_distance(line):
    """Distance from every grid cell to the polyline, and the arc-length fraction of the nearest point."""
    best = np.full(X.shape, np.inf)
    along = np.zeros(X.shape)
    total = sum(math.dist(a, b) for a, b in zip(line, line[1:]))
    acc = 0.0
    for (ax, ay), (bx, by) in zip(line, line[1:]):
        dx, dy = bx - ax, by - ay
        length = math.hypot(dx, dy)
        t = np.clip(((X - ax) * dx + (Y - ay) * dy) / max(length * length, 1e-9), 0, 1)
        d = np.hypot(X - ax - t * dx, Y - ay - t * dy)
        closer = d < best
        best = np.where(closer, d, best)
        along = np.where(closer, (acc + t * length) / total, along)
        acc += length
    return best, along


def meander(points, rng, wiggle, step=40.0):
    """Subdivide control points and push them sideways with a smoothed random walk."""
    out = []
    for (ax, ay), (bx, by) in zip(points, points[1:]):
        n = max(1, int(math.dist((ax, ay), (bx, by)) / step))
        out += [(ax + (bx - ax) * i / n, ay + (by - ay) * i / n) for i in range(n)]
    out.append(tuple(points[-1]))
    walk, v = [], 0.0
    for _ in out:
        v = 0.85 * v + rng.gauss(0, 1)
        walk.append(v)
    peak = max(1e-9, max(abs(w) for w in walk))
    result = []
    for i, (x, y) in enumerate(out):
        a, b = out[max(0, i - 1)], out[min(len(out) - 1, i + 1)]
        nx, ny = -(b[1] - a[1]), b[0] - a[0]
        norm = math.hypot(nx, ny) or 1.0
        taper = math.sin(math.pi * i / max(1, len(out) - 1)) ** 0.5
        s = wiggle * walk[i] / peak * taper
        result.append((x + nx / norm * s, y + ny / norm * s))
    return result


def value_noise(rng, cell, amplitude):
    """Bilinear random lattice: rolling ground. Mirrored later with the rest."""
    gx, gy = int((MIRROR_X / 2 - X0) / cell) + 3, int((Y1 - Y0) / cell) + 3
    lattice = np.array([[rng.uniform(-1, 1) for _ in range(gx)] for _ in range(gy)])
    fx, fy = (X - X0) / cell, (Y - Y0) / cell
    ix, iy = fx.astype(int), fy.astype(int)
    tx, ty = smooth(0, 1, fx - ix), smooth(0, 1, fy - iy)
    a = lattice[iy, ix] * (1 - tx) + lattice[iy, ix + 1] * tx
    b = lattice[iy + 1, ix] * (1 - tx) + lattice[iy + 1, ix + 1] * tx
    return amplitude * (a * (1 - ty) + b * ty)


def strip_polygon(line, rng, half_width, ragged=0.35):
    """A woodline: the polyline buffered by a ragged half width, as one outline."""
    left, right = [], []
    for i, (x, y) in enumerate(line):
        a, b = line[max(0, i - 1)], line[min(len(line) - 1, i + 1)]
        nx, ny = -(b[1] - a[1]), b[0] - a[0]
        norm = math.hypot(nx, ny) or 1.0
        nx, ny = nx / norm, ny / norm
        end = min(i, len(line) - 1 - i)
        w = half_width * (1 + rng.uniform(-ragged, ragged)) * min(1.0, 0.45 + 0.3 * end)
        left.append((x + nx * w * (1 + rng.uniform(-0.15, 0.15)), y + ny * w))
        right.append((x - nx * w * (1 + rng.uniform(-0.15, 0.15)), y - ny * w))
    return [[round(x, 1), round(y, 1)] for x, y in left + right[::-1]]


def blob_polygon(centre, radii, rng, angle=0.0, points=18):
    out = []
    for i in range(points):
        t = math.tau * i / points
        r = 1 + rng.uniform(-0.25, 0.2)
        px, py = math.cos(t) * radii[0] * r, math.sin(t) * radii[1] * r
        ca, sa = math.cos(angle), math.sin(angle)
        out.append([round(centre[0] + px * ca - py * sa, 1), round(centre[1] + px * sa + py * ca, 1)])
    return out


class Builder:
    """Collects one option's Blue-half relief and woods."""

    def __init__(self, seed, noise_m):
        self.rng = random.Random(seed)
        self.noise = value_noise(self.rng, 700, noise_m) + value_noise(self.rng, 230, noise_m * 0.4)
        self.height = np.zeros(X.shape)  # ridges, hills and ravines only: what the game counts as Hills
        self.cut = np.zeros(X.shape, bool)
        self.features, self.woods = [], []

    def ridge(self, points, crest_m, sigma_m, saddles=(), wiggle=60.0, woods=None):
        """A sharp-crested spine with concave flanks and lateral spur ribs; saddles give passes."""
        line = meander(points, self.rng, wiggle)
        d, t = polyline_distance(line)
        crest = crest_m * smooth(0, 0.10, t) * smooth(0, 0.10, 1 - t)
        # Serrated crest undulation along the spine so the ridgeline has distinct craggy knuckles.
        crest *= 0.90 + 0.18 * (1.0 - np.abs(np.sin(t * 21.0 + 0.4)))
        for at, depth in saddles:
            crest *= 1 - depth * np.exp(-((t - at) / 0.05) ** 2)
        # Non-zero gradient at d=0 gives a crisp V-crest (/\) instead of a flat-topped Gaussian blob.
        flank = np.exp(-d / (sigma_m * 0.82)) * (1.0 - smooth(sigma_m * 1.3, sigma_m * 2.3, d))
        spurs = 1.0 + 0.24 * (0.55 - np.abs(np.sin(t * 28.0 + 0.9))) * smooth(14.0, 55.0, d) * (1.0 - smooth(120.0, 230.0, d))
        self.height += crest * flank * spurs
        self.features.append({"kind": "ridge", "line_m": [[round(x), round(y)] for x, y in line],
                              "crest_m": crest_m, "sigma_m": sigma_m, "saddles": [list(s) for s in saddles]})
        if woods:  # (side offset in metres, half width): a woodline on the forward or reverse slope
            for offset, half_width in woods:
                shifted = [(x + offset, y) for x, y in line[3:-3]]
                self.woods.append(strip_polygon(shifted, self.rng, half_width))

    def hill(self, centre, radii, height_m, angle=0.0, wooded=False):
        ca, sa = math.cos(angle), math.sin(angle)
        u = ((X - centre[0]) * ca + (Y - centre[1]) * sa) / radii[0]
        v = (-(X - centre[0]) * sa + (Y - centre[1]) * ca) / radii[1]
        theta = np.arctan2(v, u)
        # Irregular multi-spur hill footprint and elongated sharp spine instead of a round cosine dome.
        lobe = 1.0 - 0.14 * np.abs(np.sin(theta * 3.0 + angle * 1.7)) + 0.08 * np.cos(theta * 5.0 - angle)
        r = np.sqrt(u * u + v * v) / np.maximum(lobe, 0.65)
        spine_d = np.hypot(np.maximum(0.0, np.abs(u) - 0.36) / 0.64, np.abs(v + 0.08 * np.sin(u * 4.0)) / 0.88)
        ribs = 1.0 + 0.18 * (0.5 - np.abs(np.sin(theta * 6.0 + 0.5))) * smooth(0.12, 0.45, spine_d)
        profile = np.clip(1.0 - spine_d, 0.0, 1.0) ** 1.15 * (1.0 - smooth(0.55, 1.0, r))
        self.height += np.where(r < 1.0, height_m * np.clip(profile * ribs, 0.0, 1.12), 0.0)
        self.features.append({"kind": "hill", "center_m": list(centre), "radii_m": list(radii),
                              "height_m": height_m, "angle": round(angle, 3)})
        if wooded:
            self.woods.append(blob_polygon(centre, (radii[0] * 0.55, radii[1] * 0.55), self.rng, angle))

    def ravine(self, points, depth_m, floor_m=12.0, wall_m=28.0, fords=(), rim_woods=0.0):
        """A steep-sided cut. Fords (along fractions) shallow it to a crossing; protected ground fills it too."""
        line = meander(points, self.rng, 90.0, step=30.0)
        d, t = polyline_distance(line)
        depth = depth_m * smooth(0, 0.08, t) * smooth(0, 0.08, 1 - t)
        for at in fords:
            depth *= 1 - 0.9 * np.exp(-((t - at) / 0.025) ** 2)
        cut = depth * (1 - smooth(floor_m, floor_m + wall_m, d))
        self.height -= cut
        self.cut |= cut > 4.0
        self.features.append({"kind": "ravine", "line_m": [[round(x), round(y)] for x, y in line],
                              "depth_m": depth_m, "floor_m": floor_m, "wall_m": wall_m, "fords": list(fords)})
        if rim_woods:  # broken woods along both rims, gaps at the fords
            for side in (1, -1):
                start = 0
                cuts = [int(f * len(line)) for f in fords] + [len(line)]
                for stop in cuts:
                    segment = line[start + 3:stop - 3]
                    if len(segment) >= 4:
                        rim = []
                        for i, (x, y) in enumerate(segment):
                            a, b = segment[max(0, i - 1)], segment[min(len(segment) - 1, i + 1)]
                            nx, ny = -(b[1] - a[1]), b[0] - a[0]
                            norm = math.hypot(nx, ny) or 1.0
                            gap = floor_m + wall_m + rim_woods
                            rim.append((x + side * nx / norm * gap, y + side * ny / norm * gap))
                        self.woods.append(strip_polygon(rim, self.rng, rim_woods))
                    start = stop

    def berm(self, centre, length_m, height_m, width_m, angle=0.0):
        """A stepped reverse-slope berm: steep face toward the enemy (+x), a half-height firing shelf on the home side."""
        ca, sa = math.cos(angle), math.sin(angle)
        s = (X - centre[0]) * ca + (Y - centre[1]) * sa  # across, + toward the enemy
        u = -(X - centre[0]) * sa + (Y - centre[1]) * ca  # along
        ends = 1 - smooth(length_m * 0.35, length_m * 0.5, np.abs(u))
        back = 0.5 * smooth(-width_m, -width_m * 0.6, s) + 0.5 * smooth(-width_m * 0.35, -width_m * 0.1, s)
        self.height += height_m * ends * np.where(s > 0, 1 - smooth(0, width_m * 0.3, s), back)
        self.features.append({"kind": "berm", "center_m": [round(c) for c in centre], "length_m": round(length_m),
                              "height_m": round(height_m, 1), "width_m": round(width_m), "angle": round(angle, 3)})

    def draw(self, points, depth_m, floor_m=6.0, wall_m=16.0):
        """A shallow sunken lane: a covered approach that stays drivable (not marked as ravine)."""
        line = meander(points, self.rng, 25.0, step=30.0)
        d, t = polyline_distance(line)
        self.height -= depth_m * smooth(0, 0.12, t) * smooth(0, 0.12, 1 - t) * (1 - smooth(floor_m, floor_m + wall_m, d))
        self.features.append({"kind": "draw", "line_m": [[round(x), round(y)] for x, y in line],
                              "depth_m": round(depth_m, 1)})

    def woodline(self, points, half_width, wiggle=50.0):
        self.woods.append(strip_polygon(meander(points, self.rng, wiggle), self.rng, half_width))

    def copse(self, centre, radii, angle=0.0):
        self.woods.append(blob_polygon(centre, radii, self.rng, angle))


def protection(capture_height):
    """Weight (1 = untouched skeleton ground) and target height for flattening."""
    weight = np.zeros(X.shape)
    target = np.zeros(X.shape)

    def square(cx, cy, half, margin):
        d = np.maximum(np.abs(X - cx), np.abs(Y - cy)) - half
        return 1 - smooth(0, margin, d)

    for cx, cy in BLUE_SITES + [BLUE_HUB]:
        weight = np.maximum(weight, square(cx, cy, 300, 260))
    for e in EDIT["export_hubs"]:
        if e["site"].startswith("blue"):
            x0, y0, x1, y1 = e["extent_m"]
            weight = np.maximum(weight, square((x0 + x1) / 2, (y0 + y1) / 2, max(x1 - x0, y1 - y0) / 2, 220))
    lane = L["open_corridor_width"] / 2  # friendly corridor between a side's two bases
    corridor = np.maximum(np.abs(X - BLUE_SITES[0][0]) - lane, np.maximum(BLUE_SITES[0][1] - Y, Y - BLUE_SITES[1][1]))
    weight = np.maximum(weight, 1 - smooth(0, 140, corridor))
    for line, clear in CLEAR_LINES:
        d, _ = polyline_distance(line)
        weight = np.maximum(weight, 1 - smooth(clear + 20, clear + 160, d))
    for rx, ry in RESOURCES:
        weight = np.maximum(weight, 1 - smooth(70, 220, np.hypot(X - rx, Y - ry)))
    for cx, cy in CAPTURES:  # capture areas sit on a flat pad at the option's chosen height
        w = 1 - smooth(130, 330, np.hypot(X - cx, Y - cy))
        target = np.where(w > weight, capture_height, target)
        weight = np.maximum(weight, w)
    return weight, target


def micro_relief(b):
    """Tactical micro-relief over the forward approaches and between the capture lanes: 6-12 m knolls, low flanking
    ridgelets (60-140 m), stepped reverse-slope berms and 4-6 m sunken draws. Kept off unprotected ground near the
    lane centrelines so the ridge saddles stay passes; protection() still flattens bases, roads and pads."""
    rng = b.rng
    weight, _ = protection(0.0)
    taken = []

    def spot(spacing=150.0):
        for _ in range(2000):
            c = (rng.uniform(150, 1300), rng.uniform(-1100, 4600))
            row, col = int((c[1] - Y0) / RES), int((c[0] - X0) / RES)
            if (weight[row, col] < 0.05 and abs(b.height[row, col]) < 4.0  # open ground, not on a big ridge or ravine
                    and min(abs(c[1] - y) for _, y in CAPTURES) > 140
                    and not any(x0 - 150 < c[0] < x1 + 150 and y0 - 150 < c[1] < y1 + 150 for x0, y0, x1, y1 in MOUNTAINS)
                    and all(math.dist(c, p) > spacing for p in taken)):
                taken.append(c)
                return c
        raise RuntimeError("no room left for micro-relief")

    def span(half, spread):
        (cx, cy), a = spot(), rng.uniform(-spread, spread)  # roughly along the east-west line of advance
        return [(cx - half * math.cos(a), cy - half * math.sin(a)), (cx + half * math.cos(a), cy + half * math.sin(a))]

    for _ in range(12):
        b.hill(spot(), (rng.uniform(45, 90), rng.uniform(35, 70)), rng.uniform(6, 12), rng.uniform(0, math.pi))
        b.features[-1]["kind"] = "knoll"
    for _ in range(10):
        b.ridge(span(rng.uniform(30, 70), 0.5), rng.uniform(10.5, 13), rng.uniform(24, 32), wiggle=8)  # 10 m pooling shaves ~2 m
        b.features[-1]["kind"] = "ridgelet"
    for _ in range(8):
        b.berm(spot(), rng.uniform(80, 160), rng.uniform(4, 6), rng.uniform(40, 60), rng.uniform(-0.3, 0.3))
    for _ in range(6):
        b.draw(span(rng.uniform(80, 170), 0.35), rng.uniform(4, 6))
    # Rolling low swells and short spurs along the main combat routes (user, 2026-12-13): cover and dead ground
    # beside each capture lane, still off the lane centrelines so the passes stay open. Appended last so the
    # earlier features keep their random draws.
    ridge_mids = [((f["line_m"][0][0] + f["line_m"][-1][0]) / 2, (f["line_m"][0][1] + f["line_m"][-1][1]) / 2)
                  for f in b.features if f.get("kind") == "ridgelet"]  # Their 8 m rise is tested: keep new relief 220 m clear.

    def lane_spot(spacing=90.0):
        for _ in range(4000):
            c = (rng.uniform(150, 1300), rng.choice(CAPTURES)[1] + rng.uniform(-480, 480))
            row, col = int((c[1] - Y0) / RES), int((c[0] - X0) / RES)
            if (0 <= row < H and weight[row, col] < 0.05 and abs(b.height[row, col]) < 4.0
                    and min(abs(c[1] - y) for _, y in CAPTURES) > 120
                    and not any(x0 - 150 < c[0] < x1 + 150 and y0 - 150 < c[1] < y1 + 150 for x0, y0, x1, y1 in MOUNTAINS)
                    and all(math.dist(c, p) > 220.0 for p in ridge_mids)
                    and all(math.dist(c, p) > spacing for p in taken)):
                taken.append(c)
                return c
        raise RuntimeError("no room left for lane relief")

    for _ in range(16):
        b.hill(lane_spot(), (rng.uniform(55, 110), rng.uniform(40, 80)), rng.uniform(4, 9), rng.uniform(0, math.pi))
        b.features[-1]["kind"] = "knoll"
    for _ in range(8):
        (cx, cy), a = lane_spot(), rng.uniform(-1.2, 1.2)  # spurs jut off the line of advance at varied angles
        half = rng.uniform(40, 90)
        b.ridge([(cx - half * math.cos(a), cy - half * math.sin(a)), (cx + half * math.cos(a), cy + half * math.sin(a))],
                rng.uniform(10.5, 12.5), rng.uniform(22, 30), wiggle=8)
        b.features[-1]["kind"] = "spur"


def mountain_height():
    out = np.zeros(X.shape)
    for x0, y0, x1, y1 in MOUNTAINS:
        edge = np.minimum(np.minimum(X - x0, x1 - X), np.minimum(Y - y0, y1 - Y))
        ramp = 150.0 if x1 - x0 > 500 else 30.0
        out = np.maximum(out, np.where(edge > 0, smooth(0, ramp, edge) * 90.0, 0))
    return out


def mirror(a):
    return np.concatenate([a, a[:, ::-1]], axis=1)


def mirror_polygon(polygon):
    return [[round(MIRROR_X - x, 1), y] for x, y in reversed(polygon)]


# --- The three options. Blue faces east (+x); its bases sit at x = 0, the centre line at x = 1415. ---

def common_woods(b, thickness=1.0):
    """Forest blocks hugging the rare-earth massifs and the north and south map edges, as in the current Fronts."""
    for x0, y0, x1, y1 in MOUNTAINS[:4]:
        yc = (y0 + y1) / 2
        for side in (-1, 1):
            b.copse((800, yc + side * 270), (300 * thickness, 150 * thickness), b.rng.uniform(-0.3, 0.3))
    for y in (875, 2625):  # between the capture lanes, in front of the bases
        b.copse((400, y), (300 * thickness, 250 * thickness), b.rng.uniform(-0.4, 0.4))
    for y in (-1130, 4630):
        b.copse((-150, y), (450, 220 * thickness))
        b.copse((700, y), (400, 220 * thickness))


def ridgeback(seed=4101):
    """Long north-south ridges in front of each side's bases: reverse slopes to form up on, saddles to push through."""
    b = Builder(seed, 3.0)
    # Main forward ridge, crest about 700 m out, three passes that line up with the capture lanes.
    b.ridge([(640, -1150), (720, 600), (660, 1750), (740, 2900), (650, 4650)], 32, 120,
            saddles=[(0.2, 0.75), (0.5, 0.7), (0.8, 0.75)], woods=[(60, 85), (-170, 45)])
    # Spurs reaching from the ridge toward the central massifs: flanking cover between the lanes.
    for y0, y1 in ((-450, -420), (1250, 1245), (2250, 2255), (3950, 3945)):
        b.ridge([(780, y0 + 220), (950, y1)], 20, 70, wiggle=25)
    # A second, lower ridge behind the bases shields the rear strip.
    b.ridge([(-700, -1100), (-620, 900), (-720, 2600), (-640, 4600)], 22, 120, saddles=[(0.42, 0.6)],
            woods=[(-90, 70)])
    for c, r, h in (((-2300, 400), (300, 220), 18), ((-2200, 3100), (320, 240), 20), ((-1500, 1750), (260, 360), 14)):
        b.hill(c, r, h, wooded=True)
    # Thick woodlines across the approaches, broken at the passes.
    for y in (850, 2650):
        b.woodline([(150, y), (560, y + 40)], 85)
    b.woodline([(1000, 700), (1250, 900)], 75)
    b.woodline([(1000, 2800), (1250, 2600)], 75)
    b.ravine([(-1400, 4700), (-1250, 3900), (-1500, 3300)], 14, fords=(0.5,), rim_woods=40)
    b.ravine([(-1400, -1200), (-1250, -400), (-1500, 200)], 14, fords=(0.5,), rim_woods=40)
    common_woods(b)
    return b, 6.0  # capture pads on low knolls


def broken_valleys(seed=5202):
    """A ravine system: one north-south gorge across each front with three fords, gullies off it toward the centre."""
    b = Builder(seed, 2.5)
    b.ravine([(880, -1250), (900, 400), (820, 1750), (920, 3100), (870, 4750)], 18,
             fords=(0.21, 0.5, 0.79), rim_woods=70)  # fords on the capture lanes
    for (x0, y0), (x1, y1) in (((880, 900), (1290, 1050)), ((880, 2600), (1290, 2450)), ((280, 950), (640, 1300)),
                               ((280, 2550), (640, 2200))):
        b.ravine([(x0, y0), (x1, y1)], 12, floor_m=8, wall_m=22, rim_woods=45)
    # High ground both sides of the gorge: the near bank overwatches the fords, the far bank is the next objective.
    for c, r, h, a in (((520, -500), (220, 380), 22, 0.2), ((520, 1750), (200, 320), 20, 0.0),
                       ((520, 4000), (220, 380), 22, -0.2), ((1180, 400), (180, 260), 18, 0.4),
                       ((1180, 3100), (180, 260), 18, -0.4)):
        b.hill(c, r, h, a, wooded=h < 20)
    b.ridge([(-750, -900), (-650, 1000), (-800, 2900), (-680, 4400)], 24, 130, saddles=[(0.5, 0.65)],
            woods=[(-110, 70)])
    for c, r, h in (((-2500, 300), (260, 200), 16), ((-2500, 3200), (260, 200), 16)):
        b.hill(c, r, h, wooded=True)
    for y in (-950, 1750, 4450):
        b.woodline([(200, y), (650, y + 30)], 90)
    common_woods(b, 1.2)
    return b, 12.0  # capture pads raised above the fords


def bocage(seed=6303):
    """Rolling hills boxed by thick hedgerow woodlines; one ravine between each pair of capture lanes."""
    b = Builder(seed, 4.0)
    rng = b.rng
    for i in range(18):
        c = (rng.uniform(150, 1250), rng.uniform(-1100, 4600))
        if any(math.dist(c, p) < 420 for p in BLUE_SITES + CAPTURES):
            continue
        b.hill(c, (rng.uniform(160, 280), rng.uniform(130, 230)), rng.uniform(14, 28), rng.uniform(0, math.pi))
    for i in range(6):
        b.hill((rng.uniform(-3300, -900), rng.uniform(-1000, 4500)), (rng.uniform(220, 380), rng.uniform(180, 300)),
               rng.uniform(10, 20), rng.uniform(0, math.pi), wooded=True)
    for y in (875, 2625):  # ravines between lanes, running out to the centre
        b.ravine([(300, y + 80), (900, y - 40), (1415, y)], 14, fords=(0.45,), rim_woods=40)
    # Hedgerow grid: long thick woodlines, gaps left for vehicles.
    for x in (300, 620, 1000):
        for y0, y1 in ((-1150, -350), (350, 1350), (2150, 3150), (3850, 4650)):
            if rng.random() < 0.85:
                b.woodline([(x + rng.uniform(-40, 40), y0), (x + rng.uniform(-40, 40), y1)], rng.uniform(55, 80))
    for y in (-700, 500, 1250, 2250, 3000, 4200):
        b.woodline([(150, y), (560, y + rng.uniform(-60, 60))], rng.uniform(50, 75))
        b.woodline([(720, y + 60), (1180, y + rng.uniform(-40, 100))], rng.uniform(50, 75))
    b.ridge([(-700, -1100), (-620, 4600)], 18, 140, saddles=[(0.25, 0.7), (0.75, 0.7)], woods=[(-110, 70)])
    common_woods(b, 0.8)
    return b, 8.0


OPTIONS = {"A_ridgeback": ridgeback, "B_broken_valleys": broken_valleys, "C_bocage": bocage}


# --- Rendering. ---

def to_px(x, y):
    return ((x - X0) / RES, (y - Y0) / RES)


def wood_mask(polygons):
    image = Image.new("L", (W, H), 0)
    draw = ImageDraw.Draw(image)
    for polygon in polygons:
        if len(polygon) >= 3:
            draw.polygon([to_px(x, y) for x, y in polygon], fill=255)
    return np.array(image) > 0


def skeleton_clear():
    """Where the game clears drawn woods (two_site_map.gd _in_drawn_woods), plus the capture pads."""
    weight, _ = protection(0.0)
    return mirror(weight > 0.97)


def render(height, woods, ravine, title, path):
    gy, gx = np.gradient(height, RES)
    slope = np.degrees(np.arctan(np.hypot(gx, gy)))
    shade = np.clip(0.55 + (-gx * 0.7 - gy * 0.7) * 1.6, 0.15, 1.0)  # light from the north-west
    t = np.clip((height + 20) / 70, 0, 1)[..., None]
    low, mid, high = np.array([150, 160, 110]), np.array([196, 186, 130]), np.array([170, 140, 105])
    colour = np.where(t < 0.4, low + (mid - low) * (t / 0.4), mid + (high - mid) * ((t - 0.4) / 0.6))
    colour = colour * shade[..., None]
    colour[ravine] = colour[ravine] * 0.55 + np.array([60, 80, 110]) * 0.45
    colour[slope > 25] *= 0.7
    canopy = np.where((np.indices(height.shape).sum(0) % 3) == 0, 0.85, 1.0)[..., None]
    colour = np.where(woods[..., None], np.array([40, 88, 46]) * canopy * shade[..., None] * 1.15, colour)
    band = np.floor(height / 5)
    contour = (band != np.roll(band, 1, 0)) | (band != np.roll(band, 1, 1))
    colour[contour & ~woods] *= 0.72
    image = Image.fromarray(np.clip(colour, 0, 255).astype(np.uint8))
    draw = ImageDraw.Draw(image)
    for road in HUB["roads_m"]:
        draw.line([to_px(*p) for p in road["line_m"]], fill=(110, 90, 70), width=4)
    for rail in HUB["rail_corridors_m"]:
        draw.line([to_px(*p) for p in rail["line_m"]], fill=(60, 60, 60), width=2)
    for site in L["sites"]:
        x, y = site["center"]
        colour_ = (60, 110, 220) if site["faction"] == "blue" else (210, 60, 50)
        draw.rectangle([to_px(x - 300, y - 300), to_px(x + 300, y + 300)], outline=colour_, width=4)
    for h in HUB["hubs"]:
        x, y = h["center"]
        colour_ = (60, 110, 220) if h["side"] == "blue" else (210, 60, 50)
        draw.rectangle([to_px(x - 300, y - 300), to_px(x + 300, y + 300)], outline=colour_, width=4)
    for x, y in CAPTURES:
        draw.ellipse([to_px(x - 60, y - 60), to_px(x + 60, y + 60)], outline=(255, 220, 40), width=5)
    for x0, y0, x1, y1 in MOUNTAINS + [[MIRROR_X - m[2], m[1], MIRROR_X - m[0], m[3]] for m in MOUNTAINS
                                       if m[0] < -1585]:
        draw.rectangle([to_px(x0, y0), to_px(x1, y1)], outline=(80, 70, 60), width=2)
    draw.rectangle([0, 0, 760, 48], fill=(20, 20, 20))
    draw.text((12, 10), title, fill=(240, 240, 240), font_size=30)
    image.save(path)
    return image


def stats(height, woods, ravine):
    gy, gx = np.gradient(height, RES)
    slope = np.degrees(np.arctan(np.hypot(gx, gy)))
    front = np.zeros(height.shape, bool)
    front[:, int((-300 - X0) / RES):int((3130 - X0) / RES)] = True  # between the two sides' base lines
    open_ground = ~ravine & (mountain_height_full == 0)
    return {"relief_m": [round(float(height[mountain_height_full == 0].min()), 1),
                         round(float(height[mountain_height_full == 0].max()), 1)],
            "woods_front_pct": round(100 * float(woods[front].mean()), 1),
            "woods_all_pct": round(100 * float(woods.mean()), 1),
            "ravine_front_pct": round(100 * float(ravine[front].mean()), 1),
            "max_slope_outside_ravines_deg": round(float(slope[open_ground].max()), 1),
            "steeper_than_15deg_front_pct": round(100 * float((slope[front & open_ground] > 15).mean()), 1)}


def current_map():
    height = np.zeros(X.shape)
    for area in L["capture_area_terrain"]:
        for hill in area["hilltops"]:
            u = np.hypot((X - hill["center"][0]) / hill["radii"][0], (Y - hill["center"][1]) / hill["radii"][1])
            height = np.maximum(height, np.where(u < 1, 15 * (1 + np.cos(np.pi * np.minimum(u, 1))) / 2, 0))
    ellipses = [[[w["center"][0] + w["radii"][0] * math.cos(t), w["center"][1] + w["radii"][1] * math.sin(t)]
                 for t in np.linspace(0, math.tau, 32)] for a in L["capture_area_terrain"] for w in a["woodland_patches"]]
    return height, EDIT["woods_m"] + HUB["woods_m"] + ellipses


def main():
    global mountain_height_full
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "outputs/fronts-v2-maps-20261204"
    out.mkdir(parents=True, exist_ok=True)
    mountains = mountain_height()
    mountain_height_full = mirror(mountains)
    clear = skeleton_clear()
    rear_woods = [w for w in HUB["woods_m"] if w[0][0] < -1585]  # Blue's existing rear-strip woods stay
    images = []

    base_height, base_polys = current_map()
    base_height = np.maximum(mirror(base_height), mountain_height_full)
    base_woods = (wood_mask(base_polys) & ~clear) & (mountain_height_full == 0)
    images.append(render(base_height, base_woods, np.zeros(base_height.shape, bool), "Current Fronts",
                         out / "current.png"))
    summary = {"current": stats(base_height, base_woods, np.zeros(base_height.shape, bool))}

    for name, build in OPTIONS.items():
        builder, capture_height = build()
        micro_relief(builder)
        weight, target = protection(capture_height)
        half = (builder.noise + builder.height) * (1 - weight) + target * weight
        half = np.where(mountains > 0, np.maximum(half, mountains), half)
        height = mirror(half)
        ravine = mirror(builder.cut & (weight < 0.5))
        new_woods = builder.woods + [mirror_polygon(w) for w in builder.woods]
        woods = wood_mask(new_woods + rear_woods + [mirror_polygon(w) for w in rear_woods])
        woods &= ~clear & ~ravine & (mountain_height_full == 0)
        summary[name] = stats(height, woods, ravine)
        # Symmetry self-check: the map must be an exact left-right mirror.
        assert np.allclose(height, height[:, ::-1]) and (woods == woods[:, ::-1]).mean() > 0.995, name
        # Skeleton self-check: build clearings and capture pads stay flat.
        assert float(np.ptp(height[clear & (mountain_height_full == 0)])) <= capture_height + 0.5, name
        (out / f"{name}.json").write_text(json.dumps({
            "option": name, "mirror_x_m": MIRROR_X, "capture_pad_height_m": capture_height,
            "features_blue": builder.features, "woods_m": new_woods, "stats": summary[name]}, indent=1))
        Image.fromarray(np.clip((height + 100) * 100, 0, 65535).astype(np.uint16)).save(out / f"{name}_height.png")
        images.append(render(height, woods, ravine, name.replace("_", " "), out / f"{name}.png"))

    scale = 0.5
    tiles = [im.resize((int(W * scale), int(H * scale)), Image.LANCZOS) for im in images]
    sheet = Image.new("RGB", (tiles[0].width * 2 + 10, tiles[0].height * 2 + 10), (255, 255, 255))
    for i, tile in enumerate(tiles):
        sheet.paste(tile, ((i % 2) * (tile.width + 10), (i // 2) * (tile.height + 10)))
    sheet.save(out / "contact_sheet.png")
    (out / "summary.json").write_text(json.dumps(summary, indent=1))
    print(json.dumps(summary, indent=1))


def bake(name="A_ridgeback"):
    """Write the chosen option for the game: shared/fronts_terrain.json (grid header, woods) and .bin (10 m cells:
    float32 height without the massifs, which the game adds; then one byte each, 255 ravine else hill strength*254)."""
    builder, capture_height = OPTIONS[name]()
    first_micro = len(builder.features)
    micro_relief(builder)
    weight, target = protection(capture_height)
    height = mirror((builder.noise + builder.height) * (1 - weight) + target * weight)
    relief = mirror(builder.height * (1 - weight) + target * weight)
    ravine = mirror(builder.cut & (weight < 0.5))

    def pool(a):
        return a.reshape(H // 2, 2, W // 2, 2).mean(axis=(1, 3))

    hill = np.clip(pool(relief) / 15.0, 0, 1)  # full Hills strength at a 15 m rise, as the old domes
    kind = np.where(pool(ravine.astype(float)) >= 0.5, 255, np.round(hill * 254)).astype(np.uint8)
    cells = pool(height).astype("<f4")
    assert np.allclose(cells, cells[:, ::-1]) and (kind == kind[:, ::-1]).all()
    (ROOT / "shared/fronts_terrain.bin").write_bytes(cells.tobytes() + kind.tobytes())
    woods = builder.woods + [mirror_polygon(w) for w in builder.woods]
    (ROOT / "shared/fronts_terrain.json").write_text(json.dumps({
        "option": name, "cell_m": RES * 2, "size": [W // 2, H // 2], "capture_pad_height_m": capture_height,
        "micro_blue_m": builder.features[first_micro:], "woods_m": woods}, separators=(",", ":")))
    print(f"baked {name}: {W // 2}x{H // 2} cells, {len(woods)} woods, ravine cells {int((kind == 255).sum())}")


if __name__ == "__main__":
    bake() if "--bake" in sys.argv else main()
