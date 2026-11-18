extends SceneTree

const Bank = preload("res://mechanics/character/full_body/bank.gd")


func _initialize():
	var extras := "--interactions" in OS.get_cmdline_user_args()
	var folder := "res://.godot/interactions/" if extras else "res://.godot/traversal/"
	var library := "--library" in OS.get_cmdline_user_args()
	if library: folder = "res://.godot/library/"
	var bank := Bank.new()
	bank.bones = PackedStringArray(JSON.parse_string(FileAccess.get_file_as_string(folder+"bones.json"))[0])
	var chunk := preload("res://mechanics/character/full_body/sequences.gd").new()
	bank.chunks.append(chunk)
	var clips: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder+"catalog.json"))
	for name in clips:
		var file := str(name)+".bin"
		var key := str(name).trim_prefix("M_Neutral_Traversal_")
		if library: key = str(name)
		if extras: key = key.trim_prefix("M_interaction_").trim_prefix("M_Neutral_")
		var raw := FileAccess.get_file_as_bytes(folder+"samples/"+file)
		var rows := FileAccess.get_file_as_bytes(folder+"search/"+file).to_vector3_array()
		if raw.size() != int(clips[name][1])*bank.bones.size()*Bank.CHANNELS*4 or rows.size()!=int(clips[name][1])*Bank.WIDTH:
			push_error("Incomplete traversal clip "+key)
			quit(1)
			return
		chunk.data[key] = raw.compress(FileAccess.COMPRESSION_ZSTD)
		bank.features[key] = rows
	if clips.size()!=(491 if library else 26 if extras else 44):
		quit(1)
		return
	print(folder," clips ",clips.size())
	quit(ResourceSaver.save(bank,"res://mechanics/character/full_body/"+("library.res" if library else "interactions.res" if extras else "traversal.res"),ResourceSaver.FLAG_COMPRESS))
