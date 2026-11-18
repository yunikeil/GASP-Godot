extends "res://dev/tests/gasp_test.gd"

const TICK := 1. / 60.
const LOW_BALL := .05
const MAX_LOW_BALL_STEP := .12
const MAX_PELVIS_STEP := .06
const MIN_RECOVERY_BOOT_GAP := .10

# Read the same solved pose used for the rendered character.
func _joint(rig: Skeleton3D, history, model: Transform3D, bone: int) -> Vector3:
	var local := Transform3D.IDENTITY
	while bone >= 0:
		local = history.bones[bone] * local
		bone = rig.get_bone_parent(bone)
	return (model * local).origin

func _slide(approach_ticks: int, sprinting: bool) -> void:
	var lab = walking_level()
	root.add_child(lab)
	await frames(32)
	lab.set_physics_process(false)
	var walker = lab.walker
	var body = lab.get_node("FullBody")
	var command = lab.input_sample
	command.active = true
	walker.position = Vector3(24., .01, 70.)
	walker.traveller.orbit.reset(0., -.18)
	walker.reset_momentum()
	await frames(40)
	body.normal_run = true
	command.axis = Vector2.UP
	command.sprint = sprinting
	await frames(approach_ticks)
	var pelvis: int = body.rig.find_bone("pelvis")
	var feet := PackedInt32Array([body.rig.find_bone("foot_l"), body.rig.find_bone("foot_r")])
	var balls := PackedInt32Array([body.rig.find_bone("ball_l"), body.rig.find_bone("ball_r")])
	var previous_ball := PackedVector3Array()
	var previous_hip := NAN
	var previous_frame := NAN
	var peak_hip := 0.
	var peak_foot := 0.
	var boot_gap := INF
	var states := {}
	var entry := ""
	command.crouch = true
	for tick in 78:
		await physics_frame
		var graph = body.controller
		var sample = graph.player.current
		var history = walker.traveller._history.current
		var model: Transform3D = history.model * body.actor.transform * body.rig.transform
		var hips: float = _joint(body.rig, history, model, pelvis).y - history.actor.y
		var soles := PackedVector3Array()
		for ball in balls:
			soles.append(_joint(body.rig, history, model, ball))
		states[graph.state] = true
		if walker.is_on_floor() and states.has("RecoverGrounded"):
			var left := _joint(body.rig, history, model, feet[0])
			var right := _joint(body.rig, history, model, feet[1])
			var closest := Geometry3D.get_closest_points_between_segments(left,soles[0],right,soles[1])
			boot_gap = minf(boot_gap,closest[0].distance_to(closest[1]))
		var blending_recovery: bool = states.has("RecoverGrounded") and graph.state == "Loop" and sample.age < sample.fade
		if graph.state in ["SlideIn", "Slide", "Recover", "RecoverGrounded"] or blending_recovery:
			if is_finite(previous_hip):
				peak_hip = maxf(peak_hip, absf(hips - previous_hip))
			if not previous_ball.is_empty():
				for side in 2:
					if maxf(soles[side].y, previous_ball[side].y) < LOW_BALL:
						peak_foot = maxf(peak_foot, (soles[side] - previous_ball[side]).slide(Vector3.UP).length())
		if graph.state == "SlideIn":
			entry = sample.key
			if is_finite(previous_frame):
				check(is_equal_approx(sample.frame - previous_frame, body.bank.FPS * TICK),
						"Slide entry must play at the recorded rate")
			previous_frame = sample.frame
		previous_hip = hips
		previous_ball = soles
	var label := "%s, %d ticks" % ["sprint" if sprinting else "run", approach_ticks]
	check(states.has("SlideIn") and states.has("Recover") and states.has("RecoverGrounded"),
			"Missing slide entry or recovery " + label)
	check(peak_hip < MAX_PELVIS_STEP, "Slide pelvis dropped too quickly " + label)
	check(peak_foot < MAX_LOW_BALL_STEP, "Slide foot swept along the ground " + label)
	check(boot_gap > MIN_RECOVERY_BOOT_GAP, "Boots crossed during slide recovery " + label)
	print("GASP slide ", label, " ", entry, " peak pelvis/low ball step (m) ", peak_hip, "/", peak_foot,
			" minimum recovery boot gap (m) ",boot_gap)
	lab.queue_free()
	await frames(2)

func test() -> void:
	for phase in [95, 105, 115]:
		await _slide(phase, false)
	for phase in [90, 100, 105, 115]:
		await _slide(phase, true)
	check(mouse == Input.mouse_mode, "Mouse capture")
	quit(1 if failed else 0)
