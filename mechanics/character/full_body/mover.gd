extends "res://mechanics/character/full_body/motor.gd"
## The sample's SmoothWalking, Sliding and Falling modes, in Godot units.
## Instantiate a separate resource for each character because walking has state.

const SMOOTHING_TIME := .10
const COLLISION_RESPONSE_TIME := .05
const INPUT_AIR_SPEED := 8.
const AIR_ACCELERATION := 40.
const AIR_TERMINAL_HORIZONTAL := 15.
const AIR_TERMINAL_VERTICAL := 20.
const LANDING_BRAKE := 200.

## The sample's first StrafeStyle uses .5. Its other styles use -.1.
@export_range(-1., 1.) var strafe_sprint_alignment := .5

class WalkState extends RefCounted:
	var planned := Vector3.ZERO
	var output := Vector3.ZERO
	var acceleration := Vector3.ZERO
	var initialized := false

var _walking := WalkState.new()
var _yaw_rate := 0.
var _was_airborne := false

func _init() -> void:
	walk = 1.65
	run = 3.75
	sprint = 5.85
	crouch = 2.
	air_control = .40
	braking = 10.
	downshift = 3.

func reset_motion(velocity: Vector3 = Vector3.ZERO) -> void:
	_walking.planned = velocity
	_walking.output = velocity
	_walking.acceleration = Vector3.ZERO
	_walking.initialized = true
	_yaw_rate = 0.
	_was_airborne = false

func can_sprint(input: Vector3, facing: Vector3, strafing: bool = false) -> bool:
	return not strafing or input.limit_length().dot(facing.normalized()) > strafe_sprint_alignment

func speed_limit(forward_limit: float, _velocity: Vector3, _facing: Vector3, _strafing: bool = false) -> float:
	# The walking blueprint selects a scalar by gait or crouch stance.
	return forward_limit

func acceleration_limit(speed: float, forward_limit: float) -> float:
	if is_equal_approx(forward_limit, sprint) and speed > run:
		return 3.
	return 8. if forward_limit >= run else 5.

func ground_friction(speed: float, _forward_limit: float) -> float:
	# The Mover turn strength transitions from 8 to 4 as speed rises.
	return lerpf(8., 4., clampf(inverse_lerp(run, sprint, speed), 0., 1.))

func advance(velocity: Vector3, input: Vector3, forward_limit: float, dt: float, airborne: bool = false, directional_limit: float = -1.) -> Vector3:
	if dt <= 0.:
		return velocity
	if airborne:
		_was_airborne = true
		_walking.initialized = false
		return _falling_velocity(velocity, input, dt)
	var landing := _was_airborne
	_was_airborne = false
	var target_speed := forward_limit if directional_limit < 0. else directional_limit
	return _walk_step(_walking, velocity, input.limit_length() * target_speed, forward_limit, dt, landing)

func _walk_step(state: WalkState, velocity: Vector3, target: Vector3, gait: float, dt: float, landing: bool = false) -> Vector3:
	if not state.initialized:
		state.planned = velocity
		state.output = velocity
		state.acceleration = Vector3.ZERO
		state.initialized = true
	var match_strength := clampf(state.output.normalized().dot(velocity.normalized()), 0., 1.)
	var reconcile := 1. - exp(-(1. - match_strength) * dt / COLLISION_RESPONSE_TIME)
	var planned := state.planned.lerp(velocity, reconcile)
	var direction := target.normalized()
	var speed := velocity.length()
	if not target.is_zero_approx():
		var turn := ground_friction(speed, gait)
		planned = planned.lerp(direction * planned.length(), 1. - exp(-turn * dt * .5))
	var cap := maxf(planned.length(), target.length())
	if target.length_squared() * SPEED_SQUARED_TOLERANCE > velocity.length_squared():
		var change := direction * acceleration_limit(speed, gait) * dt
		if (target - planned).dot(change) >= planned.distance_squared_to(target):
			state.planned = target
		else:
			state.planned = (planned + change).limit_length(cap)
	else:
		var deceleration := downshift
		if target.is_zero_approx():
			deceleration = LANDING_BRAKE if landing else braking
		state.planned = planned.move_toward(target, deceleration * dt).limit_length(cap)
	# The sample's lead compensation is zero, so the spring tracks this tick's
	# planned velocity. Predictive queries run the same step on their own state.
	var rate := 2. / SMOOTHING_TIME
	var decay := exp(-rate * dt)
	var distance := velocity - state.planned
	var tangent := state.acceleration + rate * distance
	state.output = state.planned + (distance + tangent * dt) * decay
	state.acceleration = (state.acceleration - rate * tangent * dt) * decay
	if state.output.distance_squared_to(target) < .00000001:
		state.output = target
		if state.acceleration.length_squared() < .0000000001:
			state.acceleration = Vector3.ZERO
	return state.output

func _falling_velocity(velocity: Vector3, input: Vector3, dt: float) -> Vector3:
	var air_input := input.limit_length() * air_control
	var wanted := INPUT_AIR_SPEED * air_input.length()
	var speed := velocity.length()
	if velocity.length_squared() > SPEED_SQUARED_TOLERANCE * wanted * wanted:
		var deceleration := 8. if speed >= AIR_TERMINAL_HORIZONTAL and air_input.dot(velocity) > 0. else 2.
		velocity = velocity.normalized() * maxf(wanted, speed - deceleration * dt)
	var cap := velocity.length() if velocity.length_squared() > SPEED_SQUARED_TOLERANCE * wanted * wanted else wanted
	return (velocity + air_input * AIR_ACCELERATION * dt).limit_length(cap)

func advance_vertical(vertical_speed: float, dt: float) -> float:
	return clampf(vertical_speed - gravity * dt, -AIR_TERMINAL_VERTICAL, AIR_TERMINAL_VERTICAL)

func slide_may_start(speed: float) -> bool:
	return speed > 3.8

func slide_should_end(speed: float) -> bool:
	return speed <= 2.

func move_slide(velocity: Vector3, input: Vector3, dt: float, age: float, floor_normal: Vector3) -> Vector3:
	_walking.initialized = false
	_was_airborne = false
	var direction := input.normalized()
	var normal := floor_normal.normalized()
	var slope := -rad_to_deg(asin(clampf(normal.dot(direction), -1., 1.)))
	var limit := 1.
	if slope <= -10.:
		limit = lerpf(5., 8., clampf(inverse_lerp(-10., -40., slope), 0., 1.))
	var boost := age < .20
	if boost:
		limit = 8.
	var desired := direction * limit * minf(input.length(), 1.)
	if not direction.is_zero_approx():
		velocity = velocity.lerp(direction * velocity.length(), 1. - exp(-.5 * dt))
	if desired.length_squared() * SPEED_SQUARED_TOLERANCE > velocity.length_squared():
		return (velocity + direction * (20. if boost else 3.) * dt).limit_length(maxf(velocity.length(), desired.length()))
	var deceleration := lerpf(5., 20., clampf(inverse_lerp(10., 40., slope), 0., 1.))
	return velocity.move_toward(desired, deceleration * dt)

func advance_facing(current_yaw: float, target_yaw: float, speed: float, dt: float, has_input: bool = true, airborne: bool = false, sliding: bool = false) -> float:
	if airborne:
		_yaw_rate = 0.
		return rotate_toward(current_yaw, target_yaw, deg_to_rad(300.) * dt)
	var offset := angle_difference(target_yaw, current_yaw)
	var time := lerpf(.4, .8, clampf(inverse_lerp(run, sprint, speed), 0., 1.))
	time = lerpf(time, .20, clampf(inverse_lerp(deg_to_rad(90.), deg_to_rad(135.), absf(offset)), 0., 1.))
	if not has_input:
		time = .20
	if sliding:
		time = .15
	var rate := 2. / time
	var tangent := _yaw_rate + rate * offset
	var decay := exp(-rate * dt)
	_yaw_rate = (_yaw_rate - rate * tangent * dt) * decay
	var next_offset := (offset + tangent * dt) * decay
	if absf(next_offset) < deg_to_rad(.1):
		return target_yaw + next_offset
	return current_yaw + _yaw_rate * dt

func forecast(velocity: Vector3, goal: Vector3, horizons: Array, forward_limit: float = -1., _facing: Vector3 = Vector3.ZERO) -> PackedVector3Array:
	var state := WalkState.new()
	if _walking.initialized and velocity.distance_squared_to(_walking.output) < .0001:
		state.initialized = true
		state.planned = _walking.planned
		state.output = _walking.output
		state.acceleration = _walking.acceleration
	var gait := forward_limit if forward_limit >= 0. else goal.length()
	var path := PackedVector3Array()
	var elapsed := 0.
	var point := Vector3.ZERO
	for horizon in horizons:
		while elapsed < horizon - .00001:
			var step := minf(1. / 60., horizon - elapsed)
			velocity = _walk_step(state, velocity, goal, gait, step)
			point += velocity * step
			elapsed += step
		path.append(point)
	return path
