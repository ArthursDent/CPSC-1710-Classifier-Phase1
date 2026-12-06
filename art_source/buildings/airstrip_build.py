"""Forward airstrip (AS) for the C-130, 2026-12-06. Run in a fresh Blender file after model_kit.py,
save as art_source/buildings/airstrip.blend, then run airstrip_export.py.

Footprint follows the V2 proposal (planning/version-2-technology-tree.md): the 70 x 60 m Military Training
Complex's width at twice its length, 70 m (X) x 120 m (Y). Game-scale, like the rest of the world; the
exact size and orientation are still open there, so they are constants below. Origin at the footprint
centre, runway along Y (aircraft land along -Y), ground Z=0, surfaces a few centimetres proud of the
terrain. Flat palette materials, no atlas (large flat areas).
Empties: AS_ThresholdN/S (runway ends; N is -Y), AS_Parking0 (C-130 stand facing -Y), AS_TowerTop.
"""
import math
kit_begin("Airstrip", "AS")
for key, color in {"Asphalt": (.055, .057, .055, 1), "Shoulder": (.16, .15, .11, 1), "Paint": (.78, .78, .72, 1),
                   "Apron": (.11, .115, .11, 1), "Steel": (.22, .22, .21, 1), "Dark": (.03, .03, .028, 1),
                   "Shelter": (.20, .23, .16, 1), "Orange": (.85, .35, .05, 1), "Lamp": (.9, .8, .4, 1),
                   "Glass": (.02, .03, .035, 1), "Bladder": (.06, .07, .05, 1)}.items():
    mat(key, color)

FOOT_X, FOOT_Y = 70.0, 120.0
RW_X, RW_W = -16.0, 26.0          # runway centre X and width
half = FOOT_Y / 2
box("AS_Pad", (FOOT_X, FOOT_Y, .04), (0, 0, .02), "Shoulder")
box("AS_Runway", (RW_W, FOOT_Y - 4, .04), (RW_X, 0, .05), "Asphalt")
for i in range(5):                # centreline dashes, 10 m on / 8 m off
    box(f"AS_Centre{i}", (.6, 10, .01), (RW_X, -36 + i * 18, .075), "Paint")
for side in (-1, 1):
    box(f"AS_EdgeStripe{side}", (.6, FOOT_Y - 8, .01), (RW_X + side * (RW_W / 2 - 1), 0, .075), "Paint")
for end, tag in ((-1, "N"), (1, "S")):
    y = end * (half - 8)
    for k in range(6):            # threshold "piano keys", three each side of the centreline
        x = RW_X + (-10.5 + k * 3 if k < 3 else 1.5 + (k - 3) * 3)
        box(f"AS_Key{tag}{k}", (1.6, 8, .01), (x, y, .075), "Paint")
    empty(f"AS_Threshold{tag}", (RW_X, end * (half - 2), .05))
for i in range(7):                # edge marker posts every ~20 m
    for side in (-1, 1):
        x, y = RW_X + side * (RW_W / 2 + 1.5), -half + 2 + i * 19.3
        box(f"AS_Marker{i}_{side}", (.3, .3, .5), (x, y, .25), "Orange")
        box(f"AS_MarkerLamp{i}_{side}", (.34, .34, .12), (x, y, .56), "Lamp")

# Apron east of the runway with one C-130 stand; the parked wing overhangs the runway shoulder.
AX0, AX1 = RW_X + RW_W / 2 + 1, FOOT_X / 2 - 1
AX = (AX0 + AX1) / 2
box("AS_Apron", (AX1 - AX0, 70, .04), (AX, 10, .05), "Apron")
box("AS_StandLine", (.5, 30, .01), (AX, 10, .075), "Orange")
box("AS_StandStop", (6, .5, .01), (AX, -5, .075), "Orange")
empty("AS_Parking0", (AX, 10, .05))

# Control cabin on a short tower, north-east corner; windsock, fuel bladders and a crew tent.
TWX, TWY = 29.0, -50.0
for sx in (-1, 1):
    for sy in (-1, 1):
        box(f"AS_TowerLeg{sx}{sy}", (.3, .3, 6), (TWX + sx * 1.5, TWY + sy * 1.5, 3), "Steel")
box("AS_TowerBrace", (3.3, .2, .2), (TWX, TWY - 1.5, 3), "Steel")
box("AS_TowerCab", (4, 4, 2.6), (TWX, TWY, 7.3), "Shelter")
for side in (-1, 1):
    box(f"AS_TowerGlassX{side}", (4.06, .05, 1.1), (TWX, TWY + side * 2.01, 7.7), "Glass")
    box(f"AS_TowerGlassY{side}", (.05, 4.06, 1.1), (TWX + side * 2.01, TWY, 7.7), "Glass")
box("AS_TowerRoof", (4.6, 4.6, .25), (TWX, TWY, 8.7), "Steel")
box("AS_TowerBeacon", (.5, .5, .5), (TWX, TWY, 9.1), "Lamp")
empty("AS_TowerTop", (TWX, TWY, 9.5))
box("AS_Stair", (1, 6, .2), (TWX - 2.6, TWY + 3, 3), "Steel", rot=(math.radians(-50), 0, 0))
box("AS_SockPole", (.18, .18, 6), (-33, 0, 3), "Steel")
cyl("AS_Sock", .5, 3.2, (-33, 1.7, 5.6), "Y", "Orange", segs=10, radius2=.2)
for k in range(2):
    box(f"AS_Bladder{k}", (6, 3, 1), (29, 48 + k * 5, .5), "Bladder")
box("AS_Berm", (14, 1.5, 1.2), (27, 58, .6), "Shoulder")
prism_x("AS_Tent", [(-4, 0), (4, 0), (4, 1.8), (0, 3.2), (-4, 1.8)], 24, 32, "Shelter")

bpy.context.view_layer.update()
pts = [o.matrix_world @ v.co for o in KIT["col"].all_objects if o.type == "MESH" for v in o.data.vertices]
assert all(abs(p.x) <= FOOT_X / 2 + .01 and abs(p.y) <= FOOT_Y / 2 + .01 for p in pts), "outside the footprint"
result = stats()
assert result["tris"] < 4000, result
