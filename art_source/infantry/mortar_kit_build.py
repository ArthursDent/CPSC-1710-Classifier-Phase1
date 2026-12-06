"""Deployed 60 / 81 / 120 mm mortars for the Barracks mortar teams (planning/mortars-artillery.md).

Run in a fresh Blender file after exec'ing art_source/pipeline/model_kit.py; save as
art_source/infantry/mortar_kit.blend, then run mortar_kit_export.py.

Each mortar is a static ground prop under its own root: baseplate centre at the origin,
ground Z=0, firing toward -Y (Godot +Z after export, like the vehicles). The world turns
the root to traverse; elevation is fixed at 60 degrees for this first version. A
`<P>_Muzzle` empty marks the tube mouth for flash/smoke effects. Flat palette materials
like the infantry gear; no atlas. Crew are the existing rifleman, placed by the world.
"""
import bpy, math
from mathutils import Vector

kit_begin('MortarKit', 'MK')
for key, color in {'Tube': (.11, .12, .07, 1), 'Dark': (.025, .025, .022, 1),
                   'Steel': (.22, .22, .21, 1), 'Plate': (.08, .085, .06, 1),
                   'Tan': (.42, .35, .22, 1), 'Shell': (.16, .17, .10, 1),
                   'Fuze': (.55, .45, .18, 1), 'Gear': (.16, .15, .09, 1)}.items():
    mat(key, color)

ELEV = math.radians(60)
DIR = Vector((0, -math.cos(ELEV), math.sin(ELEV)))
# prefix: (offset x in the kit file, bore m, tube length, baseplate radius, bipod half-spread, ammo cases)
MORTARS = {'M60': (-2.5, .060, .82, .21, .24, 1),
           'M81': (0.0, .081, 1.28, .30, .33, 2),
           'M120': (3.0, .120, 1.75, .48, .45, 3)}
ROOTS = {}
for p, (ox, bore, length, plate_r, spread, cases) in MORTARS.items():
    root = empty(p + '_Root', (ox, 0, 0))
    root.empty_display_size = .3
    ROOTS[p] = root
    k = length / 1.28  # 81 mm is the reference size for fittings
    r = bore / 2 + .012 * k
    # Baseplate: round plate, raised socket ring and four radial stiffening ribs.
    cyl(p + '_Baseplate', plate_r, .05 * k, (0, 0, .025 * k), 'Z', 'Plate', root, segs=16)
    cyl(p + '_Socket', r * 1.9, .07 * k, (0, 0, .075 * k), 'Z', 'Steel', root, segs=12)
    for i in range(4):
        a = i * math.tau / 4 + math.pi / 4
        box(f'{p}_Rib{i}', (plate_r * 1.6, .03 * k, .05 * k), (0, 0, .06 * k), 'Plate', root, rot=(0, 0, a))
    for i in range(2):
        box(f'{p}_Spade{i}', (plate_r * 1.4, .02 * k, .06 * k),
            (0, (i - .5) * plate_r * .9, -.02 * k), 'Plate', root)
    # Tube from the socket, breech cap, muzzle lip and firing-pin end.
    breech = Vector((0, 0, .09 * k))
    muzzle = breech + DIR * length
    tube(p + '_Tube', breech, muzzle, [(0, r * 1.05), (.12, r), (1, r * .95)], 'Tube', root, n=12)
    tube(p + '_Breech', breech - DIR * .06 * k, breech + DIR * .07 * k,
         [(0, r * 1.35), (1, r * 1.25)], 'Steel', root, n=12)
    tube(p + '_MuzzleLip', muzzle - DIR * .035 * k, muzzle + DIR * .005,
         [(0, r * 1.15), (1, r * 1.15)], 'Steel', root, n=12)
    m = empty(p + '_Muzzle', tuple(muzzle), parent=root)
    m.empty_display_size = .1
    # Bipod: collar on the tube, traverse/elevation gear, two legs and a chain.
    collar = breech + DIR * length * .58
    tube(p + '_Collar', collar - DIR * .05 * k, collar + DIR * .05 * k,
         [(0, r * 1.45), (1, r * 1.45)], 'Steel', root, n=10)
    yoke = Vector((0, collar.y - .06 * k, collar.z - .16 * k))
    tube(p + '_Shock', collar, yoke, [(0, .025 * k), (1, .025 * k)], 'Dark', root, n=6)
    box(p + '_Traverse', (.34 * k, .06 * k, .06 * k), tuple(yoke), 'Dark', root)
    foot_y = collar.y - .32 * k
    screw_top = yoke + Vector((0, 0, -.02 * k))
    tube(p + '_ElevScrew', screw_top, (0, foot_y + .12 * k, .18 * k), [(0, .022 * k), (1, .022 * k)], 'Steel', root, n=6)
    for side in (-1, 1):
        top = yoke + Vector((side * .15 * k, 0, 0))
        foot = Vector((side * spread, foot_y, .03 * k))
        tube(f'{p}_Leg{side}', top, foot, [(0, .02 * k), (1, .018 * k)], 'Dark', root, n=6)
        box(f'{p}_Foot{side}', (.07 * k, .1 * k, .02 * k), tuple(foot - Vector((0, 0, .02 * k))), 'Dark', root)
    tube(p + '_Chain', Vector((-spread * .6, foot_y + .06 * k, .2 * k)),
         Vector((spread * .6, foot_y + .06 * k, .2 * k)), [(0, .008 * k), (1, .008 * k)], 'Steel', root, n=4)
    # Sight on the left of the yoke, angled toward the target.
    box(p + '_SightArm', (.12 * k, .03 * k, .03 * k), tuple(yoke + Vector((-.22 * k, 0, .04 * k))), 'Dark', root)
    box(p + '_Sight', (.06 * k, .12 * k, .09 * k), tuple(yoke + Vector((-.3 * k, -.02 * k, .09 * k))), 'Gear', root)
    cyl(p + '_SightLens', .02 * k, .03 * k, tuple(yoke + Vector((-.3 * k, .055 * k, .12 * k))), 'Y', 'Dark', root, segs=8)
    # Ready rounds: open ammo cases beside the baseplate with finned bombs on top.
    for c in range(cases):
        loc = Vector((plate_r + .35 * k + c * .3 * k, .25 * k, .09 * k))
        box(f'{p}_Case{c}', (.24 * k, .5 * k, .18 * k), tuple(loc), 'Tan', root)
        box(f'{p}_CaseLid{c}', (.25 * k, .5 * k, .02 * k), tuple(loc + Vector((.0, 0, .1 * k))), 'Gear', root)
        bomb = loc + Vector((0, 0, .1 * k + bore * .55))
        half = Vector((0, length * .2, 0))
        tube(f'{p}_Bomb{c}', bomb + half, bomb - half,
             [(0, bore * .2), (.15, bore * .5), (.55, bore * .5), (.8, bore * .3), (1, bore * .3)], 'Shell', root, n=10)
        tube(f'{p}_Fuze{c}', bomb - half * 1.18, bomb - half, [(0, .005), (1, bore * .2)], 'Fuze', root, n=8)
        box(f'{p}_Fins{c}', (bore * .9, length * .06, bore * .9), tuple(bomb + half * .95), 'Shell', root)

bpy.context.view_layer.update()
result = {'tris': stats()['tris']}
for p, root in ROOTS.items():
    parts = [o for o in root.children_recursive if o.type == 'MESH']
    pts = [root.matrix_world.inverted() @ o.matrix_world @ Vector(c) for o in parts for c in o.bound_box]
    tip = bpy.data.objects[p + '_Muzzle'].location
    assert min(q.z for q in pts) > -.1 and max(q.z for q in pts) < 1.75, (p, 'height')
    assert tip.y < 0 and abs(tip.x) < 1e-6, (p, 'fires toward -Y')
    result[p] = {'parts': len(parts), 'muzzle': [round(v, 3) for v in tip],
                 'extent': [round(max(abs(q.x) for q in pts), 2), round(max(abs(q.y) for q in pts), 2)]}
assert result['tris'] < 6000, result
