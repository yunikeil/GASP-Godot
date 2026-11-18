extends "res://dev/tests/gasp_test.gd"

# Compare the actual solved pose to a straight jump on the same physics ticks.
const BONES := [&"pelvis",&"calf_l",&"calf_r",&"foot_l",&"foot_r",&"spine_05",&"head"]

func _jump(moving: bool, pan: float, elevation := 0.) -> Array:
	var lab = preload("res://scenes/demos/default_level.tscn").instantiate()
	root.add_child(lab)
	await frames(32)
	lab.set_physics_process(false)
	var body = lab.get_node("FullBody")
	var w = lab.walker
	var cmd = lab.input_sample
	cmd.active = true
	w.position = Vector3(24.,.01,70.)
	w.traveller.orbit.reset(0.,-.18)
	w.reset_momentum()
	await frames(25)
	cmd.axis = Vector2.UP if moving else Vector2.ZERO
	cmd.sprint = moving
	await frames(140)
	var result := []
	for i in 108:
		cmd.jump = i == 0
		if i >= 8 and i < 32:
			w.traveller.orbit.rotate_by(Vector2(pan,elevation)/24.)
		await physics_frame
		if w.is_on_floor():
			continue
		var pose = w.traveller._history.current
		var row := [w.position, w.velocity, pose.model]
		for bone in BONES:
			var id: int = body.rig.find_bone(bone)
			var frame := Transform3D.IDENTITY
			while id >= 0:
				frame = pose.bones[id] * frame
				id = body.rig.get_bone_parent(id)
			row.append(pose.model * body.actor.transform * body.rig.transform * frame)
		result.append(row)
	check(w.is_on_floor() and result.size() >= 60,"Jump missing")
	if moving:
		check(w.velocity.dot(body.goal.normalized()) > 1., "Steering did not resume after landing")
	check(body.controller.air_look._neck.length() < .001 and body.controller.air_look._chest.length() < .001,
			"Residual look offset on the ground")
	lab.queue_free()
	await frames(2)
	return result

func _delta(sample: Transform3D, base: Transform3D) -> Vector3:
	return (sample.basis * base.basis.inverse()).orthonormalized().get_euler()

func _compare(base: Array, turn: Array, side: float) -> void:
	check(base.size() == turn.size(),"Camera changed airtime")
	var deviation := 0.
	var chest := 0.
	var head := 0.
	var lead := 0.
	var peak := 0.
	for i in mini(base.size(),turn.size()):
		var ref: Array = base[i]
		var row: Array = turn[i]
		for j in 2:
			deviation = maxf(deviation,row[j].distance_to(ref[j]))
		for j in range(2,8):
			deviation = maxf(deviation,row[j].origin.distance_to(ref[j].origin))
			check(row[j].basis.is_equal_approx(ref[j].basis),"Lower body changed in flight")
		var shoulder := _delta(row[8],ref[8]).y * side
		var look := _delta(row[9],ref[9]).y * side
		peak = maxf(peak,absf(look-head))
		if i == 20:
			lead = look - shoulder
		head = look
		chest = shoulder
	print("Air look, heading delta chest/head (deg) ",rad_to_deg(chest)," / ",rad_to_deg(head),
			", peak step ",rad_to_deg(peak),", flight deviation ",deviation)
	check(deviation < .0001,"Trajectory or leg positions changed")
	check(chest > .45 and chest < .8 and head > 1.28 and head < 1.85,"Missing or excessive shoulder look")
	check(lead > .12 and peak < .21,"Head did not lead smoothly")

func test() -> void:
	for moving in [false,true]:
		var base := await _jump(moving,0.)
		_compare(base,await _jump(moving,PI*.5),1.)
		_compare(base,await _jump(moving,-PI*1.04),-1.)
		if not moving:
			var up := await _jump(false,0.,.70)
			check(_delta(up[50][9],base[50][9]).x > .35,"Missing vertical look")
	check(Input.mouse_mode == mouse, "Mouse capture")
	quit(1 if failed else 0)
