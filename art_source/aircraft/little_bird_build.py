# MH-6 Little Bird (LB) build, 2026-12-06. Run in Blender after model_kit.py on a fresh little_bird.blend.
# Real size: ~7.5 m long (nose -Y, ground Z=0), 8.3 m 5-blade main rotor, ~2.7 m tall.
# Pivots: LB_MainRotor (5-blade, spins about Z), LB_TailRotor (2-blade, spins about X).
# Empties: LB_SeatL0..2, LB_SeatR0..2 (6 external troop bench seats).
import math

kit_begin("LittleBird", "LB")
mat("Body", (0.11, 0.12, 0.11, 1))   # Matte black-olive spec-ops paint
mat("Trim", (0.16, 0.17, 0.16, 1))   # Dark gunmetal accents

# Egg-shaped fuselage pod: nose at -2.25 m, tail boom junction at +1.45 m, belly at Z=0.72 m.
HULL = [
    (-2.25, 0.20, 1.05, 1.45, 2.2),
    (-1.95, 0.56, 0.80, 1.88, 2.4),
    (-1.40, 0.72, 0.72, 2.18, 2.6),
    (-0.45, 0.76, 0.72, 2.24, 2.8),
    (0.45,  0.72, 0.74, 2.20, 2.8),
    (1.10,  0.52, 0.90, 2.02, 2.5),
    (1.55,  0.26, 1.28, 1.82, 2.2),
]
loft("LB_Hull", HULL, "Body", n=24)

# Wrap-around bubble cockpit glazing proud of the nose/upper-front hull.
loft("LB_Canopy", HULL[0:3], "Glass", n=24, segs=set(range(6, 18)), off=0.025, smooth=None)
for side in (-1, 1):
    s = "LR"[side > 0]
    box(f"LB_DoorFrame{s}", (0.04, 0.85, 0.95), (side * 0.75, -0.45, 1.42), "Glass")
    # Twin external troop benches (3 seats per side = 6 personnel total).
    box(f"LB_Bench{s}", (0.36, 1.45, 0.06), (side * 0.96, -0.15, 0.84), "Dark")
    box(f"LB_BenchBack{s}", (0.04, 1.45, 0.24), (side * 0.78, -0.15, 0.98), "Dark")
    for k, y in enumerate((-0.65, -0.15, 0.35)):
        box(f"LB_BenchStrut{s}{k}", (0.34, 0.05, 0.05), (side * 0.92, y, 0.78), "Dark")
        empty(f"LB_Seat{s}{k}", (side * 0.98, y, 0.88))

# Nose FLIR / sensor turret & twin pitot/antennas.
cyl("LB_FLIR", 0.14, 0.20, (0.0, -2.18, 0.92), "Z", "Dark", segs=12)
box("LB_IntakeScoop", (0.38, 0.65, 0.22), (0.0, 0.45, 2.24), "Trim")
cyl("LB_Exhaust", 0.13, 0.28, (0.0, 1.48, 1.48), "Y", "Dark", segs=12)

# Skid landing gear (two skids + 4 angled cross-struts).
for side in (-1, 1):
    s = "LR"[side > 0]
    cyl(f"LB_Skid{s}", 0.045, 2.95, (side * 0.95, -0.35, 0.05), "Y", "Dark", segs=10)
    # Upturned skid toe.
    box(f"LB_SkidToe{s}", (0.08, 0.32, 0.08), (side * 0.95, -1.92, 0.14), "Dark", rot=(math.radians(-28), 0, 0))
    for k, y in enumerate((-1.15, 0.55)):
        box(f"LB_SkidStrut{s}{k}", (0.06, 0.08, 0.98), (side * 0.74, y, 0.48), "Dark",
            rot=(0, side * math.radians(-26), 0))

# Tapered tail boom + canted T-tail stabilizer + vertical fin + tail skid.
loft("LB_TailBoom", [
    (1.40, 0.24, 1.32, 1.78, 2.2),
    (2.80, 0.16, 1.42, 1.74, 2.2),
    (4.30, 0.11, 1.48, 1.72, 2.2),
    (5.15, 0.08, 1.50, 1.70, 2.2),
], "Body", n=16)

# Vertical tail fin (upper + lower ventral fin).
poly("LB_TailFin", [
    (-0.04, 4.55, 1.52), (-0.04, 5.20, 1.52), (-0.03, 5.45, 2.48), (-0.03, 4.95, 2.48),
    (0.04,  4.55, 1.52), (0.04,  5.20, 1.52), (0.03,  5.45, 2.48), (0.03,  4.95, 2.48),
], [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], "Body")
poly("LB_VentralFin", [
    (-0.03, 4.65, 1.52), (-0.03, 5.15, 1.52), (-0.02, 5.30, 0.92), (-0.02, 4.95, 0.92),
    (0.03,  4.65, 1.52), (0.03,  5.15, 1.52), (0.02,  5.30, 0.92), (0.02,  4.95, 0.92),
], [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], "Body")
# Horizontal T-tail stabilizer + endplates.
box("LB_TailPlane", (1.65, 0.36, 0.06), (0.0, 5.18, 2.46), "Body")
for side in (-1, 1):
    s = "LR"[side > 0]
    box(f"LB_TailEndplate{s}", (0.05, 0.42, 0.36), (side * 0.84, 5.18, 2.44), "Trim")

# Main rotor mast + 5-blade main rotor (8.3 m diameter -> 4.15 m radius).
cyl("LB_MainMast", 0.12, 0.55, (0.0, -0.15, 2.38), "Z", "Dark", segs=12)
main_piv = empty("LB_MainRotor", (0.0, -0.15, 2.66))
rotor("LB_MainRotor", main_piv, 5, 4.15, 0.20, root_r=0.22, thick=0.03, tip_chord=0.18, droop=0.06)
cyl("LB_MainRotor_Hub", 0.24, 0.16, (0, 0, 0), "Z", "Dark", parent=main_piv, segs=12)
spin(main_piv, -1.0)

# Tail rotor (2-blade, left side of tail boom, spins about local Z after 90 deg Y tilt).
tail_piv = empty("LB_TailRotor", (-0.18, 5.12, 1.62), rot=(0, -math.pi / 2, 0))
tail_piv.rotation_mode = "ZYX"
rotor("LB_TailRotor", tail_piv, 2, 0.72, 0.11, root_r=0.08, thick=0.02, tip_chord=0.09)
cyl("LB_TailRotor_Hub", 0.09, 0.08, (0, 0, 0), "Z", "Dark", parent=tail_piv, segs=10)
spin(tail_piv, 3.0)

result = stats()
