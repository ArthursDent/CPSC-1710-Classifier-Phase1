"""Building helpers (art pass 2, 2026-11-21). Run after model_kit.py inside Blender.

Conventions: metres, ground Z=0, footprint centred on the origin, production bay / front face toward +Y (Blender).
With the usual 180 deg import turn, Blender +Y lands on the game's +Z (production_view.gd puts the bay at +Z).
Placeholder offsets from world/building_details.gd (Godot gx, gy, gz relative to the body centre, top = h/2) map to
Blender (-gx, gz, gy + h/2). One collection + <Unit>_Root as for units; bake with body_mats=[] (no camo).
"""


def hexc(h):
    """sRGB hex -> linear RGBA for Principled Base Color."""
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in c) + (1,)


def building_mats(wall_hex):
    mat("Body", hexc(wall_hex))       # spec.color walls
    mat("Trim", hexc("#a4a498"))      # light concrete coping, pilasters
    mat("Plinth", hexc("#555750"))
    mat("Rib", hexc("#656d61"))
    mat("Parapet", hexc("#757a71"))
    mat("Dark", hexc("#2b2f2c"))
    mat("Steel", hexc("#8e949a"))
    mat("Glass", hexc("#1d2a33"))
    mat("Hazard", hexc("#d9a521"))


def shell(P, sx, sy, h, ribs=3, parapet=True):
    """Walls plus the placeholder's architectural finish: plinth, coping, recessed dark roof, parapet,
    corner pilasters and side ribs. Returns the roof level (top of the coping)."""
    box(f"{P}_Walls", (sx, sy, h), (0, 0, h / 2), "Body")
    box(f"{P}_Plinth", (sx + 0.35, sy + 0.35, 1.0), (0, 0, 0.5), "Plinth")
    box(f"{P}_Coping", (sx + 0.7, sy + 0.7, 0.55), (0, 0, h - 0.12), "Trim")
    if parapet:
        box(f"{P}_RoofDeck", (sx - 0.8, sy - 0.8, 0.18), (0, 0, h + 0.22), "Dark")
    for s in (-1, 1):
        if parapet:
            box(f"{P}_ParapetY{'NP'[s > 0]}", (sx + 0.8, 0.35, 0.65), (0, s * (sy / 2 + 0.12), h + 0.45), "Parapet")
            box(f"{P}_ParapetX{'NP'[s > 0]}", (0.35, sy + 0.8, 0.65), (s * (sx / 2 + 0.12), 0, h + 0.45), "Parapet")
        for e in (-1, 1):
            box(f"{P}_Pilaster{'NP'[s > 0]}{'NP'[e > 0]}", (0.55, 0.55, h), (s * (sx / 2 - 0.15), e * (sy / 2 - 0.15), h / 2),
                "Trim")
        for i in range(ribs):
            box(f"{P}_Rib{'NP'[s > 0]}{i}", (0.28, 0.22, h - 1.0), (s * (sx / 2 + 0.12), sy * (i - (ribs - 1) / 2) / ribs,
                                                                    h / 2), "Rib")
    return h + 0.15


def windows(P, sx, sy, count, z, w, hgt, span=0.8, face=1, tag="W"):
    """A row of framed dark windows on the front (+Y, face=1) or back (face=-1) wall."""
    sp = sx * span
    for i in range(count):
        x = -sp / 2 + sp * (i + 0.5) / count
        box(f"{P}_{tag}Frame{i}", (w + 0.45, 0.3, hgt + 0.4), (x, face * (sy / 2 + 0.16), z), "Steel")
        box(f"{P}_{tag}Glass{i}", (w, 0.35, hgt), (x, face * (sy / 2 + 0.3), z), "Glass")


def side_windows(P, sx, sy, z, tag="S"):
    for s in (-1, 1):
        for i in range(3):
            y = (i - 1) * sy * 0.24
            box(f"{P}_{tag}Frame{'NP'[s > 0]}{i}", (0.25, 2.8, 2.3), (s * (sx / 2 + 0.18), y, z), "Steel")
            box(f"{P}_{tag}Glass{'NP'[s > 0]}{i}", (0.3, 2.3, 1.8), (s * (sx / 2 + 0.28), y, z), "Glass")


def roof_vent(P, at, size=(3.0, 2.5, 1.4), tag="Vent"):
    """Steel AC unit with dark louvre slats (size = x, y, z in Blender axes)."""
    box(f"{P}_{tag}", size, at, "Steel")
    for i in range(4):
        box(f"{P}_{tag}Slat{i}", (size[0] * 0.8, 0.16, 0.08),
            (at[0], at[1] + (i - 1.5) * size[1] / 5, at[2] + size[2] / 2 + 0.04), "Dark")


def bay_door(P, x, sy, w, hgt, ribs=4, tag="Bay", sill=True):
    """Roll-up door on the front wall with horizontal ribs and a hazard sill."""
    box(f"{P}_{tag}", (w, 0.4, hgt), (x, sy / 2 + 0.12, hgt / 2 + 0.3), "Dark")
    for i in range(ribs):
        box(f"{P}_{tag}Rib{i}", (w * 0.96, 0.12, 0.12), (x, sy / 2 + 0.36, 0.3 + hgt * (i + 1) / (ribs + 1)), "Steel")
    if sill:
        box(f"{P}_{tag}Sill", (w, 0.5, 0.5), (x, sy / 2 + 0.15, 0.6), "Hazard")


def gable(name, sx, sy, z0, rise, key="Roof", ridge="Y", overhang=0.6, cx=0.0, cy=0.0):
    """Pitched roof: ridge along Y (front-to-back, like the placeholder's PrismMesh) or X."""
    hx, hy = sx / 2 + overhang, sy / 2 + overhang
    if ridge == "Y":
        v = [(-hx, -hy, z0), (hx, -hy, z0), (0, -hy, z0 + rise), (-hx, hy, z0), (hx, hy, z0), (0, hy, z0 + rise)]
    else:
        v = [(-hx, -hy, z0), (-hx, hy, z0), (-hx, 0, z0 + rise), (hx, -hy, z0), (hx, hy, z0), (hx, 0, z0 + rise)]
    v = [(x + cx, y + cy, z) for x, y, z in v]
    f = [(0, 1, 2), (5, 4, 3), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)]
    return poly(name, v, f, key)


def prism_y(name, profile, y0, y1, key="Body", parent=None):
    """Front-view profile [(x, z), ...] extruded along Y from y0 to y1: sawtooth teeth, arched hangar roofs, berms."""
    v = [(x, y0, z) for x, z in profile] + [(x, y1, z) for x, z in profile]
    n = len(profile)
    f = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))]
    f += [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    return poly(name, v, f, key, parent)


def arch(cx, half_w, z0, rise, segs=10):
    """Arc profile points (left to right) for prism_y: a hangar vault."""
    import math
    return [(cx - half_w * math.cos(math.pi * i / segs), z0 + rise * math.sin(math.pi * i / segs)) for i in range(segs + 1)]


def foundation_skirt(P, sx, sy, depth=3.5, pad_z=0.12):
    """Concrete slab + subterranean skirt so buildings sit flush on sloped terrain without a separate Godot BoxMesh."""
    mat("Foundation", hexc("#686963"))
    return box(f"{P}_FoundationSkirt", (sx + 0.6, sy + 0.6, depth + pad_z), (0, 0, pad_z - (depth + pad_z) / 2), "Foundation")


def building_pbr_textures(root_dir):
    """Load local CC0 Poly Haven concrete/stone and ambientCG steel textures for Cycles atlas baking."""
    import bpy
    def load(rel, non_color=False):
        p = root_dir + rel
        img = bpy.data.images.load(p, check_existing=True)
        if non_color:
            img.colorspace_settings.name = 'Non-Color'
        return img
    return {
        "concrete_diff": load("assets/third_party/polyhaven_rocks/stone_01/textures/stone_01_diff_1k.jpg"),
        "concrete_arm": load("assets/third_party/polyhaven_rocks/stone_01/textures/stone_01_arm_1k.jpg", non_color=True),
        "metal": load("assets/ui/steel/panel.png"),
    }
