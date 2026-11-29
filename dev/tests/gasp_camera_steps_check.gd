extends "res://dev/tests/gasp_test.gd"

var lab
var w
var graph
var cmd
var feet

func reset_route():
	cmd.axis = Vector2.ZERO
	cmd.crouch = false
	w.position = Vector3(24.,.01,70.) if w.position.z < 60. else Vector3(24.,.01,50.)
	w.traveller.orbit.reset(0.,-.18)
	w.reset_momentum()
	await frames(40)

func tap_step(ticks: int):
	await reset_route()
	cmd.axis = Vector2.UP
	await frames(ticks)
	cmd.axis = Vector2.ZERO
	var peak := 0.
	var stop_ticks := 0
	var settled := -1
	for i in 52:
		await physics_frame
		if graph.state == "Stop": stop_ticks += 1
		if graph.state == "Idle" and settled < 0: settled = i
		if i >= 8:
			for leg in feet.legs:
				peak = maxf(peak,leg.previous_ball.y)
	print("Tap ",ticks," ticks, idle ",settled,", peak toe height after braking ",peak)
	check(settled >= 0 and settled <= 28,"Delayed release "+str(ticks))
	if ticks <= 12:
		check(stop_ticks == 0 and peak < .16,"Full running stop on a tap "+str(ticks))

func turn_idle(side: float, low: bool):
	await reset_route()
	cmd.crouch = low
	await frames(52)
	var orbit = w.traveller.orbit
	var yaw: float = graph.yaw
	var point: Vector3 = w.position
	var lift := Vector2.ZERO
	var turns := 0
	var turning := false
	for i in 115:
		if i<30: orbit.rotate_by(Vector2(side*PI/60.,0.))
		await physics_frame
		if i<12:
			check(absf(angle_difference(yaw,graph.yaw)) < .02,"Planted feet spinning below turn threshold")
		if graph.state=="Turn" and not turning: turns += 1
		turning = graph.state=="Turn"
		for j in 2:
			lift[j] = maxf(lift[j],feet.legs[j].previous_ball.y)
	print("Idle turn ",side," low ",low," toe height ",lift," turns ",turns," error ",rad_to_deg(angle_difference(graph.yaw,orbit.yaw)))
	check(turns==1 and lift.x>.045 and lift.y>.045,"Expected a single two-foot turn")
	check(absf(angle_difference(graph.yaw,orbit.yaw))<.20,"Turn did not finish")
	check(point.distance_to(w.position)<.01,"Turn displaced the capsule")

func running_turn(angle: float, duration: int):
	await reset_route()
	cmd.axis = Vector2.UP
	await frames(140)
	var pivot := false
	var minimum := INF
	var peak := 0.
	var name := ""
	for i in 100:
		if i<duration: w.traveller.orbit.rotate_by(Vector2(angle/duration,0.))
		await physics_frame
		var speed: float = w.velocity.length()
		minimum = minf(minimum,speed)
		if graph.state=="Pivot":
			pivot = true
			name = graph.player.current.key
		if speed<1.:
			for leg in feet.legs:
				peak = maxf(peak,leg.previous_ball.y)
		check(graph.state not in ["Idle","Turn","Stop"],"Lost running command during camera turn")
	print("Camera ",rad_to_deg(angle)," over ",duration," ticks, ",name,", min speed ",minimum,", low speed toe height ",peak)
	check(pivot and name.begins_with("Run_Turn_"),"Camera turn stayed in straight run")
	check(peak < .24,"Running in place through reversal")
	check(absf(angle_difference(graph.yaw,w.traveller.orbit.yaw))<.18 and w.velocity.length()>4.8,"Failed to exit camera turn")

func test():
	lab = preload("res://scenes/demos/default_level.tscn").instantiate()
	root.add_child(lab)
	await frames(36)
	lab.set_physics_process(false)
	var body = lab.get_node("FullBody")
	graph = body.controller
	feet = body.feet
	w = lab.walker
	cmd = lab.input_sample
	cmd.active = true
	for run in [true,false]:
		body.normal_run = run
		for ticks in [2,4,8,12,16,24]:
			await tap_step(ticks)
	body.normal_run = true
	for side in [-1.,1.]:
		await turn_idle(side,false)
		await turn_idle(side,true)
		await running_turn(side*PI*.5,5)
		await running_turn(side*3.06,1)
		await running_turn(side*3.06,6)
		await running_turn(side*3.06,14)
	check(mouse==Input.mouse_mode,"Unexpected mouse capture")
	quit(1 if failed else 0)
