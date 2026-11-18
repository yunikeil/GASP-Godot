extends "res://dev/tests/gasp_test.gd"

const Data = preload("res://dev/tools/parkour_height.json")

func test():
	var lab = preload("res://scenes/demos/default_level.tscn").instantiate()
	root.add_child(lab)
	await frames(24)
	var land := lab.get_node("Course/Landscape") as StaticBody3D
	var surface := land.get_node("Surface") as MeshInstance3D
	var geometry := surface.mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = geometry[Mesh.ARRAY_VERTEX]
	var heights: Array = Data.data.millimeters
	check(positions.size()==62001,"Unexpected terrain resolution")
	var world := land.get_world_3d().direct_space_state
	var peak := Vector3.ZERO
	var rays := 0
	var worst := 0.
	for i in positions.size():
		var vertex := surface.to_global(positions[i])
		var expected := Vector3(21.+(i%249)*.25,heights[i]*.001,-39.+floori(float(i)/249.)*.25)
		check(vertex.distance_to(expected)<.001,"Offset terrain vertex")
		if vertex.y>peak.y: peak = vertex
		if i%163!=0 or vertex.y<.02: continue
		var hit := world.intersect_ray(PhysicsRayQueryParameters3D.create(vertex+Vector3.UP*.15,vertex-Vector3.UP*.15))
		if hit.is_empty() or hit.collider!=land:
			check(false,"Missing landscape contact at "+str(vertex))
			break
		rays += 1
		worst = maxf(worst,vertex.distance_to(hit.position))
	check(rays>100 and worst<.002,"Height map collision mismatch")
	var w = lab.walker
	w.position = peak+Vector3.UP*.32
	w.reset_momentum()
	w.velocity = Vector3.ZERO
	await frames(50)
	check(w.is_on_floor() and absf(w.global_position.y-peak.y)<.06,"Player fell through summit")
	print("Landscape vertices ",positions.size(),", contacts ",rays,", max error (m) ",worst,", summit ",peak,", player ",w.position)
	lab.queue_free()
	await frames(3)
	quit(1 if failed else 0)
