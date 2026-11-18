extends SceneTree
# Offline extraction with Godot's own ufbx importer keeps the skin and
# animation on identical local axes, including twist bones and fingers.
var out := "res://.godot/native/"
const GROUPS := ["Walk","Run","Sprint","Jump","Crouch","Idle","Slide"]
var order: Array[String] = []
var parents: Array[int] = []

func _initialize():
	var folder := OS.get_environment("GASP_ARCHIVE").replace("\\","/") + "/"
	var list := FileAccess.open(folder+"manifest.csv",FileAccess.READ)
	if not list:
		quit(1)
		return
	list.get_line()
	var count := 0
	var library := "--library" in OS.get_cmdline_user_args()
	var more: Array = JSON.parse_string(FileAccess.get_file_as_string("res://.godot/extras.json")) if library else []
	var extras := "--interactions" in OS.get_cmdline_user_args()
	var traversal := "--traversal" in OS.get_cmdline_user_args()
	var dense: Dictionary = {} if traversal or extras or library else JSON.parse_string(FileAccess.get_file_as_string(out+"dense.json"))
	if library: out = "res://.godot/library/"
	elif extras: out = "res://.godot/interactions/"
	elif traversal: out = "res://.godot/traversal/"
	var include := {}
	for group in dense.values():
		for label in group: include[label] = true
	DirAccess.make_dir_recursive_absolute(out+"samples")
	while not list.eof_reached():
		var row := list.get_csv_line(";")
		if row.size()<2: continue
		if library:
			if not row[0].get_file() in more: continue
		elif extras:
			if row[0].get_slice("/",0) not in ["Interactions","Avoidance"]: continue
		elif traversal:
			if not row[0].begins_with("Traversal/"): continue
		elif not row[0].get_slice("/",0) in GROUPS and not include.has(row[0].get_file()):
			continue
		var key := row[0].get_file()
		if not extras and not library and not key.begins_with("M_Neutral_"):
			continue
		var path := out+"samples/"+key+".bin"
		if "--resume" in OS.get_cmdline_user_args() and not order.is_empty() and FileAccess.file_exists(path):
			count += 1
			continue
		var doc := FBXDocument.new()
		var state := FBXState.new()
		if doc.append_from_file(folder+row[0]+".fbx",state)!=OK:
			quit(1)
			return
		var scene := doc.generate_scene(state,30,false,false)
		var rig: Skeleton3D = scene.find_child("Skeleton3D",true,false)
		var player: AnimationPlayer = scene.find_child("AnimationPlayer",true,false)
		if order.is_empty():
			for i in rig.get_bone_count():
				order.append(rig.get_bone_name(i))
				parents.append(rig.get_bone_parent(i))
			var meta := FileAccess.open(out+"bones.json",FileAccess.WRITE)
			meta.store_string(JSON.stringify([order,parents]))
			meta.close()
		var a := player.get_animation(player.get_animation_list()[0])
		var frames := int(row[1])+1
		var data := PackedFloat32Array()
		data.resize(frames*order.size()*7)
		var failed := false
		for i in order.size():
			var track := NodePath("Skeleton3D:"+order[i])
			var pos := a.find_track(track, Animation.TYPE_POSITION_3D)
			var rot := a.find_track(track, Animation.TYPE_ROTATION_3D)
			if pos<0 or rot<0:
				push_error(key+" missing "+str(track))
				failed = true
				break
			for j in frames:
				var p := a.position_track_interpolate(pos,j/30.)
				var q := a.rotation_track_interpolate(rot,j/30.)
				var offset := (j*order.size()+i)*7
				data[offset]=p.x
				data[offset+1]=p.y
				data[offset+2]=p.z
				data[offset+3]=q.x
				data[offset+4]=q.y
				data[offset+5]=q.z
				data[offset+6]=q.w
		scene.free()
		if failed:
			quit(1)
			return
		var f := FileAccess.open(path,FileAccess.WRITE)
		f.store_buffer(data.to_byte_array())
		f.close()
		count += 1
		if count%100==0: print(count," sequences")
	print("FBX samples ",count)
	quit(0 if count==(more.size() if library else 26 if extras else (44 if traversal else 827)) else 1)
