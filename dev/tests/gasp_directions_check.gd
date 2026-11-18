extends "res://dev/tests/gasp_test.gd"
const Reference = preload("res://dev/tests/fixtures/directions_57.json")

func test():
	var lab = preload("res://scenes/demos/default_level.tscn").instantiate()
	root.add_child(lab)
	await frames(36)
	var w = lab.walker
	var body = lab.get_node("FullBody")
	check(body.strafing and body.normal_run,"Wrong CMC defaults")
	await tap(KEY_CTRL)
	check(not body.normal_run and not lab.input_sample.crouch,"Ctrl must toggle walk")
	await tap(KEY_CTRL)
	press(KEY_D,true)
	await frames(60)
	check(absf(w.velocity.x-3.5)<.02 and absf(w.rotation.y)<.01,"D failed")
	press(KEY_D,false)
	await frames(30)
	lab.set_physics_process(false)
	var cmd = lab.input_sample
	cmd.active = true
	var worst := 0.
	var same_start := 0
	var same_stop := 0
	for row in Reference.data:
		var i := int(row[0])
		cmd.axis = Vector2.ZERO
		w.position = Vector3(0.,.01,17.)
		w.rotation.y = 0.
		w.velocity = Vector3.ZERO
		w.reset_momentum()
		w.traveller.orbit.reset(0.,-.18)
		body.normal_run = i<8 or i>=16
		cmd.crouch = row[3].begins_with("Crouch")
		await frames(28)
		cmd.axis = Vector2.UP.rotated((i%8)*PI/4.)
		await frames(74)
		var clip: String = body.controller.player.current.key
		var error := Vector2(w.velocity.x-row[2],w.velocity.z+row[1]).length()
		worst = maxf(worst,error)
		check(error<.002 and absf(body.controller.yaw)<.02,"Speed or facing mismatch "+str(i))
		await frames(12)
		cmd.axis = Vector2.ZERO
		await frames(8)
		var stop: String = body.controller.player.current.key
		if clip==row[3]: same_start+=1
		if stop==row[4]: same_stop+=1
		print(i," ",clip," / ",row[3],"   ",stop," / ",row[4]," delta ",error)
		check(clip.get_slice("_",0)==row[3].get_slice("_",0) and clip.get_slice("_",2).left(1)==row[3].get_slice("_",2).left(1),"Unexpected gait")
	# Keep the same direction past the start clip, into the selected loop.
	cmd.crouch = false
	body.normal_run = true
	await frames(60)
	cmd.axis = Vector2.UP
	await frames(150)
	check(body.controller.state == "Loop" and body.controller.player.current.key.begins_with("Run_Loop_F"), "Held forward did not reach run loop")
	print("UE 5.7 24 trials, peak error ",worst," m/s, exact start ",same_start,", stop ",same_stop)
	check(mouse==Input.mouse_mode,"Mouse capture")
	lab.queue_free()
	await frames(3)
	quit(1 if failed else 0)
