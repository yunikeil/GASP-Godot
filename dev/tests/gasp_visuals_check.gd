extends "res://dev/tests/gasp_test.gd"

const Visuals := preload("res://integrations/gasp_visuals.gd")

func test() -> void:
	var lab = preload("res://scenes/demos/default_level.tscn").instantiate()
	root.add_child(lab)
	await frames(32)
	var body = lab.get_node("FullBody")
	var rig: Skeleton3D = body.rig
	var visuals: Visuals = lab.visuals
	lab.gear.loadout.select(&"carbine")
	await frames(64)
	check(lab.gear.loadout.held, "Unable to equip carbine")
	var gun: Node3D = lab.gear.visuals[&"carbine"][0]
	for label in ["Manny", "Quinn", "UEFN Mannequin"]:
		var before := gun.transform
		check(visuals.cycle() == label, "Wrong model selection")
		check(gun.transform.is_equal_approx(before), "Selection moved weapon")
		check(lab.gear.right.rig == rig and lab.gear.left.rig == rig, "Selection changed wrist rig")
		var visible_meshes := 0
		for mesh: MeshInstance3D in rig.find_children("*","MeshInstance3D",true,false):
			if not mesh.is_visible_in_tree():
				continue
			visible_meshes += 1
			check(mesh.get_node(mesh.skeleton) == rig,"Visible mesh skin lost its skeleton")
			if label != "UEFN Mannequin":
				check(mesh.name == label and mesh.skin.get_bind_count() == 89, "Wrong alternate skin")
				for bind in mesh.skin.get_bind_count():
					check(rig.find_bone(mesh.skin.get_bind_name(bind)) >= 0,"Unmapped skin bone")
		check(visible_meshes == 1, "Missing or overlapping skins")
		await frames(4)
	press(KEY_W,true)
	visuals.cycle()
	await frames(30)
	check(lab.walker.velocity.length() > 1., "Control stopped after switching models")
	press(KEY_W,false)
	check(mouse == Input.mouse_mode, "Mouse capture")
	print("Checked three skins, named binds, weapon mounts and locomotion")
	lab.queue_free()
	await frames(3)
	quit(1 if failed else 0)
