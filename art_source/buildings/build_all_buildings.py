"""Headless builder + CC0 PBR atlas baker for all redesigned and new buildings.
Run:
    blender --background --python art_source/buildings/build_all_buildings.py [-- kind1 kind2 ...]
Builds distinct non-box architectural silhouettes, bakes Poly Haven concrete + ambientCG steel
PBR detail + AO + edge wear into 1-material GLBs, and exports to assets/models/buildings/<kind>.glb.
"""
import bpy, math, os, sys
from pathlib import Path
from mathutils import Matrix

ROOT = Path(__file__).resolve().parents[2].as_posix() + "/"
exec(open(ROOT + "art_source/pipeline/model_kit.py").read(), globals())
exec(open(ROOT + "art_source/buildings/building_kit.py").read(), globals())
exec(open(ROOT + "art_source/pipeline/atlas_pipeline.py").read(), globals())


def _reset():
    bpy.ops.wm.read_homefile(use_empty=True)
    KIT.clear()


def _common_mats(wall_hex):
    building_mats(wall_hex)
    mat("Roof", hexc("#545850"))
    mat("Pad", hexc("#474a46"))
    mat("Paint", hexc("#dcd6c4"))
    mat("Earth", hexc("#5e5339"))
    mat("White", hexc("#d5dcd8"))
    mat("Tank", hexc("#b8c0c4"))
    mat("Pipe", hexc("#7a8288"))
    mat("Crane", hexc("#d69e1e"))
    mat("Solar", hexc("#1e3d66"))
    mat("Sand", hexc("#9c8d6b"))
    mat("Wood", hexc("#755a3c"))
    mat("Olive", hexc("#4e5c3e"))
    mat("Red", hexc("#9e3e33"))
    mat("Blue", hexc("#355c7d"))


def _build_barracks():
    # U-shaped courtyard barracks: twin pitched billet wings + back mess hall + watchtower + gate.
    SX, SY = 26.0, 16.0
    kit_begin("Barracks", "BK")
    _common_mats("#7b8a63")
    foundation_skirt("BK", SX, SY)
    box("BK_Courtyard", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Twin side billet wings
    for s, tag in ((-1, "L"), (1, "R")):
        wx = s * 9.0
        box(f"BK_Wing{tag}", (7.2, 13.5, 5.4), (wx, -0.5, 2.7), "Body")
        gable(f"BK_Roof{tag}", 7.2, 13.5, 5.4, 2.4, "Roof", ridge="Y", overhang=0.45, cx=wx, cy=-0.5)
        for i in range(4):
            wy = -5.2 + i * 3.1
            box(f"BK_Win{tag}{i}", (0.2, 1.5, 1.3), (wx - s * 3.65, wy, 3.0), "Glass")
            box(f"BK_WinO{tag}{i}", (0.2, 1.5, 1.3), (wx + s * 3.65, wy, 3.0), "Glass")
    # Connecting rear mess/admin wing
    box("BK_Rear", (11.5, 5.8, 5.8), (0, -4.4, 2.9), "Body")
    gable("BK_RearRoof", 11.5, 5.8, 5.8, 2.2, "Roof", ridge="X", overhang=0.4, cx=0, cy=-4.4)
    for i in range(3):
        box(f"BK_RWin{i}", (2.0, 0.2, 1.5), (-3.4 + i * 3.4, -1.45, 3.2), "Glass")
    # Front low security wall + gate opening
    for s, tag in ((-1, "L"), (1, "R")):
        box(f"BK_Wall{tag}", (4.2, 0.5, 1.8), (s * 4.2, 6.8, 0.9), "Trim")
        box(f"BK_Post{tag}", (0.7, 0.7, 2.4), (s * 2.1, 6.8, 1.2), "Plinth")
    # Corner watchtower (front-right)
    tx, ty = 11.2, 6.2
    for dx in (-1.0, 1.0):
        for dy in (-1.0, 1.0):
            box(f"BK_TwrLeg_{dx}_{dy}", (0.28, 0.28, 7.2), (tx + dx, ty + dy, 3.6), "Steel")
    box("BK_TwrCab", (2.8, 2.8, 2.4), (tx, ty, 8.2), "Body")
    box("BK_TwrGlass", (2.95, 2.95, 0.9), (tx, ty, 8.5), "Glass")
    gable("BK_TwrRoof", 3.1, 3.1, 9.4, 1.1, "Roof", ridge="Y", overhang=0.35, cx=tx, cy=ty)
    # Flagpole in courtyard
    cyl("BK_Flagpole", 0.1, 8.5, (-2.5, 3.2, 4.25), "Z", "Steel", segs=8)
    box("BK_Flag", (1.8, 0.08, 1.1), (-1.55, 3.2, 7.8), "Hazard")


def _build_construction_center():
    # L-shaped stepped HQ + open yard + tall yellow tower crane + comms mast.
    SX, SY = 30.0, 30.0
    kit_begin("ConstructionCenter", "CC")
    _common_mats("#8a7a4a")
    foundation_skirt("CC", SX, SY)
    box("CC_Yard", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Main L-shaped HQ: back block + left wing
    box("CC_BackHQ", (26.0, 11.0, 8.5), (-1.0, -8.5, 4.25), "Body")
    box("CC_LeftWing", (10.5, 16.0, 6.2), (-8.8, 4.5, 3.1), "Body")
    box("CC_UpperOps", (14.0, 8.0, 4.5), (-5.5, -8.5, 10.75), "Trim")
    box("CC_OpsGlass", (12.0, 8.2, 1.8), (-5.5, -8.5, 11.1), "Glass")
    box("CC_BackRoof", (26.6, 11.6, 0.5), (-1.0, -8.5, 8.6), "Roof")
    box("CC_LeftRoof", (11.0, 16.5, 0.45), (-8.8, 4.5, 6.3), "Roof")
    # Bay doors on left wing facing yard (+X)
    for i, y in enumerate((0.5, 6.5)):
        box(f"CC_Bay{i}", (0.35, 4.4, 4.2), (-3.5, y, 2.1), "Dark")
        box(f"CC_BayH{i}", (0.4, 4.6, 0.45), (-3.45, y, 4.4), "Hazard")
    # Tall yellow tower crane in open front-right yard
    cx, cy = 6.5, 4.5
    box("CC_CraneBase", (3.6, 3.6, 1.4), (cx, cy, 0.7), "Plinth")
    for dx in (-0.7, 0.7):
        for dy in (-0.7, 0.7):
            box(f"CC_Mast_{dx}_{dy}", (0.24, 0.24, 18.5), (cx + dx, cy + dy, 10.2), "Crane")
    for k in range(6):
        box(f"CC_Brace{k}", (1.6, 1.6, 0.2), (cx, cy, 2.5 + k * 2.9), "Crane")
    box("CC_CraneCab", (2.4, 2.8, 2.4), (cx + 0.4, cy + 1.2, 18.6), "Glass")
    box("CC_Jib", (2.0, 18.0, 1.4), (cx, cy + 2.5, 20.0), "Crane")
    box("CC_Counterweight", (2.6, 3.2, 1.8), (cx, cy - 6.0, 19.8), "Plinth")
    cyl("CC_Cable", 0.08, 12.0, (cx, cy + 8.5, 13.5), "Z", "Dark", segs=6)
    box("CC_Hook", (0.8, 0.8, 0.9), (cx, cy + 8.5, 7.2), "Hazard")
    # Stacked steel beams in yard
    for k in range(4):
        box(f"CC_Beam{k}", (6.0, 0.5, 0.5), (5.5, 11.2 - k * 0.75, 0.4), "Steel")
    # Comms mast on HQ roof
    cyl("CC_Mast", 0.22, 8.5, (-10.5, -10.5, 17.0), "Z", "Steel", segs=8)
    cyl("CC_Dish", 1.8, 0.4, (-10.5, -9.8, 18.5), "Y", "White", segs=12)


def _build_embassy():
    # Classical diplomatic compound: colonnade portico, octagonal dome, steps, forecourt & 3 flagpoles.
    SX, SY = 20.0, 16.0
    kit_begin("Embassy", "EM")
    _common_mats("#827b67")
    foundation_skirt("EM", SX, SY)
    box("EM_Plaza", (SX - 0.6, SY - 0.6, 0.2), (0, 0, 0.1), "Pad")
    # Main pavilion set back to leave formal forecourt
    box("EM_Main", (16.5, 9.6, 6.2), (0, -2.0, 3.1), "Body")
    box("EM_Cornice", (17.4, 10.4, 0.6), (0, -2.0, 6.3), "Trim")
    # Central octagonal cupola + dome
    cyl("EM_Drum", 3.6, 2.2, (0, -2.0, 7.6), "Z", "Trim", segs=8)
    blob("EM_Dome", (0, -2.0, 8.7), (3.4, 3.4, 2.6), "Roof", segs=16, rings=8, zcut=0.0)
    cyl("EM_Finial", 0.12, 1.8, (0, -2.0, 12.0), "Z", "Crane", segs=6)
    # Front portico with 6 tall columns & pediment
    box("EM_Steps", (11.0, 3.2, 0.7), (0, 4.1, 0.35), "Trim")
    box("EM_PorticoRoof", (11.4, 3.0, 0.6), (0, 4.0, 6.1), "Trim")
    gable("EM_Pediment", 11.2, 3.0, 6.4, 1.8, "Roof", ridge="Y", overhang=0.2, cx=0, cy=4.0)
    for i in range(6):
        cx = -4.6 + i * 1.84
        cyl(f"EM_Col{i}", 0.34, 5.4, (cx, 5.0, 3.4), "Z", "White", segs=10)
    # Formal windows
    for i in range(5):
        box(f"EM_Win{i}", (1.4, 0.2, 2.6), (-5.6 + i * 2.8, 2.85, 3.6), "Glass")
    # Three flagpoles in front plaza
    for i, (fx, col) in enumerate(((-6.8, "Blue"), (-5.0, "White"), (-3.2, "Red"))):
        cyl(f"EM_Pole{i}", 0.08, 7.2, (fx, 6.6, 3.6), "Z", "Steel", segs=6)
        box(f"EM_Flag{i}", (1.3, 0.07, 0.85), (fx + 0.65, 6.6, 6.6), col)
    # Low perimeter wall
    for s, tag in ((-1, "L"), (1, "R")):
        box(f"EM_Wall{tag}", (0.45, 5.2, 1.4), (s * 9.3, 4.6, 0.7), "Trim")


def _build_research_facility():
    # Octagonal stepped science lab + solar wing + large geodesic radome + spinning RS_DishPivot!
    SX, SY = 26.0, 20.0
    kit_begin("ResearchFacility", "RS")
    _common_mats("#597d85")
    foundation_skirt("RS", SX, SY)
    box("RS_Pad", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Main octagonal lab hub
    cyl("RS_OctHub", 7.8, 7.6, (-4.2, -1.0, 3.8), "Z", "Body", segs=8)
    cyl("RS_OctRing", 8.1, 1.8, (-4.2, -1.0, 5.2), "Z", "Glass", segs=8)
    cyl("RS_OctCap", 8.2, 0.5, (-4.2, -1.0, 7.7), "Z", "Trim", segs=8)
    # Lower stepped east wing + entrance canopy
    box("RS_EastWing", (10.5, 11.5, 4.8), (6.5, -1.8, 2.4), "Body")
    box("RS_EastRoof", (10.9, 11.9, 0.4), (6.5, -1.8, 4.9), "Trim")
    box("RS_Canopy", (6.2, 3.2, 0.35), (-4.2, 7.8, 3.6), "White")
    box("RS_Door", (3.6, 0.3, 3.2), (-4.2, 6.5, 1.6), "Glass")
    # Sloped solar array on front-right pad
    for i in range(3):
        box(f"RS_Solar{i}", (2.6, 3.2, 0.16), (3.5 + i * 3.1, 6.6, 1.4), "Solar", rot=(0.4, 0, 0))
        box(f"RS_SolarLeg{i}", (0.25, 0.25, 1.2), (3.5 + i * 3.1, 6.6, 0.6), "Steel")
    # Large white geodesic radome on octagonal hub
    cyl("RS_DomeBase", 4.2, 1.2, (-4.2, -1.0, 8.4), "Z", "Parapet", segs=12)
    blob("RS_Radome", (-4.2, -1.0, 11.4), (3.9, 3.9, 3.8), "White", segs=16, rings=10, zcut=-1.8)
    # Elevated radar tower + animated RS_DishPivot (preserving exact Animation clip)
    cyl("RS_DishTower", 1.1, 4.6, (7.5, -2.5, 7.2), "Z", "Steel", segs=8)
    pivot = empty("RS_DishPivot", (7.5, -2.5, 9.8))
    box("RS_DishYoke", (0.55, 0.55, 1.3), (0, 0, 0.35), "Dark", pivot)
    d = cyl("RS_Dish", 0.8, 0.8, (0, 0, 0), "Z", "White", pivot, segs=18, radius2=2.8)
    d.data.transform(Matrix.Translation((0, 0.4, 1.4)) @ Matrix.Rotation(1.15, 4, 'X'))
    tube("RS_Feed", (0, 0.4, 1.4), (0, -1.6, 2.2), [(0, 0.1), (1, 0.1)], "Dark", pivot, n=6)
    spin(pivot, frames=144)


def _build_vehicle_factory():
    # Split-height heavy assembly hall + side annex + open concrete apron + external yellow gantry crane.
    SX, SY = 32.0, 20.0
    kit_begin("VehicleFactory", "VF")
    _common_mats("#8a7d5f")
    foundation_skirt("VF", SX, SY)
    box("VF_Apron", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Tall assembly nave (back-right)
    box("VF_Nave", (20.5, 12.2, 9.4), (4.8, -3.2, 4.7), "Body")
    for i in range(3):
        x0 = -5.0 + i * 6.6
        prism_y(f"VF_Tooth{i}", [(x0, 9.4), (x0 + 6.2, 9.4), (x0, 12.2)], -9.2, 2.8, "Roof")
        box(f"VF_Clerestory{i}", (0.18, 11.4, 2.1), (x0 - 0.05, -3.2, 10.6), "Glass")
    # Lower side machine-shop annex (left)
    box("VF_Annex", (9.6, 15.0, 5.4), (-10.4, -1.5, 2.7), "Trim")
    box("VF_AnnexRoof", (10.0, 15.4, 0.4), (-10.4, -1.5, 5.5), "Roof")
    for i in range(4):
        box(f"VF_AWin{i}", (0.2, 2.4, 1.5), (-15.25, -6.5 + i * 3.4, 3.4), "Glass")
    # Twin wide roll-up bay doors opening onto front apron
    for k, bx in enumerate((-0.2, 9.8)):
        box(f"VF_Bay{k}", (7.6, 0.4, 6.2), (bx, 3.0, 3.1), "Dark")
        box(f"VF_BayTrim{k}", (8.2, 0.5, 0.55), (bx, 3.05, 6.4), "Hazard")
    # External yellow gantry crane straddling the front motor pool apron
    for gx in (-4.8, 14.5):
        box(f"VF_GLegF{gx}", (0.65, 0.65, 8.2), (gx, 8.6, 4.1), "Crane")
        box(f"VF_GLegB{gx}", (0.65, 0.65, 8.2), (gx, 4.2, 4.1), "Crane")
        box(f"VF_GRail{gx}", (0.6, 5.4, 0.6), (gx, 6.4, 8.3), "Crane")
    box("VF_GBridge", (20.2, 1.2, 1.0), (4.85, 6.8, 8.9), "Crane")
    box("VF_GTrolley", (1.6, 1.6, 0.9), (6.5, 6.8, 8.0), "Dark")
    # Tall exhaust stack + painted apron lanes
    cyl("VF_Stack", 0.95, 13.5, (13.2, -7.8, 6.75), "Z", "Dark", segs=12)
    for k in range(4):
        box(f"VF_Lane{k}", (0.35, 4.2, 0.05), (-2.0 + k * 4.6, 6.6, 0.18), "Paint")


def _build_artillery_factory():
    # Heavy vaulted ordnance forge + extended outdoor gantry rail + rack of gun barrels.
    SX, SY = 32.0, 20.0
    kit_begin("ArtilleryFactory", "AF")
    _common_mats("#8a7d5f")
    foundation_skirt("AF", SX, SY)
    box("AF_Yard", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Vaulted steel forge hall on left/back
    box("AF_ForgeBase", (17.5, 16.5, 6.0), (-6.2, -1.0, 3.0), "Body")
    prism_y("AF_Vault", arch(-6.2, 9.0, 6.0, 4.6, 12) + [(2.8, 5.8), (-15.2, 5.8)], -9.4, 7.4, "Roof")
    box("AF_MainBay", (8.8, 0.4, 5.4), (-6.2, 7.3, 2.7), "Dark")
    box("AF_BayHazard", (9.4, 0.5, 0.55), (-6.2, 7.35, 5.6), "Hazard")
    # Massive outdoor yellow gantry crane straddling the entire right half (+X)
    for gy in (-8.5, 8.5):
        for gx in (4.0, 14.5):
            box(f"AF_Leg_{gx}_{gy}", (0.7, 0.7, 10.2), (gx, gy, 5.1), "Crane")
        box(f"AF_RailY{gy}", (11.4, 0.7, 0.8), (9.25, gy, 10.4), "Crane")
    for gx in (4.0, 14.5):
        box(f"AF_RailX{gx}", (0.7, 17.8, 0.8), (gx, 0, 10.4), "Crane")
    box("AF_Bridge", (11.6, 1.4, 1.1), (9.25, 2.2, 11.2), "Crane")
    cyl("AF_Hoist", 0.08, 5.5, (9.25, 2.2, 8.0), "Z", "Dark", segs=6)
    cyl("AF_HangingBarrel", 0.24, 7.5, (9.25, 2.2, 5.2), "Y", "Dark", segs=10)
    # Rack of 4 gun tubes on concrete cradle in yard
    for k in range(4):
        cyl(f"AF_Tube{k}", 0.22, 8.0, (6.2 + k * 1.1, -3.5, 1.0), "Y", "Dark", segs=10)
    box("AF_CradleA", (5.0, 0.6, 0.8), (7.85, -6.2, 0.4), "Steel")
    box("AF_CradleB", (5.0, 0.6, 0.8), (7.85, -0.8, 0.4), "Steel")
    # Twin tall forge stacks
    for k, y in enumerate((-6.5, -2.5)):
        cyl(f"AF_Stack{k}", 0.85, 14.5, (-13.6, y, 7.25), "Z", "Dark", segs=12)


def _build_helo_factory():
    # True curved half-cylinder Quonset hangar (ground up!) + protruding circular helipad + windsock.
    SX, SY = 34.0, 26.0
    kit_begin("HeloFactory", "HF")
    _common_mats("#76806a")
    foundation_skirt("HF", SX, SY)
    box("HF_Tarmac", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Half-cylinder Quonset hangar on back half (-Y), arching cleanly from Z=0.5!
    prism_y("HF_Quonset", arch(-3.5, 11.8, 0.2, 10.6, 16) + [(8.3, 0.1), (-15.3, 0.1)], -12.0, 1.5, "Body")
    # Ribbed steel arches along hangar exterior
    for i in range(5):
        ry = -11.0 + i * 2.9
        prism_y(f"HF_Rib{i}", arch(-3.5, 12.1, 0.2, 10.9, 14) + [(8.6, 0.1), (-15.6, 0.1)], ry - 0.22, ry + 0.22, "Steel")
    box("HF_Door", (15.0, 0.5, 7.4), (-3.5, 1.55, 3.7), "Dark")
    box("HF_DoorRail", (17.0, 0.6, 0.5), (-3.5, 1.6, 7.6), "Hazard")
    # Side flight-ops tower on +X
    box("HF_OpsBase", (6.5, 9.0, 6.2), (12.2, -5.5, 3.1), "Trim")
    box("HF_OpsCab", (5.4, 5.4, 2.8), (12.2, -5.5, 7.6), "Glass")
    box("HF_OpsRoof", (6.2, 6.2, 0.4), (12.2, -5.5, 9.2), "Roof")
    # Prominent circular helipad in front (+Y)
    hy = 7.5
    cyl("HF_Helipad", 5.8, 0.18, (1.0, hy, 0.15), "Z", "Dark", segs=24)
    cyl("HF_RingOut", 5.1, 0.06, (1.0, hy, 0.25), "Z", "Hazard", segs=24)
    cyl("HF_RingIn", 4.6, 0.08, (1.0, hy, 0.26), "Z", "Dark", segs=24)
    for dx in (-1.5, 1.5):
        box(f"HF_H{dx}", (0.65, 4.4, 0.08), (1.0 + dx, hy, 0.30), "Paint")
    box("HF_HBar", (3.2, 0.65, 0.08), (1.0, hy, 0.30), "Paint")
    # Windsock pole
    cyl("HF_Pole", 0.1, 6.2, (14.2, 8.8, 3.1), "Z", "Steel", segs=8)
    cyl("HF_Sock", 0.42, 2.2, (14.2, 9.9, 5.9), "Y", "Hazard", segs=8, radius2=0.18)


def _build_air_factory():
    # Twin-arch wide jet hangar + tall canted-glass ATC control tower + apron/runway markings.
    SX, SY = 38.0, 26.0
    kit_begin("AirFactory", "AR")
    _common_mats("#6e7683")
    foundation_skirt("AR", SX, SY)
    box("AR_Apron", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Twin side-by-side arched jet hangar vaults
    for s, tag in ((-1, "L"), (1, "R")):
        hx = s * 9.0 - 2.0
        box(f"AR_Wall{tag}", (16.8, 16.2, 5.6), (hx, -3.5, 2.8), "Body")
        prism_y(f"AR_Arch{tag}", arch(hx, 8.6, 5.6, 4.4, 12) + [(hx + 8.6, 5.4), (hx - 8.6, 5.4)], -11.8, 4.8, "Roof")
        box(f"AR_Door{tag}", (13.4, 0.45, 6.6), (hx, 4.65, 3.3), "Dark")
        box(f"AR_Rail{tag}", (14.6, 0.55, 0.45), (hx, 4.7, 6.8), "Hazard")
    # Tall angled Air Traffic Control tower on front-right (+X)
    tx, ty = 15.2, -5.5
    box("AR_TowerShaft", (4.2, 4.2, 12.5), (tx, ty, 6.25), "Trim")
    cyl("AR_TowerCab", 3.6, 2.8, (tx, ty, 13.8), "Z", "Glass", segs=8, radius2=4.2)
    cyl("AR_TowerRoof", 4.5, 0.5, (tx, ty, 15.4), "Z", "Roof", segs=8)
    cyl("AR_RadarMast", 0.2, 2.2, (tx, ty, 16.7), "Z", "Steel", segs=8)
    box("AR_RadarBar", (3.2, 0.45, 0.55), (tx, ty, 17.8), "White")
    # Taxiway markings on front apron
    for k in range(5):
        box(f"AR_Dash{k}", (3.2, 0.4, 0.05), (-14.0 + k * 6.5, 9.2, 0.18), "Hazard")


def _build_uav_factory():
    # Sleek wedge-roof modern hangar + inclined pneumatic UAV catapult launch rail + telemetry dome.
    SX, SY = 26.0, 20.0
    kit_begin("UAVFactory", "UF")
    _common_mats("#5d6c75")
    foundation_skirt("UF", SX, SY)
    box("UF_Pad", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Wedge-shaped modern hangar on left/center
    prism_y("UF_Hangar", [(-12.2, 0.1), (3.5, 0.1), (3.5, 7.6), (-12.2, 4.4)], -8.8, 4.8, "Body")
    prism_y("UF_RoofCap", [(-12.6, 4.4), (3.9, 7.6), (3.9, 8.0), (-12.6, 4.8)], -9.1, 5.1, "Roof")
    box("UF_Bay", (10.5, 0.4, 4.2), (-4.2, 4.85, 2.1), "Dark")
    box("UF_Stripe", (11.2, 0.45, 0.4), (-4.2, 4.9, 4.4), "Hazard")
    # Inclined UAV catapult launch rail on right (+X) pointing forward (+Y)
    box("UF_RailPed1", (1.4, 1.4, 1.2), (8.2, -5.5, 0.6), "Steel")
    box("UF_RailPed2", (1.4, 1.4, 4.8), (8.2, 5.5, 2.4), "Steel")
    box("UF_Catapult", (1.8, 13.5, 0.55), (8.2, 0.0, 3.2), "Crane", rot=(-0.30, 0, 0))
    # Telemetry tracking radome & antenna mast
    cyl("UF_DomeBase", 2.2, 1.8, (7.8, -6.5, 0.9), "Z", "Trim", segs=12)
    blob("UF_Dome", (7.8, -6.5, 3.2), (2.1, 2.1, 2.1), "White", segs=14, rings=8, zcut=-1.0)
    cyl("UF_Mast", 0.16, 11.5, (-10.8, -7.2, 5.75), "Z", "Steel", segs=8)
    box("UF_Cross1", (2.4, 0.14, 0.14), (-10.8, -7.2, 10.2), "White")
    box("UF_Cross2", (1.8, 0.14, 0.14), (-10.8, -7.2, 8.8), "White")


def _build_munitions_foundry():
    # Twin earth-bermed vaulted igloo bunkers + 4 lightning masts + twin exhaust stacks.
    SX, SY = 26.0, 20.0
    kit_begin("MunitionsFoundry", "MF")
    _common_mats("#786750")
    foundation_skirt("MF", SX, SY)
    box("MF_Yard", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Twin parallel vaulted igloo bunkers
    for s, tag in ((-1, "L"), (1, "R")):
        bx = s * 5.8
        prism_y(f"MF_Igloo{tag}", arch(bx, 4.8, 0.15, 7.6, 12) + [(bx + 4.8, 0.1), (bx - 4.8, 0.1)], -8.6, 5.2, "Body")
        box(f"MF_BlastDoor{tag}", (4.8, 0.45, 4.6), (bx, 5.25, 2.3), "Dark")
        box(f"MF_Placard{tag}", (1.4, 0.15, 1.4), (bx, 5.4, 5.8), "Hazard", rot=(0, math.pi / 4, 0))
    # Steep sloped earth blast berms on outer flanks
    for s, tag in ((-1, "L"), (1, "R")):
        prism_y(f"MF_Berm{tag}", [(s * 10.6, 0.1), (s * 13.0, 0.1), (s * 10.6, 5.4)], -9.2, 5.8, "Earth")
    # Four tall corner lightning-arrestor masts
    for sx in (-12.0, 12.0):
        for sy in (-8.8, 8.8):
            cyl(f"MF_Mast_{sx}_{sy}", 0.12, 12.5, (sx, sy, 6.25), "Z", "Steel", segs=6)
    # Twin chemical exhaust stacks in back
    for sx in (-2.5, 2.5):
        cyl(f"MF_Stack{sx}", 0.7, 13.0, (sx, -7.8, 6.5), "Z", "Dark", segs=10)


def _build_basic_munitions_facility():
    # Single earth-bermed ordnance shed + loading dock awning + outdoor palletized crate yard.
    SX, SY = 24.0, 18.0
    kit_begin("BasicMunitionsFacility", "BM")
    _common_mats("#7a6f5a")
    foundation_skirt("BM", SX, SY)
    box("BM_Yard", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Vaulted ordnance shed on back half
    prism_y("BM_Shed", arch(-2.0, 7.8, 0.15, 6.8, 12) + [(5.8, 0.1), (-9.8, 0.1)], -8.2, 1.8, "Body")
    prism_y("BM_BermL", [(-9.8, 0.1), (-11.8, 0.1), (-9.8, 4.4)], -8.5, 2.2, "Earth")
    box("BM_Door", (6.2, 0.4, 4.2), (-2.0, 1.85, 2.1), "Dark")
    # Cantilevered steel loading-dock awning
    box("BM_Awning", (12.0, 4.6, 0.3), (-2.0, 4.1, 4.8), "Roof")
    for lx in (-7.2, 3.2):
        box(f"BM_Post{lx}", (0.35, 0.35, 4.8), (lx, 6.0, 2.4), "Steel")
    # Stacked palletized ammo crates on right yard
    for ix in range(3):
        for iy in range(3):
            h = 1.6 if (ix + iy) % 2 == 0 else 1.1
            box(f"BM_Crate_{ix}_{iy}", (1.6, 1.6, h), (7.0 + ix * 1.9, -4.5 + iy * 2.2, h / 2 + 0.15), "Olive" if (ix + iy) % 2 else "Wood")
    box("BM_HazardSign", (1.2, 0.15, 1.2), (-2.0, 2.0, 5.6), "Hazard", rot=(0, math.pi / 4, 0))


def _build_ammo_cache():
    # Sandbagged field supply point with camouflaged timber/tarp lean-to + stacked ammo crates.
    SX, SY = 10.0, 10.0
    kit_begin("AmmoCache", "AC")
    _common_mats("#6c6b53")
    foundation_skirt("AC", SX, SY, depth=2.0)
    box("AC_Ground", (SX - 0.4, SY - 0.4, 0.12), (0, 0, 0.06), "Earth")
    # U-shaped sandbag revetment walls (left, right, back)
    box("AC_BagBack", (9.0, 1.1, 1.5), (0, -4.1, 0.75), "Sand")
    box("AC_BagL", (1.1, 8.2, 1.5), (-4.1, 0.0, 0.75), "Sand")
    box("AC_BagR", (1.1, 8.2, 1.5), (4.1, 0.0, 0.75), "Sand")
    # Timber posts + sloped olive canvas tarp shelter
    for px in (-3.0, 3.0):
        box(f"AC_PostB{px}", (0.22, 0.22, 2.8), (px, -3.0, 1.4), "Wood")
        box(f"AC_PostF{px}", (0.22, 0.22, 3.6), (px, 2.4, 1.8), "Wood")
    prism_y("AC_Tarp", [(-3.4, 3.4), (3.4, 3.4), (3.4, 3.6), (-3.4, 3.6)], -3.4, 2.8, "Olive")
    # Stacked ammo crates + fuel drums inside
    for ix, x in enumerate((-2.0, 0.0, 1.9)):
        for iy, y in enumerate((-1.8, 0.4)):
            ch = 1.3 if (ix + iy) % 2 == 0 else 0.9
            box(f"AC_Crate_{ix}_{iy}", (1.45, 1.5, ch), (x, y, ch / 2 + 0.1), "Wood" if ix % 2 else "Olive")
    for k in range(3):
        cyl(f"AC_Drum{k}", 0.35, 1.0, (-2.2 + k * 0.85, 3.0, 0.6), "Z", "Hazard", segs=8)


def _build_logistics_center():
    # Long cross-docking freight terminal + 6 truck bays + stacked multi-color shipping container yard + straddle crane.
    SX, SY = 50.0, 40.0
    kit_begin("LogisticsCenter", "LC")
    _common_mats("#7d7a66")
    foundation_skirt("LC", SX, SY)
    box("LC_Yard", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Long cross-docking warehouse across the back half (-Y)
    box("LC_Hall", (45.0, 15.0, 8.2), (0, -10.5, 4.1), "Body")
    for i in range(6):
        x0 = -22.2 + i * 7.4
        prism_y(f"LC_Saw{i}", [(x0, 8.2), (x0 + 7.0, 8.2), (x0, 10.6)], -17.8, -3.2, "Roof")
        box(f"LC_Bay{i}", (4.2, 0.4, 4.4), (-18.5 + i * 7.4, -2.95, 2.2), "Dark")
        box(f"LC_Awning{i}", (5.2, 2.4, 0.25), (-18.5 + i * 7.4, -1.8, 4.8), "Steel")
    # Stacked intermodal shipping containers in front yard (+Y)
    colors = ("Red", "Blue", "Olive", "Hazard", "White")
    for row, cy in enumerate((5.5, 12.8)):
        for col in range(4):
            cx = -17.0 + col * 10.5
            c1 = colors[(row * 4 + col) % len(colors)]
            c2 = colors[(row * 4 + col + 2) % len(colors)]
            box(f"LC_ContA_{row}_{col}", (8.6, 3.0, 2.8), (cx, cy, 1.55), c1)
            if (row + col) % 2 == 0:
                box(f"LC_ContB_{row}_{col}", (8.6, 3.0, 2.8), (cx, cy, 4.35), c2)
    # Yellow yard straddle gantry crane over right container stack
    for gx in (5.0, 19.5):
        box(f"LC_CraneLegF{gx}", (0.7, 0.7, 9.8), (gx, 16.5, 4.9), "Crane")
        box(f"LC_CraneLegB{gx}", (0.7, 0.7, 9.8), (gx, 2.0, 4.9), "Crane")
        box(f"LC_CraneBeam{gx}", (0.7, 15.2, 0.8), (gx, 9.25, 9.9), "Crane")
    box("LC_CraneSpan", (15.4, 1.4, 1.1), (12.25, 9.25, 10.6), "Crane")


def _build_mine(kind, unit, p, wall_hex, ore_hex):
    # Open-frame A-frame headframe tower + sloped conveyor + elevated cylindrical ore hopper + colored ore heap!
    SX, SY = 20.0, 16.0
    kit_begin(unit, p)
    _common_mats(wall_hex)
    mat("Ore", hexc(ore_hex))
    foundation_skirt(p, SX, SY)
    box(f"{p}_Pad", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Tall A-frame steel headframe derrick tower on back-left
    hx, hy = -5.2, -3.2
    for dx in (-1.8, 1.8):
        for dy in (-1.8, 1.8):
            box(f"{p}_Leg_{dx}_{dy}", (0.32, 0.32, 13.5), (hx + dx * 0.75, hy + dy * 0.75, 6.75), "Steel",
                rot=(dy * 0.08, -dx * 0.08, 0))
    box(f"{p}_HeadTop", (2.6, 2.6, 1.4), (hx, hy, 13.6), "Dark")
    cyl(f"{p}_Wheel", 1.5, 0.45, (hx, hy, 14.6), "X", "Crane", segs=14)
    # Small hoist house beside shaft
    box(f"{p}_HoistHouse", (5.8, 5.2, 4.4), (-5.2, 3.8, 2.2), "Body")
    gable(f"{p}_HoistRoof", 5.8, 5.2, 4.4, 1.4, "Roof", ridge="X", overhang=0.3, cx=-5.2, cy=3.8)
    # Angled covered conveyor gallery leading to elevated ore silo
    box(f"{p}_Conveyor", (10.8, 2.0, 1.8), (0.6, -2.5, 6.6), "Steel", rot=(0, -0.34, 0))
    # Elevated cylindrical ore loading hopper/silo on right
    cyl(f"{p}_Silo", 3.2, 6.2, (5.8, -2.5, 7.6), "Z", "Tank", segs=14)
    cyl(f"{p}_SiloCone", 3.2, 2.4, (5.8, -2.5, 3.3), "Z", "Dark", segs=14, radius2=0.9)
    for dx in (-2.4, 2.4):
        for dy in (-2.4, 2.4):
            box(f"{p}_SiloLeg_{dx}_{dy}", (0.38, 0.38, 5.2), (5.8 + dx, -2.5 + dy, 2.6), "Steel")
    # Large conical color-coded ore heap in front-right yard
    cyl(f"{p}_OrePile1", 4.2, 3.4, (4.8, 3.6, 1.8), "Z", "Ore", segs=12, radius2=0.5)
    cyl(f"{p}_OrePile2", 2.8, 2.2, (1.5, 5.0, 1.2), "Z", "Ore", segs=10, radius2=0.4)


def _build_steel_mill():
    # Twin cylindrical blast furnaces + cowper stoves + angled skip hoist + twin striped smokestacks + casting shed.
    SX, SY = 26.0, 20.0
    kit_begin("SteelMill", "SM")
    _common_mats("#5f6872")
    foundation_skirt("SM", SX, SY)
    box("SM_Yard", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Twin tall cylindrical blast furnaces
    for s, tag in ((-1, "L"), (1, "R")):
        fx = s * 4.2 - 3.0
        cyl(f"SM_Furnace{tag}", 3.1, 12.8, (fx, -3.5, 6.4), "Z", "Dark", segs=14, radius2=2.2)
        cyl(f"SM_Crown{tag}", 2.6, 1.8, (fx, -3.5, 13.6), "Z", "Steel", segs=14)
        cyl(f"SM_Stove{tag}", 1.8, 10.2, (fx, -7.8, 5.1), "Z", "Tank", segs=12)
        blob(f"SM_StoveDome{tag}", (fx, -7.8, 10.2), (1.8, 1.8, 1.6), "Tank", segs=12, rings=6, zcut=0.0)
    # Overhead gas downcomer pipe connecting furnaces
    cyl("SM_CrossPipe", 0.65, 10.5, (-3.0, -3.5, 12.2), "X", "Pipe", segs=10)
    # Angled skip-hoist bridge climbing to furnace top
    box("SM_SkipBridge", (11.5, 2.2, 1.6), (3.8, -3.5, 7.2), "Steel", rot=(0, 0.62, 0))
    # Lower corrugated casting shed in front (+Y)
    box("SM_CastShed", (17.5, 7.2, 5.4), (-2.5, 4.6, 2.7), "Body")
    gable("SM_CastRoof", 17.5, 7.2, 5.4, 2.0, "Roof", ridge="X", overhang=0.35, cx=-2.5, cy=4.6)
    box("SM_CastBay", (6.5, 0.4, 4.2), (-2.5, 8.25, 2.1), "Dark")
    # Twin tall industrial smokestacks with red warning bands (18 m tall!)
    for k, sy in enumerate((-6.5, 2.0)):
        cyl(f"SM_Stack{k}", 1.25, 18.0, (9.8, sy, 9.0), "Z", "Trim", segs=14, radius2=0.75)
        cyl(f"SM_BandA{k}", 0.96, 1.8, (9.8, sy, 14.5), "Z", "Red", segs=14, radius2=0.90)
        cyl(f"SM_BandB{k}", 0.85, 1.6, (9.8, sy, 17.0), "Z", "Red", segs=14, radius2=0.78)


def _build_chip_factory():
    # Stepped high-tech white/teal cleanroom terraces + 4 white vertical gas storage tanks + cooling towers.
    SX, SY = 26.0, 20.0
    kit_begin("ChipFactory", "CF")
    _common_mats("#5d6f6a")
    foundation_skirt("CF", SX, SY)
    box("CF_Pad", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Stepped two-tier cleanroom fab blocks
    box("CF_LowerFab", (17.2, 16.5, 5.4), (-3.8, -0.5, 2.7), "White")
    box("CF_UpperFab", (12.0, 10.5, 4.2), (-5.5, -2.5, 7.5), "Body")
    box("CF_GlassWall", (14.5, 0.3, 3.2), (-3.8, 7.8, 2.8), "Glass")
    box("CF_UpperGlass", (10.2, 0.3, 1.8), (-5.5, 2.8, 7.8), "Glass")
    box("CF_Canopy", (7.5, 2.8, 0.35), (-3.8, 8.6, 4.4), "Steel")
    # Row of 4 tall white cylindrical N2/Ar gas storage tanks on right yard (+X)
    for i in range(4):
        ty = -6.8 + i * 4.3
        cyl(f"CF_Tank{i}", 1.55, 8.8, (8.6, ty, 4.6), "Z", "White", segs=14)
        blob(f"CF_TankCap{i}", (8.6, ty, 9.0), (1.55, 1.55, 1.2), "White", segs=14, rings=6, zcut=0.0)
        cyl(f"CF_Pipe{i}", 0.25, 3.6, (6.4, ty, 4.2), "X", "Pipe", segs=8)
    # Twin rooftop cylindrical HVAC / scrubber towers
    for i, cy in enumerate((-4.8, -0.2)):
        cyl(f"CF_Cooler{i}", 2.1, 2.6, (-5.5, cy, 10.9), "Z", "Steel", segs=14)
        cyl(f"CF_Fan{i}", 1.6, 0.3, (-5.5, cy, 12.25), "Z", "Dark", segs=12)


def _build_refinery():
    # 3 tall vertical fractionation towers + 2 cylindrical tanks + 2 white spherical LPG tanks + pipe bridge!
    SX, SY = 26.0, 20.0
    kit_begin("Refinery", "RE")
    _common_mats("#6b6152")
    foundation_skirt("RE", SX, SY)
    box("RE_Pad", (SX - 0.6, SY - 0.6, 0.16), (0, 0, 0.08), "Pad")
    # Three tall steel distillation/fractionation columns on back-left
    for i, (tx, ty, h, r) in enumerate(((-9.0, -5.2, 16.5, 1.45), (-5.2, -5.8, 13.8, 1.25), (-1.8, -5.2, 11.2, 1.1))):
        cyl(f"RE_Col{i}", r, h, (tx, ty, h / 2), "Z", "Tank", segs=14)
        for z in (h * 0.45, h * 0.8):
            cyl(f"RE_Plat{i}_{z:.0f}", r + 0.7, 0.2, (tx, ty, z), "Z", "Steel", segs=12)
    # Tall flare stack with orange tip
    cyl("RE_Flare", 0.32, 19.0, (-11.4, -7.8, 9.5), "Z", "Dark", segs=10)
    cyl("RE_FlareTip", 0.48, 1.2, (-11.4, -7.8, 19.2), "Z", "Hazard", segs=10)
    # Two large cylindrical crude oil storage tanks on right (+X)
    for i, ty in enumerate((-4.5, 4.2)):
        cyl(f"RE_Crude{i}", 3.8, 6.2, (7.6, ty, 3.1), "Z", "Tank", segs=18)
        cyl(f"RE_CrudeCap{i}", 3.9, 0.5, (7.6, ty, 6.3), "Z", "Roof", segs=18)
    # Two white spherical LPG Horton spheres on front-left
    for i, tx in enumerate((-8.8, -3.2)):
        blob(f"RE_Sphere{i}", (tx, 4.8, 3.6), (2.4, 2.4, 2.4), "White", segs=16, rings=10)
        for dx in (-1.4, 1.4):
            box(f"RE_SLeg_{i}_{dx}", (0.28, 0.28, 3.2), (tx + dx, 4.8, 1.6), "Steel")
    # Overhead steel pipe rack connecting columns to tanks
    box("RE_PipeRack", (15.0, 1.4, 0.6), (-0.5, -0.5, 4.6), "Pipe")
    for px in (-6.5, -0.5, 5.5):
        box(f"RE_RackLeg{px}", (0.4, 1.6, 4.6), (px, -0.5, 2.3), "Steel")
    # Small control shack
    box("RE_Control", (4.8, 3.6, 3.2), (1.8, 6.8, 1.6), "Body")
    box("RE_CtrlWin", (3.6, 0.2, 1.2), (1.8, 8.65, 2.0), "Glass")


BUILDERS = {
    "barracks": ("Barracks", "BK", _build_barracks, False),
    "construction_center": ("ConstructionCenter", "CC", _build_construction_center, False),
    "embassy": ("Embassy", "EM", _build_embassy, False),
    "research_facility": ("ResearchFacility", "RS", _build_research_facility, True),
    "vehicle_factory": ("VehicleFactory", "VF", _build_vehicle_factory, False),
    "artillery_factory": ("ArtilleryFactory", "AF", _build_artillery_factory, False),
    "helo_factory": ("HeloFactory", "HF", _build_helo_factory, False),
    "air_factory": ("AirFactory", "AR", _build_air_factory, False),
    "uav_factory": ("UAVFactory", "UF", _build_uav_factory, False),
    "munitions_foundry": ("MunitionsFoundry", "MF", _build_munitions_foundry, False),
    "basic_munitions_facility": ("BasicMunitionsFacility", "BM", _build_basic_munitions_facility, False),
    "ammo_cache": ("AmmoCache", "AC", _build_ammo_cache, False),
    "logistics_center": ("LogisticsCenter", "LC", _build_logistics_center, False),
    "gold_mine": ("GoldMine", "GM", lambda: _build_mine("gold_mine", "GoldMine", "GM", "#74705f", "#c9a438"), False),
    "iron_mine": ("IronMine", "IM", lambda: _build_mine("iron_mine", "IronMine", "IM", "#6d6a68", "#8f452d"), False),
    "rare_earth_mine": ("RareEarthMine", "RM", lambda: _build_mine("rare_earth_mine", "RareEarthMine", "RM", "#6f6478", "#57486e"), False),
    "steel_mill": ("SteelMill", "SM", _build_steel_mill, False),
    "chip_factory": ("ChipFactory", "CF", _build_chip_factory, False),
    "refinery": ("Refinery", "RE", _build_refinery, False),
}


def bake_and_export(kind):
    col, prefix, fn, anim = BUILDERS[kind]
    _reset()
    fn()
    pbr = building_pbr_textures(ROOT)
    unwrap_atlas(col, body_mats=[], small_scale=1.0, margin=0.004)
    r = bake_textures(col, col + "_Root", prefix, body_mats=[], panel=None, size=1024, samples=6, pbr_textures=pbr)
    assert r["error"] is None, f"{kind} bake failed: {r}"
    finalize(col, prefix)
    meshes = [o for o in bpy.data.collections[col].all_objects if o.type == 'MESH']
    if kind == "research_facility":
        pivot = bpy.data.objects["RS_DishPivot"]
        dish_names = sorted(o.name for o in meshes if o.parent == pivot)
        body_names = sorted(o.name for o in meshes if o.parent != pivot)
        groups = {
            "RS_Body": (body_names[0], body_names),
            "RS_DishPivot_Mesh": (dish_names[0], dish_names),
        }
    else:
        all_names = sorted(o.name for o in meshes)
        groups = {f"{prefix}_Body": (all_names[0], all_names)}
    out_path = ROOT + f"assets/models/buildings/{kind}.glb"
    res = export_glb(col, col + "_Root", groups, out_path, animations=anim, save_first=False,
                     animation_mode='ACTIONS' if anim else 'ACTIVE_ACTIONS')
    assert "error" not in res, f"{kind} export failed: {res}"
    print(f"OK {kind:26s} bytes={res['bytes']:7d} bake={r['seconds']}s")


if __name__ == "__main__":
    targets = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else list(BUILDERS.keys())
    for k in targets:
        bake_and_export(k)
    print(f"ALL_DONE count={len(targets)}")
