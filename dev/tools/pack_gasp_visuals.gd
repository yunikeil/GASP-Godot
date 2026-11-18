extends SceneTree

const OUT := "res://mechanics/character/full_body/"
const SOURCE := "res://.godot/gasp_audit/"
const MODELS := {
	"Manny": ["575456","ac7a46"],
	"Quinn": ["465e66","95a9a0"],
}

func _initialize() -> void:
	var performer := (load(OUT+"performer.scn") as PackedScene).instantiate()
	var driver := performer.find_child("Skeleton3D",true,false) as Skeleton3D
	var skins := Node3D.new()
	skins.name = "GaspVisuals"
	for label in MODELS:
		if not _add_skin(skins,driver,label,MODELS[label]):
			skins.free()
			performer.free()
			quit(1)
			return
	var packed := PackedScene.new()
	var error := packed.pack(skins)
	if error == OK:
		error = ResourceSaver.save(packed,OUT+"visuals.scn",ResourceSaver.FLAG_COMPRESS)
	skins.free()
	performer.free()
	quit(error)

func _add_skin(skins: Node3D, driver: Skeleton3D, label: String, colors: Array) -> bool:
	var document := FBXDocument.new()
	var state := FBXState.new()
	state.set_handle_binary_image(GLTFState.HANDLE_BINARY_DISCARD_TEXTURES)
	if document.append_from_file(SOURCE+"SKM_"+label+"_Simple.fbx",state) != OK:
		return false
	var imported := document.generate_scene(state,30,false,false)
	var rig := imported.find_child("Skeleton3D",true,false) as Skeleton3D
	var mesh := rig.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D
	var skin := Skin.new()
	# Keep the original skin weights and per-bone bind coordinates. Applying
	# them through the shared rig aligns the feet and hands with gameplay.
	# The few extra cosmetic bones inherit motion from their nearest match.
	for i in mesh.skin.get_bind_count():
		var bone_name := mesh.skin.get_bind_name(i)
		var bone := rig.find_bone(bone_name) if bone_name != &"" else mesh.skin.get_bind_bone(i)
		var match_bone := bone
		while match_bone >= 0 and driver.find_bone(rig.get_bone_name(match_bone)) < 0:
			match_bone = rig.get_bone_parent(match_bone)
		if match_bone < 0:
			imported.free()
			return false
		var bind := mesh.skin.get_bind_pose(i)
		if match_bone != bone:
			bind = rig.get_bone_global_rest(match_bone).affine_inverse()*rig.get_bone_global_rest(bone)*bind
		skin.add_named_bind(rig.get_bone_name(match_bone),bind)
	mesh.skin = skin
	for i in mesh.mesh.get_surface_count():
		var material := StandardMaterial3D.new()
		material.resource_name = label+" "+("shell" if i == 0 else "trim")
		material.albedo_color = Color(colors[i])
		material.roughness = .62
		material.metallic = .22
		mesh.mesh.surface_set_material(i,material)
	mesh.owner = null
	mesh.reparent(skins,false)
	mesh.name = label
	mesh.owner = skins
	imported.free()
	print(label," surfaces ",mesh.mesh.get_surface_count()," mapped binds ",skin.get_bind_count())
	return true
