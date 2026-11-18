extends SceneTree

const Motor = preload("res://mechanics/character/full_body/motor.gd")
const Routes = preload("res://dev/tests/fixtures/locomotion_routes.gd")
const STEP := 1. / 60.
const EPSILON := .0001

class RouteInput extends RefCounted:
	var axis := Vector2.ZERO
	var sprint := false
	var normal_run := false
	var crouch := false
	var jump := false

var motor := Motor.new()
var failed := false

func _initialize() -> void:
	check_reference_route()
	check_strafe()
	check_analog_and_braking()
	check_air_control()
	if not failed:
		print("GASP motor parity passed")
	quit(1 if failed else 0)

func check_reference_route() -> void:
	var file := FileAccess.open("res://dev/tests/fixtures/cmc_57.txt", FileAccess.READ)
	if not file:
		check(false, "Missing measured UE 5.7 CMC route")
		return
	var input := RouteInput.new()
	var velocity := Vector3.ZERO
	var position := Vector3.ZERO
	var max_velocity_error := 0.
	var max_position_error := 0.
	for frame in range(Routes.FIRST, Routes.FIRST + Routes.MAIN):
		Routes.apply_reference(frame, input, input)
		var sample := file.get_line().split_floats(",")
		if sample.size() < 7:
			check(false, "Invalid UE 5.7 CMC route row %d" % frame)
			return
		var direction := Vector3(input.axis.x, 0., input.axis.y).normalized()
		var gait := motor.run if input.normal_run else motor.walk
		if input.crouch:
			gait = motor.crouch
		elif input.sprint:
			gait = motor.sprint
		# The recorded jump has no horizontal input or momentum.
		velocity = motor.advance(velocity, direction, gait, STEP)
		position += velocity * STEP
		max_velocity_error = maxf(max_velocity_error, velocity.distance_to(Vector3(sample[3], 0., sample[5])))
		max_position_error = maxf(max_position_error, position.distance_to(Vector3(sample[0], 0., sample[2])))
	print("UE 5.7 planar route maximum errors (m/s, m): ", max_velocity_error, ", ", max_position_error)
	check(max_velocity_error < .001 and max_position_error < .001, "Measured planar route diverged")

func check_strafe() -> void:
	# Exact CMC defaults and two halfway points on Curve_StrafeSpeedMap.
	for gait in [Vector3(2., 1.8, 1.5), Vector3(5., 3.5, 3.), Vector3(7., 7., 7.), Vector3(2.25, 2., 1.8)]:
		for sample in [Vector2(0., gait.x), Vector2(45., gait.x), Vector2(62.5, (gait.x + gait.y) / 2.),
				Vector2(80., gait.y), Vector2(90., gait.y), Vector2(100., gait.y),
				Vector2(117.5, (gait.y + gait.z) / 2.), Vector2(135., gait.z), Vector2(180., gait.z)]:
			var velocity := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(sample.x)) * 2.
			check(near(motor.speed_limit(gait.x, velocity, Vector3.FORWARD, true), sample.y), "Strafe cap at %s degrees for %s m/s gait" % [sample.x, gait.x])
			check(near(motor.speed_limit(gait.x, -velocity, Vector3.BACK, true), sample.y), "Strafe cap depends only on relative angle")
	check(near(motor.speed_limit(motor.run, Vector3.BACK, Vector3.FORWARD), 5.), "Free-facing run should keep forward cap")
	check(motor.can_sprint(Vector3.RIGHT, Vector3.FORWARD), "Free-facing sprint rejected lateral input")
	check(not motor.can_sprint(Vector3.RIGHT, Vector3.FORWARD, true), "Strafing sprint allowed lateral input")
	for angle in [49., 51.]:
		var input := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(angle))
		check(motor.can_sprint(input, Vector3.FORWARD, true) == (angle < 50.), "Strafing sprint cutoff at %s degrees" % angle)
	var velocity := Vector3.ZERO
	var position := Vector3.ZERO
	for step in range(60):
		var cap := motor.speed_limit(motor.run, velocity, Vector3.FORWARD, true)
		velocity = motor.advance(velocity, Vector3.RIGHT, motor.run, STEP, false, cap)
		position += velocity * STEP
	check(near(velocity.length(), 3.5), "Strafe did not reach running side speed")
	var forecast := motor.forecast(Vector3.ZERO, Vector3.RIGHT * 3.5, [1.], motor.run, Vector3.FORWARD)
	check(position.distance_to(forecast[0]) < EPSILON, "Strafe forecast and motor disagree")

func check_analog_and_braking() -> void:
	var forward := Vector3.FORWARD
	var half_input := forward * .5
	var velocity := motor.advance(Vector3.ZERO, half_input, motor.run, STEP)
	check(near(velocity.length(), 4. * STEP), "Half analog input should halve acceleration")
	for tick in range(120):
		velocity = motor.advance(velocity, half_input, motor.run, STEP)
	check(near(velocity.length(), 2.5), "Half analog input should halve the speed cap")
	check(near(motor.advance(forward * 2.008, forward, motor.walk, STEP).length(), 2.), "Speed inside CMC error tolerance should clamp to exact cap")
	check(near(motor.advance(forward * 7., forward, motor.run, STEP).length(), 7. - 5. * STEP), "Downshift should preserve braking velocity above cap")
	check(motor.advance(forward * .42, Vector3.ZERO, motor.run, STEP).is_zero_approx(), "Release should stop below CMC snap speed")
	check(near(motor.advance(forward * 7., Vector3.ZERO, motor.sprint, STEP).length(), 7. - 20. * STEP), "Release should use 20 m/s² constant braking")

func check_air_control() -> void:
	var velocity := motor.advance(Vector3.ZERO, Vector3.RIGHT, motor.run, STEP, true)
	check(near(velocity.x, 4. * STEP), "Air acceleration should be boosted from standstill")
	var cruise := Vector3.FORWARD * 4.
	velocity = motor.advance(cruise, Vector3.RIGHT, motor.run, STEP, true)
	check(near(velocity.x, 2. * STEP) and near(velocity.z, cruise.z), "Moving air input should steer with reduced acceleration and no friction")
	check(motor.advance(cruise, Vector3.ZERO, motor.walk, STEP, true).is_equal_approx(cruise), "Air release should preserve horizontal momentum")

func near(value: float, expected: float) -> bool:
	return absf(value - expected) < EPSILON

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)
