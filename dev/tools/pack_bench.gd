extends SceneTree

func _initialize():
	var doc := FBXDocument.new()
	var state := FBXState.new()
	state.set_handle_binary_image(0)
	if doc.append_from_file(ProjectSettings.globalize_path("res://.godot/gasp_audit/bench.fbx"),state)!=OK:
		quit(1)
		return
	var model := doc.generate_scene(state,30,false,false)
	var instance := model.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D
	var mesh := instance.mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("bf694a")
	material.roughness = .73
	mesh.surface_set_material(0,material)
	var back := Vector3.ZERO
	var count := 0
	for p in mesh.get_faces():
		if p.z>.70:
			back += p
			count+=1
	print("Back centre ",back/count)
	var result := ResourceSaver.save(mesh,"res://scenes/demos/bench.res",ResourceSaver.FLAG_COMPRESS)
	model.free()
	quit(result)
