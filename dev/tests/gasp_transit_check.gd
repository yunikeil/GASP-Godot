extends "res://dev/tests/gasp_test.gd"

# UE 5.7 SandboxCharacter_CMC, PIE at 60 Hz. Start 36 cm from the lip.
# Columns are lane, held movement, montage, active ticks, exit speed in m/s.
const WALL_CASES := [
	[-24.,false,"Hurdle_1_0_stand_F_V2_Rfoot",85,0.],
	[-22.,false,"Mantle_1_0_stand_F_Rfoot",113,0.],
	[-16.,false,"Climb_Start_2_5_stand_F_Lfoot",142,0.],
	[-24.,true,"Hurdle_1_0_stand_F_V2_Rfoot",51,.8145],
	[-22.,true,"Mantle_1_0_stand_F_Rfoot",87,.0908],
	[-16.,true,"Climb_Start_2_5_stand_F_Lfoot",103,.9659],
]
var lab
var body
var w

func reset_at(point: Vector3):
	for key in [KEY_SPACE,KEY_W,KEY_SHIFT]: press(key,false)
	w.position = point
	w.rotation.y = 0.
	w.velocity = Vector3.ZERO
	w.reset_momentum()
	w.traveller.orbit.reset(0.,-.18)
	await frames(24)
	check(w.is_on_floor(), "Missing spawn support")

func test():
	lab = walking_level()
	root.add_child(lab)
	await frames(32)
	body = lab.get_node("FullBody")
	w = lab.walker
	for row in WALL_CASES:
		await reset_at(Vector3(row[0],.01,-31.64))
		if row[1]:
			press(KEY_SHIFT,true)
			press(KEY_W,true)
		await frames(16)
		press(KEY_SPACE,true)
		var count := 0
		var key := ""
		var exit_speed := 0.
		for tick in 185:
			if tick==8: press(KEY_SPACE,false)
			await physics_frame
			if not body.traversal.active:
				if count>0: break
				continue
			key = body.controller.player.current.key
			count += 1
			exit_speed = -w.velocity.z
			check(body.controller.player.current.rate==1., "Montage rate")
		print(key," ticks ",count," UE ",row[3]," release ",exit_speed)
		check(key==row[2],"Wrong wall take")
		check(absi(count-row[3])<=3, "Wall timing")
		check(absf(exit_speed-row[4])<.15, "Exit speed")
		check(w.is_on_floor() and w.get_collision_exceptions().is_empty(),"Missing support after release")
		if row[1]:
			check(lab.input_sample.sprint and body.controller.player.current.key.begins_with("Sprint_Start"), "Lost sprint on handoff")
			await frames(36)
			check(-w.velocity.z>4. and lab.input_sample.sprint, "Sprint did not resume")
		else:
			await frames(10)
			check(body.controller.state=="Idle", "Stale action after release")

	# Hold, release early, press again in the air. No repeated jump pulses.
	for mode in 3:
		await reset_at(Vector3(7.,3.21,-33.))
		press(KEY_W,true)
		press(KEY_SHIFT,true)
		var catch_tick := -1
		var pulses := 0
		for i in 121:
			if i==49 or (mode==2 and i==88): press(KEY_SPACE,true)
			if i==57 and mode!=0: press(KEY_SPACE,false)
			await physics_frame
			if lab.input_sample.jump: pulses += 1
			if body.traversal.active:
				catch_tick = i
				check(body.traversal.catching, "Expected airborne catch")
				break
		await physics_frame
		if lab.input_sample.jump: pulses += 1
		print("Catch mode ",mode," tick ",catch_tick," pulses ",pulses)
		check((catch_tick>=0)==(mode!=1),"Airborne input level ignored")
		check(pulses==(2 if mode==2 else 1),"Wrong number of jump pulses")
		press(KEY_SPACE,false)
		await frames(105)

	# Start in free fall with no preceding jump pulse or directional input.
	for key in [KEY_W,KEY_SHIFT,KEY_SPACE]: press(key,false)
	w.position = Vector3(7.,4.30,-39.55)
	w.velocity = Vector3.DOWN*2.
	w.rotation.y = 0.
	w.traveller.orbit.reset(0.,-.18)
	await frames(3)
	check(not w.is_on_floor() and w.velocity.y<0., "Missing free fall setup")
	press(KEY_SPACE,true)
	await frames(3)
	check(body.traversal.active and body.traversal.catching, "Cannot grab after walking off")
	press(KEY_SPACE,false)
	await frames(180)
	check(w.is_on_floor() and not body.traversal.active,"Stuck after airborne approach")

	await reset_at(Vector3(24.,30.21,-58.))
	press(KEY_W,true)
	press(KEY_SHIFT,true)
	var fall_frames := 0
	var heavy := false
	var airborne := false
	for i in 235:
		await physics_frame
		var key: String = body.controller.player.current.key
		if not w.is_on_floor():
			airborne = true
			if key=="Jump_Loop_Fall": fall_frames += 1
			check(key.begins_with("Jump_"),"Ground locomotion during fall")
			if w.position.y>5.: check(not "_Land_" in key,"Premature landing")
		elif airborne and "_Heavy_" in key:
			if not heavy:
				check(absf(body.controller.player.current.frame-30.)<2.,"Heavy contact phase")
			heavy = true
	print("Fall loop ticks ",fall_frames," heavy impact ",heavy)
	check(fall_frames>30 and heavy and w.is_on_floor(),"Missing free fall or heavy landing")
	press(KEY_W,false)
	press(KEY_SHIFT,false)
	check(mouse==Input.mouse_mode,"Mouse capture")
	lab.queue_free()
	await frames(3)
	quit(1 if failed else 0)
