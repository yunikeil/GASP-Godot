extends "res://dev/tests/gasp_test.gd"

var lab
var body
var commands
var states := {}
var clips := {}
var peak := 0.
var previous := 0.
var init := true
var recovery_frame := -1.

func sample(n: int) -> void:
	for i in n:
		await physics_frame
		var graph = body.controller
		if not graph or not graph.player.current:
			check(false,"Missing native pose")
			return
		states[graph.state] = true
		clips[graph.player.current.key] = true
		if graph.state in ["Recover", "RecoverGrounded"]:
			var cursor: float = graph.player.current.frame
			if recovery_frame < 0.:
				check(is_zero_approx(cursor), "Slide recovery skipped its first frame")
			else:
				check(is_equal_approx(cursor - recovery_frame, .5), "Slide recovery changed playback rate")
			recovery_frame = cursor
			if graph.state == "RecoverGrounded":
				check(lab.walker.is_on_floor() and not lab.walker.crouch_slide.active,
						"Grounded recovery started before the slide ended")
		else:
			recovery_frame = -1.
		if not init:
			peak = maxf(peak,absf(angle_difference(previous,graph.yaw)))
		init = false
		previous = graph.yaw
		check(graph.origin.distance_to(lab.walker.global_position)<.17,"Unbounded visual root")
		check(graph.player.rig.get_bone_global_pose(2).is_finite(),"Invalid transform")

func test():
	lab = walking_level()
	root.add_child(lab)
	await frames(24)
	body = lab.get_node("FullBody")
	check(body.active and body.actor.is_visible_in_tree() and lab.model.find_children("*","Skeleton3D",true,false).size()==1,"Wrong default rig")
	check(body.rig.get_bone_count()==88 and body.bank.groups.size()==35,"Source skeleton or tables incomplete")
	var total := 0
	for key in body.bank.features:
		var samples: int = body.bank.count(key)
		total += samples
		check(body.bank.unpack(key).size()==samples*88*7,"Clip decode failed "+key)
	check(body.bank.features.size()==827 and total==93334,"Incomplete corpus")
	for group in body.bank.groups.values():
		for key in group:
			check(body.bank.features.has(key),"Missing entry "+key)
	lab.set_physics_process(false)
	commands = lab.input_sample
	commands.active = true
	lab.walker.position = Vector3(24.,.01,70.)
	lab.walker.traveller.orbit.reset(0.,-.18)
	await sample(20)
	commands.axis = Vector2.UP
	await sample(82)
	await tap(KEY_P)
	check(lab._preview.visible,"Missing prediction")
	commands.sprint = true
	await sample(96)
	commands.sprint = false
	await sample(55)
	commands.sprint = true
	await sample(92)
	commands.axis = Vector2.LEFT
	await sample(66)
	commands.axis = Vector2.RIGHT
	await sample(92)
	commands.axis = Vector2.ZERO
	commands.sprint = false
	await sample(105)
	lab.walker.traveller.orbit.rotate_by(Vector2(.97,0.))
	await sample(94)
	commands.crouch = true
	await sample(60)
	commands.crouch = false
	await sample(65)
	for moving in [false,true]:
		if moving:
			commands.axis = Vector2.UP
			commands.sprint = true
			await sample(90)
		commands.jump = true
		await sample(1)
		commands.jump = false
		await sample(92)
	commands.crouch = true
	await sample(125)
	check(body.controller.player.current.key=="Crouch_Loop_F","Crouch did not settle")
	for name in ["Idle","Start","Accelerate","Decelerate","Loop","Stop","Turn","Pivot","Launch","Land","Stance","SlideIn","Slide","Recover","RecoverGrounded"]:
		check(states.has(name),"Missing state "+name)
	check(peak<.4,"Yaw discontinuity")
	var original_rig = body.rig
	await tap(KEY_Y)
	await tap(KEY_F6)
	check(body.active and body.rig == original_rig,"Unexpected skeleton change")
	commands.stop()
	lab.set_physics_process(true)
	await frames(40)
	await tap(KEY_1)
	await frames(55)
	check(body.active and lab.gear.loadout.ready and body.actor.visible,"Weapon changed the active rig")
	await tap(KEY_H)
	await frames(60)
	check(body.active and not lab.gear.loadout.current,"Did not stow weapon")
	check(mouse==Input.mouse_mode,"Mouse capture")
	print(clips.keys())
	print("Full body ",total," samples, peak yaw step ",peak," passed ",not failed," mouse unchanged ",mouse==Input.mouse_mode)
	lab.queue_free()
	await frames(2)
	quit(1 if failed else 0)
