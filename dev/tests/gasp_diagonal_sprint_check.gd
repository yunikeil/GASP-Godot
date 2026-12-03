extends "res://dev/tests/gasp_test.gd"

var lab
var body
var walker
var cmd
var prior_step := 0.

func transition(sprint: bool, ticks: int, pan: float) -> void:
	var graph = body.controller
	var last: float = graph.yaw
	var peak := 0.
	var max_step_change := 0.
	var expected_velocity: Vector3 = walker.velocity.slide(Vector3.UP)
	var motor = body.motor
	var gait: float = motor.sprint if sprint else motor.run
	var side: float = signf(cmd.axis.x)
	var orbit = walker.traveller.orbit
	cmd.sprint = sprint
	for i in ticks:
		if pan != 0.: orbit.rotate_by(Vector2(pan,0.))
		# The CMC directional cap varies during a pan as velocity trails input.
		var facing := Vector3.FORWARD.rotated(Vector3.UP,orbit.yaw)
		var course := facing.rotated(Vector3.UP,-side*PI*.25)
		var cap: float = motor.speed_limit(gait,expected_velocity,facing,not sprint)
		expected_velocity = motor.advance(expected_velocity,course,gait,1./60.,false,cap)
		await physics_frame
		var yaw: float = graph.yaw
		var step := angle_difference(last,yaw)
		peak = maxf(peak,absf(step))
		max_step_change = maxf(max_step_change,absf(step-prior_step))
		prior_step = step
		last = yaw
		check(walker.velocity.slide(Vector3.UP).distance_to(expected_velocity)<.002,"Gait blend changed CMC velocity")
		check(graph.state not in ["Idle","Turn","Stop","Pivot"],"Straight sprint switched to a maneuver")
		if pan == 0.:
			check(walker.velocity.normalized().dot(course)>.999,"Diagonal course changed")
	print("Shift ",sprint," side ",side," ticks ",ticks," pan ",pan," max yaw step (deg) ",rad_to_deg(peak)," max change ",rad_to_deg(max_step_change))
	check(peak < deg_to_rad(6.),"Heading snapped during gait change")
	check(max_step_change < deg_to_rad(4.),"Abrupt angular acceleration")
	if ticks >= 40:
		var expected: float = atan2(-expected_velocity.x,-expected_velocity.z) if sprint else orbit.yaw
		if sprint and pan != 0.:
			# Sprint leans into the bend with up to 0.12 rad of heading lead.
			expected += clampf(angle_difference(expected,orbit.yaw-side*PI*.25),-.12,.12)
		check(absf(angle_difference(last,expected)) < .055,"Model did not settle into the requested heading")
		if pan == 0.: check(absf(walker.velocity.length()-gait) < .05,"Wrong diagonal gait speed")

func test():
	lab = preload("res://scenes/demos/default_level.tscn").instantiate()
	root.add_child(lab)
	await frames(36)
	lab.set_physics_process(false)
	body = lab.get_node("FullBody")
	walker = lab.walker
	cmd = lab.input_sample
	cmd.active = true
	check(body.strafing and body.normal_run,"Expected the default camera-facing run")
	for side in [1.,-1.]:
		cmd.axis = Vector2.ZERO
		walker.position = Vector3(24.,.01,70.)
		walker.traveller.orbit.reset(side*2.9,-.18)
		walker.reset_momentum()
		await frames(45)
		cmd.axis = Vector2(side,-1.).normalized()
		await frames(167)
		prior_step = 0.
		await transition(true,85,0.)
		await transition(false,85,0.)
		# Reverse the blend while the legs are still transferring support.
		await transition(true,6,0.)
		await transition(false,48,0.)
		await transition(true,60,side*.012)
		await transition(false,60,side*.012)
	check(Input.mouse_mode==mouse,"Mouse capture")
	quit(1 if failed else 0)
