extends Resource
# CMC runs in centimetres. Godot physics and the offline pose bank use metres.
@export var walk := 2.
@export var run := 5.
@export var sprint := 7.
@export var crouch := 2.25
# Sideways and backward caps from the SandboxCharacter_CMC defaults (m/s).
@export var walk_side_back := Vector2(1.8, 1.5)
@export var run_side_back := Vector2(3.5, 3.)
@export var crouch_side_back := Vector2(2., 1.8)
@export var jump_speed := 5.
@export var gravity := 9.8
@export var air_control := .25
@export var braking := 20.
@export var downshift := 5.

const SPEED_SQUARED_TOLERANCE := 1.01
const BRAKE_TO_STOP_SPEED := .1
const AIR_CONTROL_BOOST_THRESHOLD := .25
const AIR_CONTROL_BOOST := 2.

func can_sprint(input: Vector3, facing: Vector3, strafing: bool = false) -> bool:
	if not strafing:
		return true
	return not input.is_zero_approx() and input.angle_to(facing) < deg_to_rad(50.)

## Use horizontal velocity and actor forward from before this physics step.
func speed_limit(forward_limit: float, velocity: Vector3, facing: Vector3, strafing: bool = false) -> float:
	if not strafing or velocity.is_zero_approx() or facing.is_zero_approx():
		return forward_limit
	var side_back := Vector2(forward_limit, forward_limit)
	if is_equal_approx(forward_limit, walk):
		side_back = walk_side_back
	elif is_equal_approx(forward_limit, run):
		side_back = run_side_back
	elif is_equal_approx(forward_limit, crouch):
		side_back = crouch_side_back
	# Curve_StrafeSpeedMap has linear keys (0,0), (45,0), (80,1),
	# (100,1), (135,2), (180,2). Sprint has one cap in every direction.
	var angle := rad_to_deg(velocity.angle_to(facing))
	if angle <= 80.:
		return lerpf(forward_limit, side_back.x, clampf((angle - 45.) / 35., 0., 1.))
	return lerpf(side_back.x, side_back.y, clampf((angle - 100.) / 35., 0., 1.))

func acceleration_limit(speed: float, forward_limit: float) -> float:
	return lerpf(8., 3., clampf((speed - 3.) / 4., 0., 1.)) if is_equal_approx(forward_limit, sprint) else 8.

func ground_friction(speed: float, forward_limit: float) -> float:
	return lerpf(5., 3., clampf(speed / 5., 0., 1.)) if is_equal_approx(forward_limit, sprint) else 5.

## Input length is the analog input modifier. Full input uses length one.
## The forward cap identifies the gait even when strafing reduces the speed cap.
func advance(velocity: Vector3, input: Vector3, forward_limit: float, dt: float, airborne: bool = false, directional_limit: float = -1.) -> Vector3:
	var speed := velocity.length()
	var strength := minf(input.length(), 1.)
	var direction := input.normalized()
	var limit := (forward_limit if directional_limit < 0. else directional_limit) * strength
	var limit_squared := limit * limit
	var coast := direction.is_zero_approx()
	if coast or velocity.length_squared() > limit_squared * SPEED_SQUARED_TOLERANCE:
		if not airborne:
			var old_velocity := velocity
			var deceleration := braking if coast else downshift
			velocity = velocity.move_toward(Vector3.ZERO, dt * deceleration)
			if deceleration > 0. and velocity.length_squared() <= BRAKE_TO_STOP_SPEED * BRAKE_TO_STOP_SPEED:
				velocity = Vector3.ZERO
			if velocity.length_squared() < limit_squared and direction.dot(old_velocity) > 0.:
				velocity = old_velocity.normalized() * limit
		if coast:
			return velocity
	elif not airborne:
		velocity = velocity.lerp(direction * speed, minf(dt * ground_friction(speed, forward_limit), 1.))
	var accel := acceleration_limit(speed, forward_limit) * strength
	if airborne:
		var control := minf(1., air_control * AIR_CONTROL_BOOST) if speed < AIR_CONTROL_BOOST_THRESHOLD else air_control
		accel *= control
	# A downshift may leave the character above the new cap for several steps.
	var cap := velocity.length() if velocity.length_squared() > limit_squared * SPEED_SQUARED_TOLERANCE else limit
	return (velocity + direction * accel * dt).limit_length(cap)

## A nonzero facing keeps the predicted actor facing fixed for strafing.
func forecast(velocity: Vector3, goal: Vector3, horizons: Array, forward_limit: float = -1., facing: Vector3 = Vector3.ZERO) -> PackedVector3Array:
	var future := PackedVector3Array()
	var strafing := not facing.is_zero_approx()
	if forward_limit < 0. and not strafing and velocity.is_equal_approx(goal):
		for horizon in horizons:
			future.append(velocity * horizon)
		return future
	var point := Vector3.ZERO
	var t := 0.
	var dir := goal.normalized()
	var gait_limit := goal.length() if forward_limit < 0. else forward_limit
	for end in horizons:
		while t < end - .00001:
			var dt := minf(1. / 60., end - t)
			var cap := speed_limit(gait_limit, velocity, facing, true) if strafing else gait_limit
			velocity = advance(velocity, dir, gait_limit, dt, false, cap)
			point += velocity * dt
			t += dt
		future.append(point)
	return future
