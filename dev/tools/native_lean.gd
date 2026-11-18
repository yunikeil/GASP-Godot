extends SceneTree

# Extract the three static poses from the local Neutral archive.
const Profile = preload("res://mechanics/character/full_body/lean_profile.gd")

func _read(path: String, data: Profile) -> Array[Transform3D]:
	var doc := FBXDocument.new()
	var state := FBXState.new()
	if doc.append_from_file(path,state) != OK:
		return []
	var scene := doc.generate_scene(state,30,false,false)
	var rig: Skeleton3D = scene.find_child("Skeleton3D",true,false)
	var player: AnimationPlayer = scene.find_child("AnimationPlayer",true,false)
	var animation := player.get_animation(player.get_animation_list()[0])
	var transforms: Array[Transform3D] = []
	var first := data.bones.is_empty()
	for i in rig.get_bone_count():
		var bone := rig.get_bone_name(i)
		if first:
			data.bones.append(bone)
		else:
			assert(data.bones[i]==bone)
		var track := NodePath("Skeleton3D:"+bone)
		var pos := animation.find_track(track, Animation.TYPE_POSITION_3D)
		var rot := animation.find_track(track, Animation.TYPE_ROTATION_3D)
		assert(pos>=0 and rot>=0)
		var q := animation.rotation_track_interpolate(rot,0.)
		var p := animation.position_track_interpolate(pos,0.)
		var parent := rig.get_bone_parent(i)
		var basis := Basis(q)
		if parent >= 0:
			# Direct children are rebased onto the motion player's neutral root.
			if rig.get_bone_parent(parent)<0:
				p = transforms[parent].basis*p
			basis = transforms[parent].basis*basis
		transforms.append(Transform3D(basis.orthonormalized(),p))
	scene.free()
	return transforms

func _delta(ref: Array[Transform3D], pose: Array[Transform3D]) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	for i in ref.size():
		var rot := pose[i].basis*ref[i].basis.transposed()
		result.append(Transform3D(rot.orthonormalized(),pose[i].origin-ref[i].origin))
	return result

func _initialize() -> void:
	var prefix := OS.get_environment("GASP_ARCHIVE").path_join("Poses/M_Neutral_Run_Lean_Pose_")
	var profile := Profile.new()
	var base := _read(prefix+"Base.fbx",profile)
	var left := _read(prefix+"Left.fbx",profile)
	var right := _read(prefix+"Right.fbx",profile)
	if base.is_empty() or left.size()!=base.size() or right.size()!=base.size():
		push_error("Missing or incompatible additive lean poses in GASP_ARCHIVE")
		quit(1)
		return
	profile.left = _delta(base,left)
	profile.right = _delta(base,right)
	var err := ResourceSaver.save(profile,"res://mechanics/character/full_body/running_lean.res")
	print("Mesh-space lean, ",base.size()," bones, save ",error_string(err))
	quit(err)
