"""120 mm mortar carrier: unarmed pickup for one six-person 120 mm mortar team.

Fresh Blender file after model_kit.py, __file__ set to this path. The mortar itself
dismounts with its team (assets/models/infantry/mortar_120mm.glb); the bed carries crew
benches and ready-round containers. No gun or muzzle node (planning/mortars-artillery.md).
"""
from pathlib import Path
exec(Path(__file__).with_name('technical_build.py').read_text())
for obj in list(gun.children_recursive)+[gun,bpy.data.objects['TP_Pedestal'],bpy.data.objects['TP_CargoBox']]:
    bpy.data.objects.remove(obj,do_unlink=True)
for obj in list(KIT['col'].all_objects):
    if obj.name.startswith('TP_CargoStrap'): bpy.data.objects.remove(obj,do_unlink=True)
for obj in list(KIT['col'].all_objects):
    if obj.name.startswith('TP_'): obj.name='MT_'+obj.name[3:]
KIT['root'].name='MortarTechnical_Root'
KIT['col'].name='MortarTechnical'
KIT.update(unit='MortarTechnical',prefix='MT')
for material in bpy.data.materials:
    if material.name.startswith('M_TP_'): material.name='M_MT_'+material.name[5:]
for action in bpy.data.actions:
    if action.name.startswith('TP_'): action.name='MT_'+action.name[3:]
mat('Ammo',(.16,.17,.10,1))
mat('Tan',(.42,.35,.22,1))
mat('Mark',(.65,.72,.68,1))

# Crew benches along both bed sides, facing inward, with a low backrest on the rail.
for side in (-1,1):
    tag='L' if side<0 else 'R'
    box(f'MT_Bench{tag}',(.34,1.5,.06),(side*.68,1.78,1.36),'Wood',hull)
    for y in (1.15,2.4):
        box(f'MT_BenchLeg{tag}{y}',(.05,.05,.3),(side*.68,y,1.2),'Steel',hull)
    box(f'MT_Backrest{tag}',(.05,1.5,.16),(side*.86,1.78,1.6),'Wood',hull)

# Ready-round rack across the bed front: two layers of 120 mm containers with end caps.
box('MT_RackFrame',(1.7,.5,.06),(0,.95,1.07),'Steel',hull)
for layer in range(2):
    for i in range(5):
        x=-.64+i*.32
        z=1.2+layer*.27
        cyl(f'MT_Round{layer}{i}',.12,.44,(x,.95,z),'Y','Ammo',hull,segs=10)
        cyl(f'MT_RoundCap{layer}{i}',.125,.04,(x,.72,z),'Y','Tan',hull,segs=10)
for x in (-.82,.82):
    box(f'MT_RackPost{x}',(.05,.5,.6),(x,.95,1.38),'Steel',hull)
box('MT_RackStrap',(1.7,.06,.03),(0,.95,1.65),'Trim',hull)

# Spare charge cases at the tailgate end, between the benches.
for i,x in enumerate((-.2,.2)):
    box(f'MT_ChargeCase{i}',(.34,.48,.28),(x,2.15,1.18),'Tan',hull)
    box(f'MT_ChargeLid{i}',(.35,.49,.025),(x,2.15,1.335),'Trim',hull)

# Door badge: mortar tube on a baseplate, so the carrier reads apart from the UAS pickups.
for side in (-1,1):
    box(f'MT_UnitBadge{side}',(.024,.48,.29),(side*.966,-.16,1.18),'Ammo',hull)
    box(f'MT_BadgeTube{side}',(.02,.05,.24),(side*.984,-.13,1.19),'Mark',hull,rot=(-.5,0,0))
    box(f'MT_BadgePlate{side}',(.02,.26,.03),(side*.984,-.16,1.07),'Mark',hull)

bpy.context.view_layer.update()
points=[o.matrix_world @ Vector(c) for o in KIT['col'].all_objects if o.type=='MESH' for c in o.bound_box]
assert all(abs(p.x)<1.3 and abs(p.y)<2.85 and -.035<=p.z<2.4 for p in points),'Unexpected mortar carrier bounds'
assert bpy.data.objects.get('gun') is None,'Mortar carrier must be unarmed'
result=stats()
assert result['tris']<4000,result
