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

func test() -> void:
	for approach in ["Stand","Walk","Sprint"]:
		await _jump(approach,25)
		await _jump(approach,58)
		await _jump(approach,64)
	await _jump("Sprint",88)
	await _jump("Stand",67,-PI * .5)
	await _jump("Stand",57,PI * .5)
	check(Input.mouse_mode == mouse, "Mouse capture")
	quit(1 if failed else 0)
