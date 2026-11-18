extends "res://dev/tests/gasp_test.gd"

func test():
	var lab = walking_level()
	root.add_child(lab)
	await frames(32)
	lab.set_physics_process(false)
	var cmd = lab.input_sample
	cmd.active = true
	var body = lab.get_node("FullBody")
	var w = lab.walker
	var orbit = w.traveller.orbit
	var graph=body.controller
	for mode in ["wall","glance","crouch","circle","circle_right"]:
		var circle: bool = mode.begins_with("circle")
		w.position = Vector3(24.,.01,70.) if circle else Vector3(-16.,.01,-31.63)
		w.rotation.y = 0.
		w.velocity = Vector3.ZERO
		w.reset_momentum()
		orbit.reset(0.,-.18)
		cmd.axis = Vector2.ZERO
		cmd.crouch = mode=="crouch"
		await frames(24)
		cmd.axis = Vector2.UP
		cmd.sprint = true
		var distance := 0.
		var stride := 0.
		for i in 120:
			if circle:
				orbit.rotate_by(Vector2(deg_to_rad(-12. if mode=="circle_right" else 12.),0.))
			elif i==18 and mode!="wall":
				orbit.rotate_by(Vector2(deg_to_rad(15.),0.))
			var prev: Vector3 = w.position
			await physics_frame
			if i<60: continue
			distance += w.position.distance_to(prev)
			stride += graph.player.displacement.length()
		print(mode," actual/animated travel (m) ",distance," / ",stride)
		check(absf(distance-stride)<.18,"Lost stride at "+mode)
		if mode=="wall": check(distance<.01 and stride<.01,"Running against a wall")
		if mode=="glance": check(distance>.35,"Wall contact blocked tangential travel")
		if circle: check(distance>.5,"Turn lost momentum")
		if not circle: orbit.reset(PI,-.18)
		cmd.crouch = false
		await frames(115)
		check(w.velocity.length()>6.8 and graph.player.displacement.length()*60.>6.5,"Did not regain sprint after "+mode)
		check(absf(angle_difference(orbit.yaw,graph.yaw))<.09,"Lost heading after "+mode)

	# Follow the capsule through a camera pan, without pulling the planted
	# foot around during the braking half of a reversal.
	for sweep in [[135.,10],[-135.,10],[180.,24],[-180.,24],[180.,30],[-180.,30]]:
		w.position = Vector3(24.,.01,70.)
		w.rotation.y = 0.
		w.velocity = Vector3.ZERO
		w.reset_momentum()
		orbit.reset(0.,-.18)
		cmd.axis = Vector2.ZERO
		await frames(24)
		cmd.axis = Vector2.UP
		await frames(115)
		var worst := 0.
		var lag := 0.
		for i in 105+sweep[1]:
			if i<sweep[1]:
				orbit.rotate_by(Vector2(deg_to_rad(sweep[0])/sweep[1],0))
			await physics_frame
			var v: Vector3 = w.velocity
			var course := atan2(-v.x,-v.z)
			if i>=sweep[1]+50:
				worst = maxf(worst,absf(rad_to_deg(angle_difference(graph.yaw,course))))
				lag = maxf(lag,absf(rad_to_deg(angle_difference(orbit.yaw,course))))
		print(sweep," recovery heading error (deg) ",worst," path ",lag)
		check(worst<6. and lag<5.,"Heading drift "+str(sweep))
	check(mouse==Input.mouse_mode,"Mouse capture")
	lab.queue_free()
	await frames(3)
	quit(1 if failed else 0)
