extends "res://dev/tests/gasp_test.gd"

# Unreal 5.7 SandboxCharacter_CMC, fixed 60 Hz. The recorded yaw is the
# input to the orbit, never a correction to the character or its velocity.
func trial(armed: bool, mirror: bool) -> void:
	var lab = load("res://scenes/demos/default_level.tscn").instantiate()
	var body = lab.get_node("FullBody")
	root.add_child(lab)
	await frames(32)
	lab.set_physics_process(false)
	var walker = lab.walker
	var orbit = walker.traveller.orbit
	walker.position = Vector3(24.,.01,70.)
	orbit.reset(0.,-.18)
	walker.reset_momentum()
	await frames(32)
	var origin: Vector3 = walker.position
	var command = lab.input_sample
	command.active = true
	command.axis = Vector2.UP
	command.sprint = true
	if armed: lab.gear.loadout.select(&"carbine")
	var source := FileAccess.open("res://dev/tests/fixtures/orbit_57.txt",FileAccess.READ)
	if not source or not body.controller:
		check(false,"Missing UE orbit capture or GASP controller")
		lab.queue_free()
		return
	var side := -1. if mirror else 1.
	var position_error := 0.
	var velocity_error := 0.
	var yaw_error := 0.
	var mismatches := 0
	var missed_reversals := 0
	var reversal_start := -1
	var tag := str([armed,mirror])
	for i in 900:
		var row := source.get_line().split_floats(",")
		var yaw := deg_to_rad(row[0])*side
		orbit.rotate_by(Vector2(angle_difference(orbit.yaw,yaw),0.))
		lab.gear.update(1./60.,true)
		await physics_frame
		var point: Vector3 = walker.position-origin
		var v: Vector3 = walker.velocity
		position_error = maxf(position_error,Vector2(point.x,point.z).distance_to(Vector2(row[1]*side,row[2])))
		velocity_error = maxf(velocity_error,Vector2(v.x,v.z).distance_to(Vector2(row[3]*side,row[4])))
		yaw_error = maxf(yaw_error,absf(angle_difference(walker.rotation.y,deg_to_rad(row[5])*side)))
		var graph = body.controller
		var key: String = graph.player.current.key
		var turn := 180 if "_180_" in key else (90 if "_090_" in key else 0)
		if turn != int(row[6]): mismatches += 1
		if row[6] != 180:
			reversal_start = -1
		elif reversal_start < 0:
			reversal_start = i
		if reversal_start >= 0 and i == reversal_start+4 and turn != 180:
			missed_reversals += 1
		if graph.state in ["Idle","Stop","Turn"]:
			check(false,"Lost moving stride at tick "+str(i))
	print("Orbit armed/mirror ",tag," max position, speed, yaw errors ",position_error,
			" ",velocity_error," ",yaw_error," turn family differences ",mismatches)
	check(position_error < .002 and velocity_error < .002 and yaw_error < .001,"UE orbit mismatch "+tag)
	check(mismatches <= 45,"Turn type differs on more than 5% of the route "+tag)
	check(missed_reversals == 0,"Did not enter a recorded 180-degree pivot "+tag)
	command.axis = Vector2.ZERO
	await frames(32)
	check(walker.velocity.length() < .01,"Release must brake after steering")
	lab.queue_free()
	await frames(2)

func test() -> void:
	await trial(false,false)
	await trial(true,true)
	await trial(true,false)
	check(mouse==Input.mouse_mode,"Mouse capture")
	quit(1 if failed else 0)
