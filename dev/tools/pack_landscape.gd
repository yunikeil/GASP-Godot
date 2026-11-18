extends SceneTree
# Bake once from export_landscape.py. Both surfaces use the original UE
# vertex lattice, centred on the same transform as the physics height map.
const DATA = preload("res://dev/tools/parkour_height.json")
const GRID = preload("res://scenes/demos/course_grid.gdshader")

func _initialize() -> void:
	var source: Dictionary = DATA.data
	var width := int(source.columns)
	var depth := int(source.rows)
	var step := float(source.step)
	if source.millimeters.size() != width*depth or step<=0.:
		push_error("Incomplete landscape")
		quit(1)
		return
	var heights := PackedFloat32Array()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	heights.resize(width*depth)
	vertices.resize(width*depth)
	normals.resize(width*depth)
	for row in depth:
		for col in width:
			var i := row*width+col
			heights[i] = float(source.millimeters[i])*.001/step
			vertices[i] = Vector3(col-(width-1)*.5,heights[i],row-(depth-1)*.5)
			if col+1<width and row+1<depth:
				indices.append_array(PackedInt32Array([i,i+1,i+width,i+1,i+width+1,i+width]))
	for row in depth:
		for col in width:
			var i := row*width+col
			var dx := vertices[i+int(col<width-1)]-vertices[i-int(col>0)]
			var dz := vertices[i+width*int(row<depth-1)]-vertices[i-width*int(row>0)]
			normals[i] = dz.cross(dx).normalized()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var mat := ShaderMaterial.new()
	mat.shader = GRID
	mat.set_shader_parameter("tint",Color("45b779"))
	mat.set_shader_parameter("landscape",true)
	mesh.surface_set_material(0,mat)
	var root_node := StaticBody3D.new()
	root_node.name = "Landscape"
	root_node.position = Vector3(source.x,0.,source.z)
	var view := MeshInstance3D.new()
	view.name = "Surface"
	view.mesh = mesh
	view.scale = Vector3.ONE*step
	root_node.add_child(view)
	view.owner = root_node
	var shape := HeightMapShape3D.new()
	shape.map_width = width
	shape.map_depth = depth
	shape.map_data = heights
	var collider := CollisionShape3D.new()
	collider.name = "Ground"
	collider.shape = shape
	collider.scale = Vector3.ONE*step
	root_node.add_child(collider)
	collider.owner = root_node
	var scene := PackedScene.new()
	var result := scene.pack(root_node)
	root_node.free()
	if result==OK:
		result = ResourceSaver.save(scene,"res://scenes/demos/parkour_landscape.scn",ResourceSaver.FLAG_COMPRESS)
	print("Baked ",vertices.size()," heights, ",indices.size()/3," triangles, result ",result)
	quit(result)
