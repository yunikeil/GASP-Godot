extends "res://dev/tests/gasp_test.gd"

# Turn the camera in flight. Resume input before, on or after contact.
# Check the solved toes, not just the names of the selected animations.
const STEP := 1. / 60.

func _jump(approach: String, resume: int, turn: float = PI) -> void:
	var lab = walking_level()
	root.add_child(lab)
	await frames(32)
	lab.set_physics_process(false)
	var body = lab.get_node("FullBody")
	var cmd = lab.input_sample
	cmd.active = true
	var w = lab.walker
	w.position = Vector3(24., .01, 70.)
	w.traveller.orbit.reset(0., -.18)
	w.reset_momentum()
	await frames(25)
	cmd.axis = Vector2.ZERO if approach == "Stand" else Vector2.UP
	cmd.sprint = approach == "Sprint"
	await frames(140)
	var label := "%s, input at %d, turn %.0f" % [approach,resume,rad_to_deg(turn)]
	var touchdown := -1
	var released := false
	var replay := false
	var no_step := 0.
	var slide := 0.
	var path := Vector2.ZERO
	var previous := [Vector3.INF,Vector3.INF]
	var supports := 0
	var backwards := 0.
	var controller = body.controller
	for i in 130:
		cmd.jump = i == 0
		if i == 25:
			w.traveller.orbit.rotate_by(Vector2(turn,0.))
			cmd.axis = Vector2.ZERO
		if i == resume:
			cmd.axis = Vector2.UP
		await physics_frame
		if i < 25 or not w.is_on_floor():
			continue
		if touchdown < 0:
			touchdown = i
		if controller.state != "Land":
			released = true
		elif released:
			replay = true
		if i < resume or i >= maxi(touchdown,resume) + 36:
			continue
		var velocity: Vector3 = w.velocity.slide(Vector3.UP)
		if "Land_Stand" in controller.player.current.key:
			no_step += velocity.length() * STEP
		var facing := Vector3.FORWARD.rotated(Vector3.UP,controller.yaw)
		backwards += maxf(0., -facing.dot(velocity)) * STEP
		var planted := false
		for side in 2:
			var leg = body.feet.legs[side]
			planted = planted or leg.planted
			var point: Vector3 = leg.previous_ball
			var before: Vector3 = previous[side]
			# Include unloading and touchdown even with zero authored contact.
			if maxf(point.y,before.y) < .05:
				path[side] += (point-before).slide(Vector3.UP).length()
				slide = maxf(slide,path[side])
			else:
				path[side] = 0.
			previous[side] = point
		if planted:
			supports += 1
	print(label, " | stationary land (m) ", no_step, " | toe path below 5 cm (m) ", slide,
			" | supported ticks ", supports, " | backwards (m) ", backwards)
	check(touchdown >= 60 and touchdown <= 63, label + " missing landing")
	check(not replay and no_step < .02, label + " stationary landing stole the first step")
	check(supports >= 10 and slide < .10, label + " feet sliding through handoff")
	check(backwards < .19, label + " excess travel facing backwards")
	check(Vector3.FORWARD.rotated(Vector3.UP,controller.yaw).dot(body.goal.normalized()) > .94,
			label + " failed to follow the new command")
	lab.queue_free()
	await frames(2)

# Read the last fixed-step pose, independent of the render interpolation fraction.
func _toe(sample, body, side: String) -> Vector3:
	var rig: Skeleton3D = body.rig
	var bone := rig.find_bone("ball_" + side)
	var point := Vector3.ZERO
	while bone >= 0:
		point = sample.bones[bone] * point
		bone = rig.get_bone_parent(bone)
	return sample.model * body.actor.transform * rig.transform * point

# Match the README recording. In UE 5.7 the last airborne tick is 123,
# then the right foot takes the impact and the left carries the next step.
func _running_jump() -> void:
	var lab = walking_level()
	root.add_child(lab)
	await frames(36)
	lab.set_physics_process(false)
	var body = lab.get_node("FullBody")
	body.normal_run = true
	var cmd = lab.input_sample
	cmd.active = true
	var w = lab.walker
	w.position = Vector3(-10.,.01,18.)
	w.rotation.y = 0.
	w.traveller.orbit.reset(0.,-.18)
	w.reset_momentum()
	w.traveller.reset_interpolation()
	var contact := -1
	var transfer := -1
	var previous := Vector3.INF
	var slip := 0.
	for tick in range(-84, 150):
		cmd.axis = Vector2.UP if tick >= 0 else Vector2.ZERO
		cmd.jump = tick == 62
		if tick >= 108:
			var sample = w.traveller._history.current
			var left := _toe(sample,body,"l")
			var right := _toe(sample,body,"r")
			var state: String = body.controller.state
			check(minf(left.y,right.y) > -.005,"Toe through the floor at tick %d" % tick)
			if not w.is_on_floor():
				check(state == "Launch", "Landing blended in before floor contact")
				check(left.z < right.z,"Feet swapped on descent")
			elif contact < 0:
				contact = tick
				check(state == "Land" and right.y < .06 and left.y > .10,"Wrong landing support")
			if contact >= 0:
				if previous.is_finite() and maxf(previous.y,right.y) < .05 and transfer < 0:
					slip += (right - previous).slide(Vector3.UP).length()
				if transfer < 0 and left.y < .055:
					transfer = tick
				previous = right
		await physics_frame
	check(absi(contact - 124) <= 1, "Running jump contact timing")
	check(transfer > contact and transfer <= contact + 10, "Missing first running step")
	check(slip < .10, "Landing foot slid before weight transfer")
	print("Running jump | contact ",contact," | left support ",transfer," | right toe travel (m) ",slip)
	lab.queue_free()
	await frames(2)

func test() -> void:
	await _running_jump()
	for approach in ["Stand","Walk","Sprint"]:
		await _jump(approach,25)
		await _jump(approach,58)
		await _jump(approach,64)
	await _jump("Sprint",88)
	await _jump("Stand",67,-PI * .5)
	await _jump("Stand",57,PI * .5)
	check(Input.mouse_mode == mouse, "Mouse capture")
	quit(1 if failed else 0)
