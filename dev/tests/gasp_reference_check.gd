extends "res://dev/tests/gasp_test.gd"

const Routes = preload("res://dev/tests/fixtures/locomotion_routes.gd")

# Measured reference on the temporary flat floor in UE 5.7 PIE at 60 Hz.
func test():
	var lab = walking_level()
	root.add_child(lab)
	await frames(32)
	lab.set_physics_process(false)
	var cmd = lab.input_sample
	cmd.active = true
	var body = lab.get_node("FullBody")
	var w = lab.walker
	w.position = Vector3(24.,.01,70.)
	w.traveller.orbit.reset(0.,-.18)
	w.reset_momentum()
	await frames(32)
	var origin: Vector3 = w.position
	var worst := Vector3.ZERO
	var angles := 0.
	var velocities := 0.
	var source := FileAccess.open("res://dev/tests/fixtures/cmc_57.txt",FileAccess.READ)
	var trace: FileAccess
	if "--trace-cmc" in OS.get_cmdline_user_args():
		trace = FileAccess.open("res://.godot/cmc_replay.csv",FileAccess.WRITE)
	var errors := Vector4.ZERO
	var corner := Vector4.ZERO
	var reversal := Vector4.ZERO
	var reface := Vector4.ZERO
	var amount := 0.
	var flight := Vector4.ZERO
	var flight_ticks := 0
	for n in range(Routes.FIRST, Routes.FIRST + Routes.MAIN):
		Routes.apply_reference(n, cmd, body)
		await physics_frame
		var expected := source.get_line().split_floats(",")
		var error: Vector3 = (w.position-origin-Vector3(expected[0],expected[1],expected[2])).abs()
		worst = worst.max(error)
		angles = maxf(angles,absf(angle_difference(w.rotation.y,deg_to_rad(expected[6]))))
		velocities = maxf(velocities,w.velocity.distance_to(Vector3(expected[3],expected[4],expected[5])))
		if n >= 381 and n <= 450 and body.controller.lean_layer:
			amount = maxf(amount,body.controller.lean_layer.weights.x)
		var rig = body.rig
		var p = body.controller.player
		var data := [n,p.current.key,p.current.frame,w.position.x-origin.x,w.position.y-origin.y,w.position.z-origin.z,w.velocity.x,w.velocity.y,w.velocity.z]
		var j := 0
		for bone in ["ball_l","ball_r","pelvis","head"]:
			var pose = w.traveller._history.current
			var index: int = rig.find_bone(bone)
			var local := Transform3D.IDENTITY
			while index>=0:
				local = pose.bones[index]*local
				index = rig.get_bone_parent(index)
			var v: Vector3 = (pose.model*body.actor.transform*rig.transform*local).origin-origin
			data.append_array([v.x,v.y,v.z])
			var offset := 7+3*j
			var joint_error := v.distance_to(Vector3(expected[offset],expected[offset+1],expected[offset+2]))
			errors[j] += joint_error
			if n >= 381 and n <= 450:
				corner[j] += joint_error
			if n >= 451 and n <= 565:
				reversal[j] += joint_error
			if n >= 656 and n <= 685:
				reface[j] += joint_error
			if expected[1] > .01:
				flight[j] += joint_error
			j += 1
		if expected[1] > .01:
			flight_ticks += 1
		if trace: trace.store_csv_line(data)
	errors /= float(Routes.MAIN)
	corner /= 70.
	reversal /= 115.
	print("Reversal following a corner, mean joint errors (m) ", reversal)
	check(maxf(reversal.x, reversal.y) < .125, "Late foot plant in the reversal after a turn")
	reface /= 30.
	print("Corner and reorienting start, mean joint errors (m) ",corner," / ",reface," left lean ",amount)
	check(amount>.35 and maxf(corner.x,corner.y)<.13 and corner.w<.04,"Corner lost its lean or turn timing")
	check(reface.w<.048 and maxf(reface.x,reface.y)<.14,"Root turned twice during reorienting start")
	flight /= maxf(flight_ticks,1)
	print("Average in-air error (m) left ball, right ball, pelvis, head ",flight)
	check(flight_ticks>55 and maxf(flight.x,flight.y)<.045 and flight.z<.02,"Standing jump lost its phase")
	print("Mean 3D error (m) left ball, right ball, pelvis, head ",errors)
	check(maxf(errors.x,errors.y)<.13 and errors.z<.06 and errors.w<.09,"Pose regression")
	print("CMC max error (m) ",worst," max speed delta ",velocities," yaw ",angles)
	check(worst.length()<.002 and velocities<.002 and angles<.01,"Unreal reference mismatch")
	cmd.crouch = false
	body.normal_run = false
	# Keep this diagnostic incline out of the playable DefaultLevel.
	var slope := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.2,.16,4.)
	var collision := CollisionShape3D.new()
	collision.shape = box
	slope.add_child(collision)
	slope.position = Vector3(3.35,.37,0.)
	slope.rotation_degrees.z = 17.
	lab.add_child(slope)
	w.position = Vector3(3.35,.67,0.)
	w.velocity = Vector3.ZERO
	w.rotation = Vector3.ZERO
	w.traveller.orbit.reset(0.,-.18)
	await frames(110)
	check(w.is_on_floor(),"Ramp not reached")
	var ground := Plane(slope.global_basis.y,slope.global_position+slope.global_basis.y*box.size.y*.5)
	for side in ["l","r"]:
		var foot: String = "ball_"+side
		var point: Vector3 = body.rig.to_global(body.rig.get_bone_global_pose(body.rig.find_bone(foot)).origin)
		var gap := ground.distance_to(point)
		print(foot," ramp gap ",gap)
		check(gap>.012 and gap<.06,"Foot missed ramp")
	check(mouse==Input.mouse_mode,"Mouse capture")
	lab.queue_free()
	await frames(2)
	quit(1 if failed else 0)
