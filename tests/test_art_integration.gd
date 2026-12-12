extends "res://tests/test_production.gd"

const Drone = preload("res://prototype3d/drone_visual.gd")
const Save = preload("res://world/world_save.gd")
const Balance = preload("res://campaign/balance.gd")
const Field = preload("res://campaign/battlefield.gd")

func capture(label: String, point: Vector2, altitude: float) -> void:
	if "render" not in OS.get_cmdline_user_args(): return
	game.focus = World.to_metres(point)
	game.altitude = altitude
	game._update_camera()
	game._sync_units(0.0)
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://planning/media/world-art-integrated-"+label+".png") == OK,"Rendered "+label)

func _run() -> void:
	check(Balance.load_workbook(),"Workbook loads drone attack specifications")
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.forces._enemies.clear()
	game.set_fog(false)
	game.altitude = 150.0
	var f = game.forces
	var infantry: String = f.add_product("infantry",Vector2(310,250))
	game._sync_units(0.0)
	var rifle = game.unit_nodes[infantry].members[0].get_child(0)
	check(rifle.loadout() == ["rifleman","rifle",""],"World uses authored rifleman and rifle")
	rifle.update_motion(true,true,0,0.1)
	check(rifle.motion == "run_rifle","New rig plays running clip")
	rifle.update_motion(false,true,1,0.016)
	check(rifle.motion == "fire_rifle" and rifle.fire_remaining > 0,"New rig plays shot clip")
	rifle.update_motion(false,true,1,2.0)
	check(rifle.motion == "idle_rifle","New rig returns to idle")
	rifle.update_motion(true,true,1,0.1)
	var pose: Vector3 = rifle.pose(0.0)
	check(pose.y == rifle.row() and pose.x != pose.y and pose.z == 0.0,"A clip change starts from the old pose")
	pose = rifle.pose(1.0)
	check(pose.x == rifle.row() and pose.y != pose.x,"A running figure blends toward its next frame")
	rifle.update_motion(false,true,1,0.1)
	# Every figure is drawn through the crowd: one MultiMesh per loadout, each frame inside the pose texture.
	var crowd = game.get_node("InfantryCrowd")
	crowd._process(0.0)
	var batch: MultiMeshInstance3D = crowd.batches.get(rifle.loadout())
	check(batch != null and batch.multimesh.visible_instance_count >= f._units[infantry].members,"Crowd draws the rifle company in one batch")
	check(rifle.row() < crowd.poses.get_height() and crowd.clips["run_rifle"][1] > 1,"Clip frames lie inside the pose texture")
	var hips: int = game.RifleVisual.Crowd.sockets["Socket_Back"][0]
	var image: Image = crowd.poses.get_image()
	var first: int = crowd.clips["run_rifle"][0]
	check(image.get_pixel(hips*3+1,first) != image.get_pixel(hips*3+1,first+6),"Baked run clip moves the bones")
	# Kneeling in cover and fallen soldiers, through the normal world sync (render only).
	var squad_unit: Dictionary = f._units[infantry]
	squad_unit.dug_in = true
	game._sync_units(0.0)
	check(rifle.motion == "crouch_rifle","A still squad in cover kneels")
	squad_unit.dug_in = false
	game._sync_units(0.0)
	check(rifle.motion == "idle_rifle","It stands again out of cover")
	var full_hp: float = squad_unit.hp
	squad_unit.hp = full_hp*0.5
	game._sync_units(0.05)
	var down: int = game.bodies.size()
	check(down > 0 and game.bodies[0][0].motion == "die","Casualties leave fallen soldiers")
	game._sync_units(game.BODY_SECONDS+game.BODY_SINK)
	check(down > 0 and game.bodies.is_empty(),"Fallen soldiers are cleared after a while")
	squad_unit.hp = full_hp
	game._sync_units(0.0)
	check(absf(crowd.clips["run_rifle"][2]-2.0/3.0) < 0.01 and crowd.clips["run_rifle"][1] == 16,"The rifle run is the motion-captured clip")
	var sf: Node3D = game.RifleVisual.new()
	sf.variant = "sf"
	game.add_child(sf)
	var sf_mesh: ArrayMesh = crowd.mesh_for(sf.loadout(),crowd)
	check(sf.loadout() == ["sf_operator","sf_carbine",""] and sf_mesh.get_surface_count() == 1,"SF figure merges with its carbine into one surface")
	sf.free()
	var eng_id: String = f.add_product("engineer",Vector2(305,250))
	var cmd_id: String = f.add_product("commander",Vector2(315,250))
	var jav_id: String = f.add_product("infantry",Vector2(320,250))
	f.equip_javelin(jav_id)
	var sa7_id: String = f.add_product("infantry",Vector2(325,250))
	f.equip_sa7(sa7_id)
	var foe_eng_id: String = f.add_enemy_product("engineer",Vector2(335,250))
	var foe_jav_id: String = f.add_enemy_product("infantry",Vector2(340,250))
	f._enemies[foe_jav_id]["javelin"] = true
	await capture("infantry",Vector2(310,250),65.0)
	var tech_ids := {}
	for i in 5:
		var prod: String = ["technical","anti_armor","engineer_technical","uas_team_medium","uas_team_large"][i]
		tech_ids[prod] = f.add_product(prod,Vector2(300+i*6,262))
	var foe_tech: String = f.add_enemy_product("technical",Vector2(330,262))
	var ids := []
	for i in 3:
		var size: String = ["small","medium","large"][i]
		var product: String = ["drone_infantry","uas_team_medium","uas_team_large"][i]
		var operator_id: String = f.add_product(product,Vector2(310+i*15,275))
		for role: String in ["isr","fpv"]:
			var spec: Dictionary = f.drone_spec(role,size)
			game.economy.stockpiles[spec.stock] = 2
			var id: String = f.launch_drone(operator_id,role,size)
			check(id != "","Normal stock launch "+size+role)
			if id == "": continue
			f._units[id].position += Vector2(0,8 if role == "fpv" else -8)
			ids.append(id)
	game._sync_units(0.0)
	for prod: String in tech_ids:
		var tv = game.unit_nodes[tech_ids[prod]].members[0].get_child(0)
		check(tv.variant == prod and tv.body.scene_file_path.ends_with("/"+prod+".glb"),"World instantiates authored Technical variant "+prod)
	var foe_tv = game.enemy_nodes[foe_tech].members[0].get_child(0)
	check(foe_tv.hostile and foe_tv.hull.get_node("TeamMarking").material_override != game.unit_nodes[tech_ids.technical].members[0].get_child(0).hull.get_node("TeamMarking").material_override,"Hostile technical wears red marking")
	await capture("technicals",Vector2(315,262),75.0)
	for id: String in ids:
		var unit: Dictionary = f._units[id]
		var visual = game.unit_nodes[id].members[0].get_child(0)
		var expected: String = unit.drone_size+("_attack" if unit.drone_role == "fpv" else "_isr")
		check(visual.model_key == expected,"World selects "+expected)
		var bounds := Drone._bounds(visual.body,Transform3D.IDENTITY)
		check(is_equal_approx(maxf(bounds.size.x,bounds.size.z),Drone.DISPLAY_SPANS[unit.drone_size]),"Readable display span "+expected)
		var t: float = visual.player.current_animation_position
		visual.animate(0.1,false)
		check(visual.player.current_animation_position != t and visual.label.text.contains("LINK LOST"),"Authored prop animation and link label "+expected)
		for n in 40: visual.animate(0.07,true)
		check(visual.player.is_playing() and not visual.label.text.contains("LINK LOST"),"Looping prop animation "+expected)
		await capture(expected,unit.position+Vector2(0,-6),110.0)
	if not f._neutrals.is_empty():
		var truck_id: String = f._neutrals.keys()[0]
		f._neutrals[truck_id].position = Vector2(315,256)
		game.focus = World.to_metres(f._neutrals[truck_id].position)
		game._update_camera() # Off-camera rigs intentionally skip wheel updates.
		f._update_observations()
		game._sync_units(0.0)
		var truck_tv = game.neutral_nodes[truck_id].members[0].get_child(0)
		check(truck_tv.variant == "delivery_truck" and truck_tv.body.scene_file_path.ends_with("/delivery_truck.glb"),"World instantiates authored delivery truck")
		var before_t: float = truck_tv.travelled
		f._neutrals[truck_id].position += Vector2(3,0)
		await process_frame # Visible rig updates are capped to one per rendered frame.
		game._sync_units(0.1)
		if truck_tv.player != null:
			check(truck_tv.travelled > before_t,"Animated delivery truck wheels roll on travel")
		else:
			# The approved PBR pack merges wheels into the hull to reduce draws.
			game._sync_units(0.0)
			check(is_equal_approx(game.neutral_nodes[truck_id].group.position.x,World.to_metres(f._neutrals[truck_id].position).x),"Merged delivery truck follows world movement")
	# Infantry role gear and launchers (Package 4), for both factions.
	var eng_vis = game.unit_nodes[eng_id].members[0].get_child(0)
	check(eng_vis.loadout() == ["rifleman","rifle","engineer_pack"],"Engineer wears engineer_pack")
	var cmd_vis = game.unit_nodes[cmd_id].members[0].get_child(0)
	check(cmd_vis.loadout()[2] == "command_radio","Commander wears command_radio")
	var op_id := ""
	for u_id: String in f._units:
		if f._units[u_id].get("variant","") == "drone_infantry":
			op_id = u_id
			break
	var op_vis = game.unit_nodes[op_id].members[0].get_child(0)
	check(op_vis.loadout()[2] == "operator_pack","Drone operator wears operator_pack")
	check(op_vis.loadout()[1] == "drone_controller","Drone operator holds drone_controller")
	op_vis.controlling = true
	op_vis.update_motion(true,true,0,0.1)
	check(op_vis.motion == "walk_control","An operator with a drone up walks over the controller")
	op_vis.controlling = false
	op_vis.update_motion(true,true,0,0.1)
	check(op_vis.motion == "run","Drone operator plays unarmed run clip")
	var jav_vis = game.unit_nodes[jav_id].members[0].get_child(0)
	check(jav_vis.loadout()[1] == "javelin_launcher" and jav_vis.motion == "idle_heavy","Javelin squad member swaps to javelin_launcher and idle_heavy")
	jav_vis.update_motion(false,true,1,0.016)
	check(jav_vis.motion == "fire_heavy","Javelin member plays fire_heavy")
	var sa7_vis = game.unit_nodes[sa7_id].members[0].get_child(0)
	check(sa7_vis.loadout()[1] == "sa7_launcher" and sa7_vis.motion == "idle_heavy","SA-7 squad member swaps to sa7_launcher and idle_heavy")
	sa7_vis.update_motion(true,true,0,0.1)
	check(sa7_vis.motion == "run_heavy","SA-7 member plays run_heavy")
	f._update_observations()
	game._sync_units(0.0)
	var foe_eng_vis = game.enemy_nodes[foe_eng_id].members[0].get_child(0)
	var foe_jav_vis = game.enemy_nodes[foe_jav_id].members[0].get_child(0)
	check(foe_eng_vis.loadout()[2] == "engineer_pack","Hostile engineer gets role pack")
	check(foe_jav_vis.loadout()[1] == "javelin_launcher","Hostile Javelin squad gets launcher")
	# Tech-tree equipment: figures, weapons, prone, grenade throw and fast-rope.
	var kit_id: String = f.add_product("infantry",Vector2(300,244))
	var kit: Dictionary = f._units[kit_id]
	kit["equipment"] = ["machine_gun","body_armour","grenades","sniper"]
	kit["grenades_ammo"] = 12
	var team_id: String = f.add_product("sniper_team",Vector2(292,244))
	game._sync_units(0.0)
	var team: Array = game.unit_nodes[team_id].members.map(func(m): return m.get_child(0))
	var squad: Array = game.unit_nodes[kit_id].members.map(func(m): return m.get_child(0))
	check(squad[0].loadout() == ["rifleman_armour","rifle","grenade_pouches"],"Armoured riflemen carry grenade pouches")
	check(squad[1].loadout()[1] == "machine_gun" and squad[1].motion == "prone_deploy","Stationary gunner deploys prone, bipod down")
	check(team.size() == 3 and team.all(func(v): return v.loadout()[0] == "ghillie_sniper") and team[0].loadout()[1] == "sniper_rifle" and team[1].loadout()[1] == "spotting_scope","Sniper Team is three ghillie soldiers")
	check(squad[2].loadout()[0] == "rifleman_armour","A host squad listing the sniper keeps its own uniforms")
	for figure in squad: figure.update_motion(false,true,0,3.5)
	check(squad[1].motion == "prone_aim","Deploy ends in the prone aim")
	squad[1].update_motion(false,true,1,0.016)
	check(squad[1].motion == "prone_fire","Prone gunner fires lying down")
	kit.grenades_ammo = 11
	game._sync_units(0.1)
	check(squad.any(func(v): return v.motion == "throw_rifle"),"A spent grenade plays one throw")
	crowd._process(0.0)
	check(crowd.batches.has(squad[1].loadout()),"Crowd builds the machine-gun loadout")
	var folded: ArrayMesh = crowd.mesh_for(["rifleman","machine_gun|folded",""],crowd)
	check(folded.get_aabb() != crowd.mesh_for(["rifleman","machine_gun",""],crowd).get_aabb(),"Carried gun folds its bipod")
	check(f.submit_move(kit_id,kit.position+Vector2(20,0)),"Gunner accepts a normal movement order")
	f.step(0.1)
	game._sync_units(0.1)
	check(squad[1].motion == "prone_up" and squad[1].loadout()[1] == "machine_gun|folded","Actual movement gets the gunner up")
	kit.destination = null
	kit.route = PackedVector2Array()
	kit.equipment = []
	game._sync_units(0.1)
	check(squad[1].loadout() == ["rifleman","rifle",""],"Removed equipment leaves a plain rifleman")
	var heli_id: String = f.add_product("chinook",Vector2(300,232))
	var heli: Dictionary = f._units[heli_id]
	heli["landed"] = false
	var rider_id: String = f.add_product("infantry",Vector2(300,232))
	var rider: Dictionary = f._units[rider_id]
	f._units.erase(rider_id)
	heli["cargo"] = [rider]
	game._sync_units(0.0)
	heli.cargo = []
	rider.position = Vector2(309,232)
	f._units[rider_id] = rider
	game._sync_units(0.0)
	game._sync_units(1.0)
	var first_man: Node3D = game.unit_nodes[rider_id].members[0]
	check(first_man.get_child(0).motion == "rope_slide" and first_man.position.y > 5.0,"Hover unload slides soldiers down the rope")
	check(game.unit_nodes[heli_id].members[0].find_child("FastRope",true,false) != null,"Helicopter drops its ropes")
	await capture("fast-rope",Vector2(302,232),110.0)
	for i in 120: game._sync_units(0.1)
	check(not game.unit_nodes[rider_id].has("rope") and first_man.get_child(0).motion == "idle_rifle" and first_man.position.y < 5.0,"Squad reforms on the ground")
	await process_frame
	check(game.unit_nodes[heli_id].members[0].find_child("FastRope",true,false) == null,"Ropes go when the last soldier is down")
	for id: String in [kit_id,team_id,heli_id,rider_id]: f._units.erase(id)
	game._sync_units(0.0)
	# Defensive works (Package 6): non-duplicating wall posts & perimeter minefield markers + enemy fog hiding.
	var work_view = game.production_view
	var wall_base := Field.fine_key(f._units[eng_id].position+Vector2(30,0))
	var wall_cells := Forces.wall_cells(wall_base,wall_base+Vector2i(2,0))
	for wc: Vector2i in wall_cells:
		f.work_sites[wc] = {"kind":"wall","position":Field.key_center(wc),"remaining":5.0,"attended":false,"axis":Vector2i.RIGHT}
	work_view._sync_works()
	var count_posts := func(cells: Array[Vector2i]) -> int:
		var n := 0
		for c: Vector2i in cells:
			var r: Node3D = work_view.work_nodes[c].root
			for child: Node in r.get_children():
				if child.scene_file_path.ends_with("/wall_joint_post.glb"):
					n += 1
		return n
	check(wall_cells.all(func(c: Vector2i) -> bool: return work_view.work_nodes.has(c)),"Three wall site pieces render")
	check(count_posts.call(wall_cells) == 4,"Three connected 5 m wall sites share internal joints (4 posts, got %d)" % count_posts.call(wall_cells))
	for wc: Vector2i in wall_cells:
		f.work_sites.erase(wc)
		f.field.structures[wc] = "wall"
		f.wall_axes[wc] = Vector2i.RIGHT
	work_view._sync_works()
	check(count_posts.call(wall_cells) == 4,"Three finished 5 m wall pieces share internal joints (4 posts)")
	f.field.structures.erase(wall_cells[1])
	work_view._sync_works()
	var end_pair: Array[Vector2i] = [wall_cells[0],wall_cells[2]]
	check(count_posts.call(end_pair) == 4,"Breaching middle wall restores end posts on both remaining segments")
	var ns_base := wall_base+Vector2i(0,4)
	for dy in 2:
		var nc := ns_base+Vector2i(0,dy)
		f.field.structures[nc] = "wall"
		f.wall_axes[nc] = Vector2i.DOWN
	work_view._sync_works()
	check(count_posts.call(Forces.wall_cells(ns_base,ns_base+Vector2i(0,1))) == 3,"Two adjacent N-S wall pieces share their meeting post cleanly")
	var mine_a := wall_base+Vector2i(-1,8)
	var mine_b := wall_base+Vector2i(0,8)
	var foe_mine := Field.fine_key(Field.BOUNDS.end-Vector2(20,20))
	f.field.structures[mine_a] = "minefield"
	f.field.structures[mine_b] = "minefield"
	game.set_fog(true)
	f._update_observations()
	f.work_sites[foe_mine] = {"kind":"minefield","position":Field.key_center(foe_mine),"remaining":5.0,"attended":false,"side":"red"}
	work_view._sync_works()
	check(not work_view.work_nodes.has(foe_mine),"Unspotted hostile minefield stays hidden in normal play")
	f.work_sites[foe_mine].position = f._units[eng_id].position
	work_view._sync_works()
	check(work_view.work_nodes.has(foe_mine),"Spotted hostile minefield site renders")
	f.work_sites[foe_mine].position = Field.key_center(foe_mine)
	work_view._sync_works()
	var ma_markers: Node3D = work_view.work_nodes[mine_a].root.get_node("Markers")
	var mb_markers: Node3D = work_view.work_nodes[mine_b].root.get_node("Markers")
	var right_edge_markers := ma_markers.get_children().filter(func(c: Node) -> bool: return c.name.begins_with("WarningSign_1") or c.name.begins_with("MarkerStake_1")).size()
	var left_edge_markers := mb_markers.get_children().filter(func(c: Node) -> bool: return c.name.begins_with("WarningSign_0") or c.name.begins_with("MarkerStake_0")).size()
	check(right_edge_markers == 0 and left_edge_markers == 0,"Adjacent minefield tiles omit shared interior markers")
	check(work_view.work_nodes[mine_a].root.get_node("GroundDetail").get_child_count() == 4,"Finished minefield keeps ground detail")
	f.work_sites.erase(foe_mine)
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "","Save/load with all six drone variants")
	for id: String in ids:
		var visual = game.unit_nodes[id].members[0].get_child(0)
		check(visual.model_key.begins_with(f._units[id].drone_size),"Restore rebuilds correct drone size")
	check(game.production_view.work_nodes.has(mine_a) and game.production_view.work_nodes.has(wall_cells[0]),"Save/load restores wall and minefield visuals")
	game.free()
	if failures == 0: print("PASS: new infantry rig/rifle and all six normal drone launches, sizing, animation and restore")
	quit(1 if failures else 0)
