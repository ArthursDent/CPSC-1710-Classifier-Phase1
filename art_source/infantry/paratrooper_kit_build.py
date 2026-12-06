"""Paratrooper parachute and 12-jumper stick formation (PT), 2026-12-06.

Run after opening art_source/infantry/rifleman.blend and exec'ing art_source/pipeline/model_kit.py; then save as
art_source/infantry/paratrooper_kit.blend (the rifleman stays as a fit reference and is never exported) and run
paratrooper_kit_export.py.

PT_Parachute_Root: round canopy, suspension lines, risers to the rest-pose shoulders, chest reserve and a front
rucksack. Authored in the rifleman's frame (feet at the origin, front -Y), so it attaches as an identity child of
the rifleman's root, not a bone socket: a canopy 7 m up would swing with every chest-bone move in the clips.

PT_Stick_Root: slot empties PT_Slot00..11 for one rifle squad (12 members) leaving a C-130 flying -Y through
both jump doors alternately. Slot 00 jumped first, so it sits at the origin, lowest and furthest back; later
jumpers are further along the track (-Y) and higher. Spacing is game-compressed, not real drop spacing.
"""
import bpy, bmesh, math
from mathutils import Vector

kit_begin('Paratrooper', 'PT')
for key, color in {'Canopy': (.20, .23, .13, 1), 'Line': (.55, .55, .5, 1), 'Riser': (.10, .11, .07, 1),
                   'Gear': (.16, .15, .09, 1), 'Dark': (.025, .025, .022, 1)}.items():
    mat(key, color)

# --- Parachute ---------------------------------------------------------------------------------
P = empty('PT_Parachute_Root', (0, 0, 0))
P.empty_display_size = .3
TOP, SKIRT, RADIUS, SEGS, RINGS = 7.3, 5.7, 3.4, 16, 4
bm = bmesh.new()
apex = bm.verts.new((0, 0, TOP))
rings = []
for j in range(1, RINGS + 1):
    phi = math.radians(78) * j / RINGS
    r = RADIUS * math.sin(phi) / math.sin(math.radians(78))
    z = TOP - (TOP - SKIRT) * (1 - math.cos(phi)) / (1 - math.cos(math.radians(78)))
    rings.append([bm.verts.new((r * math.cos(i * math.tau / SEGS), r * math.sin(i * math.tau / SEGS), z))
                  for i in range(SEGS)])
for i in range(SEGS):
    bm.faces.new((apex, rings[0][i], rings[0][(i + 1) % SEGS]))
for a, b in zip(rings, rings[1:]):
    for i in range(SEGS):
        k = (i + 1) % SEGS
        bm.faces.new((a[i], b[i], b[k], a[k]))
# No reversed underside copy: it z-fought in Godot. Kit materials keep backface culling off, so glTF marks them double-sided.
canopy = bpy.data.meshes.new('PT_Canopy')
bm.to_mesh(canopy)
bm.free()
canopy.materials.append(mat('Canopy'))
o = bpy.data.objects.new('PT_Canopy', canopy)
KIT['col'].objects.link(o)
o.parent = P
cyl('PT_Vent', .35, .06, (0, 0, TOP + .02), 'Z', 'Dark', P, segs=10)

SHOULDER = {-1: Vector((-.17, .02, 1.45)), 1: Vector((.17, .02, 1.45))}
CONFLUENCE = {s: Vector((s * .22, .03, 2.15)) for s in (-1, 1)}
for s in (-1, 1):
    tube(f'PT_Riser{s}', SHOULDER[s], CONFLUENCE[s], [(0, .022), (1, .018)], 'Riser', P, n=4)
for i in range(SEGS):
    a = i * math.tau / SEGS
    skirt = Vector((RADIUS * math.cos(a), RADIUS * math.sin(a), SKIRT))
    side = 1 if math.cos(a) >= 0 else -1   # each line runs to the riser on its own side
    tube(f'PT_Line{i:02d}', CONFLUENCE[side], skirt, [(0, .008), (1, .008)], 'Line', P, n=3, caps=False)
# Chest reserve and a front-slung rucksack, below the rifle arms' rest position.
box('PT_Reserve', (.30, .12, .20), (0, -.19, 1.12), 'Gear', P)
box('PT_ReserveHandle', (.12, .02, .03), (0, -.255, 1.12), 'Dark', P)
box('PT_Ruck', (.34, .20, .36), (0, -.24, .72), 'Gear', P)
box('PT_RuckStrap', (.36, .21, .04), (0, -.24, .82), 'Dark', P)
for s in (-1, 1):
    box(f'PT_Harness{s}', (.05, .03, .55), (s * .1, -.15, 1.25), 'Riser', P)

# --- Stick formation -----------------------------------------------------------------------------
S = empty('PT_Stick_Root', (12, 0, 0))
S.empty_display_size = 1
ALONG, LATERAL, CLIMB = 12.0, 9.0, 3.0   # metres per jumper along track, door-line half spacing, height step
for i in range(12):
    door = -1 if i % 2 == 0 else 1       # left door first, then alternate
    slot = empty(f'PT_Slot{i:02d}', (door * LATERAL, -i * ALONG, i * CLIMB), parent=S)
    slot.empty_display_size = .8
    slot.empty_display_type = 'SINGLE_ARROW'

bpy.context.view_layer.update()
parts = [o for o in P.children if o.type == 'MESH']
pts = [o.matrix_world @ Vector(c) for o in parts for c in o.bound_box]
assert max(p.z for p in pts) < TOP + .2 and min(p.z for p in pts) > .5, 'parachute bounds'
tris = sum(len(p.vertices) - 2 for o in parts for p in o.data.polygons)
assert tris < 1500, tris
result = {'parachute_tris': tris, 'slots': 12}
