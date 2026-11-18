extends SceneTree

const Mover = preload("res://mechanics/character/full_body/mover.gd")
const STEP := 1. / 60.
const FORWARD := Vector3.FORWARD
var failures := 0

func _initialize() -> void:
	check_ground()
	check_falling_and_slide()
	compare_reference("res://dev/tests/fixtures/mover_57.txt")
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--mover-reference="):
			compare_reference(argument.trim_prefix("--mover-reference="))
	if failures == 0:
		print("GASP Mover checks passed")
	quit(0 if failures == 0 else 1)

func check_ground() -> void:
	var mover := Mover.new()
	var independent := Mover.new()
	var diagonal := FORWARD.rotated(Vector3.UP, deg_to_rad(55.))
	check(mover.can_sprint(diagonal, FORWARD, true), "Default Mover strafe alignment should allow 55° input")
	check(not mover.can_sprint(Vector3.RIGHT, FORWARD, true), "Default Mover strafe alignment should reject lateral sprint")
	var velocity := mover.advance(Vector3.ZERO, FORWARD, mover.run, STEP)
	check(velocity.length() > .005 and velocity.length() < .007, "Expected the SmoothWalking spring response after one step")
	var twin := independent.advance(Vector3.ZERO, FORWARD, independent.run, STEP)
	var fixed_forecast := mover.forecast(velocity, FORWARD * mover.run, [.10])
	var traveled := Vector3.ZERO
	for frame in 6:
		velocity = mover.advance(velocity, FORWARD, mover.run, STEP)
		twin = independent.advance(twin, FORWARD, independent.run, STEP)
		check(velocity.is_equal_approx(twin), "A forecast modified live walking state")
		traveled += velocity * STEP
	check(traveled.is_equal_approx(fixed_forecast[0]), "Forecast diverged from the walking spring")
	for frame in 150:
		velocity = mover.advance(velocity, FORWARD, mover.run, STEP)
	check(near(velocity.length(), 3.75), "Run cap did not settle to 3.75 m/s")
	for frame in 150:
		velocity = mover.advance(velocity, FORWARD, mover.sprint, STEP)
	check(near(velocity.length(), 5.85), "Sprint cap did not settle to 5.85 m/s")
	var switched := mover.advance(velocity, FORWARD, mover.walk, STEP)
	check(switched.length() > 5.75 and switched.length() < 5.85, "A gait change should slow down through the spring")
	for frame in 150:
		velocity = mover.advance(velocity, Vector3.ZERO, mover.walk, STEP)
	check(velocity.is_zero_approx(), "Mover failed to stop")
	var yaw := mover.advance_facing(0., PI / 2., 3.75, STEP)
	check(yaw > 0. and yaw < deg_to_rad(3.), "Ground facing jumped instead of smoothing")
	check(near(mover.advance_facing(0., PI / 2., 3.75, STEP, true, true), deg_to_rad(5.)), "Air yaw rate is not capped at 300°/s")

func check_falling_and_slide() -> void:
	var mover := Mover.new()
	var air := mover.advance(Vector3.ZERO, FORWARD, mover.run, STEP, true)
	check(near(air.length(), 16. * STEP), "Expected 40% of common air acceleration")
	air = mover.advance(FORWARD * 5., Vector3.ZERO, mover.run, STEP, true)
	check(near(air.length(), 5. - 2. * STEP), "Expected falling deceleration without input")
	check(near(mover.advance_vertical(-20., STEP), -20.), "Expected 20 m/s terminal falling speed")
	check(not mover.slide_may_start(3.8) and mover.slide_may_start(3.81), "Slide entry threshold differs from Blueprint")
	check(mover.slide_should_end(2.) and not mover.slide_should_end(2.01), "Slide exit threshold differs from Blueprint")
	var start := FORWARD * 5.
	var boost := mover.move_slide(start, FORWARD, STEP, .10, Vector3.UP)
	var flat := mover.move_slide(start, FORWARD, STEP, .25, Vector3.UP)
	var downhill := mover.move_slide(start, FORWARD, STEP, .25, Vector3(0., 1., -1.).normalized())
	var uphill := mover.move_slide(start, FORWARD, STEP, .25, Vector3(0., 1., 1.).normalized())
	check(near(boost.length(), 5. + 20. * STEP), "Expected initial slide boost acceleration")
	check(near(flat.length(), 5. - 5. * STEP), "Expected flat-ground slide deceleration")
	check(near(downhill.length(), 5. + 3. * STEP), "Expected downhill speed allowance and gentle acceleration")
	check(near(uphill.length(), 5. - 20. * STEP), "Expected uphill slide deceleration")

func compare_reference(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		check(false, "Missing Mover reference CSV at " + path)
		return
	var mover := Mover.new()
	var position := 0.
	var speed := Vector3.ZERO
	var measured_start := 0.
	var maximum_error := 0.
	var squared_error := 0.
	var count := 0
	while not file.eof_reached():
		var sample := file.get_csv_line()
		if sample.size() < 8:
			continue
		var n := int(sample[1])
		var measured := float(sample[5]) * .01
		if count == 0:
			measured_start = measured
		var gait := mover.run if n < 180 else (mover.walk if n < 350 else mover.sprint)
		var held := (n >= 32 and n <= 141) or (n >= 202 and n <= 311) or (n >= 372 and n <= 541)
		speed = mover.advance(speed, FORWARD if held else Vector3.ZERO, gait, STEP)
		position += speed.length() * STEP
		var error := absf(position - (measured - measured_start))
		maximum_error = maxf(maximum_error, error)
		squared_error += error * error
		count += 1
	var rms := sqrt(squared_error / maxf(count, 1.))
	print("UE Mover straight route: ", count, " ticks; position max / RMS (m): ", maximum_error, " / ", rms)
	check(count >= 610 and maximum_error < .40 and rms < .20, "Mover position diverged from the UE straight route")

func near(value: float, expected: float) -> bool:
	return absf(value - expected) < .001

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
