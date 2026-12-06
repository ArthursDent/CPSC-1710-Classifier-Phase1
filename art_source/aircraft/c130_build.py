# C-130 Hercules (HC) build, 2026-12-06. Run in Blender after model_kit.py on a fresh c130.blend.
# Real size: 29.8 m long, 40.4 m span, 11.8 m tall. Nose -Y, ground Z=0, high wing, four 4-blade props.
# Pivots: HC_Prop1..4 (spin about the thrust axis, one looping clip), HC_Ramp (rear ramp hinge, positive
# X rotation lowers it; not animated), HC_JumpDoorL/R (paratrooper exit points, see paratrooper_kit_build.py).
import math
kit_begin("C130", "HC")
mat("Body", (0.34, 0.36, 0.35, 1))   # Overall grey; no camo (body_mats=[] at bake).
mat("Belly", (0.27, 0.29, 0.28, 1))

HULL = [(-14.9, 0.35, 2.55, 3.35, 2.5), (-14.3, 1.25, 1.6, 4.35, 2.5), (-13.2, 1.9, 1.15, 5.0, 2.8),
        (-11.8, 2.15, 1.0, 5.25, 3), (-10.0, 2.2, 1.0, 5.3, 3.2), (5.0, 2.2, 1.0, 5.3, 3.2),
        (8.0, 2.1, 2.0, 5.3, 3.0), (11.0, 1.6, 3.6, 5.3, 2.8), (13.5, 0.9, 4.6, 5.4, 2.5), (14.9, 0.3, 5.0, 5.4, 2)]
loft("HC_Hull", HULL, "Body", n=24)
loft("HC_Radome", [(-15.15, 0.4, 2.7, 3.2, 2), (-14.9, 0.75, 2.35, 3.55, 2.2), (-14.6, 0.95, 2.05, 3.85, 2.3)],
     "Belly", n=16)
# Flight-deck glazing: upper nose arc and side windows, 3 cm proud of the hull.
loft("HC_Windscreen", HULL[1:4], "Glass", n=24, segs=set(range(8, 16)), off=0.03, smooth=None)
for side in (-1, 1):
    s = "LR"[side > 0]
    for i, y in enumerate((-9.0, -4.0, 2.0)):
        box(f"HC_Window{s}{i}", (0.05, 0.45, 0.45), (side * 2.21, y, 3.6), "Glass")
    box(f"HC_JumpDoorFrame{s}", (0.05, 0.95, 1.9), (side * 2.21, 6.0, 2.25), "Dark")

# Main-gear sponsons along the lower fuselage, tandem wheels; twin nose wheels.
for side in (-1, 1):
    s = "LR"[side > 0]
    loft(f"HC_Sponson{s}", [(-4.2, 0.35, 0.95, 2.3, 3), (-3.4, 0.65, 0.7, 2.6, 3.5), (3.4, 0.65, 0.7, 2.6, 3.5),
                            (4.4, 0.35, 0.95, 2.3, 3)], "Belly", n=16, cx=side * 2.2)
    for k, y in enumerate((-1.2, 1.6)):
        cyl(f"HC_Wheel{s}{k}", 0.6, 0.38, (side * 2.25, y, 0.6), "X", "Track", segs=14)
    cyl(f"HC_NoseWheel{s}", 0.45, 0.25, (side * 0.3, -11.6, 0.45), "X", "Track", segs=12)
box("HC_NoseStrut", (0.2, 0.2, 0.7), (0, -11.6, 0.95), "Dark")


def wing(name, x0, x1, le0, te0, le1, te1, z0, z1, t0, t1, key="Body"):
    """Tapered slab from root (x0) to tip (x1): leading/trailing edge Y, centre Z and thickness at each end."""
    v = [(x0, le0, z0 - t0 / 2), (x0, te0, z0 - t0 / 4), (x1, te1, z1 - t1 / 4), (x1, le1, z1 - t1 / 2),
         (x0, le0, z0 + t0 / 2), (x0, te0, z0 + t0 / 4), (x1, te1, z1 + t1 / 4), (x1, le1, z1 + t1 / 2)]
    return poly(name, v, [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], key)


# High wing across the fuselage top, slight taper and dihedral; tail fin and tailplane.
for side in (-1, 1):
    s = "LR"[side > 0]
    wing(f"HC_Wing{s}", 0, side * 20.2, -3.0, 1.3, -1.4, 0.9, 5.55, 5.9, 0.6, 0.25)
    wing(f"HC_Tailplane{s}", 0, side * 8.0, 11.8, 14.6, 13.6, 14.9, 5.7, 5.7, 0.3, 0.14)
    box(f"HC_Flap{s}", (6.5, 0.6, 0.08), (side * 7.5, 1.2, 5.5), "Belly")
loft("HC_WingFairing", [(-3.4, 0.6, 5.0, 5.6, 2.5), (-2.4, 1.6, 5.0, 6.05, 3), (1.6, 1.6, 5.0, 6.0, 3),
                        (2.6, 0.6, 5.0, 5.6, 2.5)], "Body", n=16)
poly("HC_Fin", [(-0.18, 9.4, 5.2), (-0.18, 14.7, 5.2), (-0.09, 14.9, 11.8), (-0.09, 12.6, 11.8),
                (0.18, 9.4, 5.2), (0.18, 14.7, 5.2), (0.09, 14.9, 11.8), (0.09, 12.6, 11.8)],
     [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], "Body")
box("HC_FinCap", (0.2, 2.4, 0.15), (0, 13.75, 11.85), "Dark")

# Four nacelles with props; outboard pair slightly higher for the dihedral.
props = []
for i, x in enumerate((-10.2, -5.0, 5.0, 10.2)):
    z = 5.2 + abs(x) * 0.012
    loft(f"HC_Nacelle{i + 1}", [(-6.1, 0.42, z - 0.35, z + 0.35, 2.2), (-5.6, 0.62, z - 0.7, z + 0.5, 2.5),
                                (-2.8, 0.62, z - 0.8, z + 0.45, 2.5), (1.8, 0.45, z - 0.55, z + 0.35, 2.5),
                                (3.4, 0.15, z - 0.2, z + 0.15, 2)], "Body", n=16, cx=x)
    cyl(f"HC_Intake{i + 1}", 0.22, 0.4, (x, -5.6, z - 0.75), "Y", "Dark", segs=8)
    piv = empty(f"HC_Prop{i + 1}", (x, -6.35, z), rot=(math.pi / 2, 0, 0))
    piv.rotation_mode = "ZYX"           # local Z (the thrust axis after the tilt) spins first
    rotor(piv.name, piv, 4, 2.06, 0.34, root_r=0.32, thick=0.06, tip_chord=0.24)
    cyl(piv.name + "_Spinner", 0.36, 0.55, (0, 0, 0.1), "Z", "Dark", parent=piv, segs=12, radius2=0.08)
    props.append(piv)
for piv in props:
    spin(piv)                           # all four turn the same way, as on the real aircraft

# Rear ramp under the upswept tail, hinged at its forward edge; jump doors either side.
ramp = empty("HC_Ramp", (0, 7.7, 1.95))
plate("HC_RampDoor", [(-1.55, 0, 0), (1.55, 0, 0), (1.2, 3.6, 1.55), (-1.2, 3.6, 1.55)], 0.12, "Belly", ramp)
for side in (-1, 1):
    empty(f"HC_JumpDoor{'LR'[side > 0]}", (side * 2.25, 6.0, 2.0))
box("HC_Antenna", (0.06, 0.6, 0.35), (0, -6.0, 5.55), "Dark")
result = stats()
