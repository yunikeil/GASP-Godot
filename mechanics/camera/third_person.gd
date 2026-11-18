extends RefCounted

# Per-player orbit. Angles are world yaw (left positive) and pitch (up
# positive). Neither the parent body's turn nor a temporary Alt glance
# feeds back into the reference frame used by movement.
const PITCH_MIN := -1.32
const PITCH_MAX := .78
const MIN_DISTANCE := 1.45
const MAX_DISTANCE := 7.5
const RADIUS := .17
const DEFAULT_DISTANCE := 3.04
const DEFAULT_SHOULDER := .76
var yaw := 0.0
var pitch := -.18
var distance := DEFAULT_DISTANCE
var shoulder := DEFAULT_SHOULDER
var focus_weight := 0.
var _shoulder_target := 1.
var _shoulder_blend := 1.
var _clearance := 1.
var follow_time := .18
var run_extension := .13
var arm := 0.0
var gaze := Vector2.ZERO
var _last_yaw := 0.
var _remaining := 0.
var _peak := 0.
var _pan_speed := 0.
var _turn_rate := 0.0
var _zoom := 0.0
var _focus_y := 0.0
var _anchor_y := 0.0
var _extension := 0.0
var _ground_y := 0.0
var _probe: PhysicsShapeQueryParameters3D

func reset(heading: float, elevation: float, length: float = DEFAULT_DISTANCE) -> void:
	yaw = wrapf(heading, -PI, PI)
	pitch = clampf(elevation, PITCH_MIN, PITCH_MAX)
	distance = clampf(length, MIN_DISTANCE, MAX_DISTANCE)
	_zoom = distance
	_extension = 0.
	_shoulder_blend = _shoulder_target
	_clearance = 1.
	arm = 0.0
	gaze = Vector2.ZERO
	cancel_turn()

# Changing views, teleporting or giving control to a pivot is a cut.
# A cut must not count as a mouse gesture when the actor stops.
func cancel_turn() -> void:
	_last_yaw = yaw
	_remaining = 0.
	_pan_speed = 0.
	_turn_rate = 0.0

func rotate_by(angles: Vector2) -> void:
	yaw = wrapf(yaw + angles.x, -PI, PI)
	pitch = clampf(pitch + angles.y, PITCH_MIN, PITCH_MAX)

func mouse_look(event: InputEventMouseMotion, sensitivity: float) -> void:
	# Physical pixels stay independent of viewport stretch. Synthetic inputs
	# may only supply relative motion.
	var pixels := event.screen_relative if event.screen_relative != Vector2.ZERO else event.relative
	rotate_by(-pixels * sensitivity)

func view_basis(glance: Vector2) -> Basis:
	return Basis.from_euler(Vector3(clampf(pitch + glance.y, PITCH_MIN, PITCH_MAX), yaw + glance.x, 0.0))

func zoom(steps: float) -> void:
	distance = clampf(distance * pow(.88, steps), MIN_DISTANCE, MAX_DISTANCE)

func switch_shoulder() -> void:
	_shoulder_target = -_shoulder_target

func direction(axis: Vector2) -> Vector3:
	return Basis(Vector3.UP, yaw) * Vector3(axis.x, 0.0, axis.y).normalized()

# A slow orbit is inspection. Count signed motion over a short interval
# so a brief mouse flick and a sustained pan both work, but hand jitter
# and a slow 360-degree orbit cannot accumulate a turn.
func _idle_facing(heading: float, dt: float, turn_rate: float, trigger: float) -> float:
	var change := angle_difference(_last_yaw, yaw)
	_last_yaw = yaw
	var decay := exp(-dt / .16)
	_pan_speed = clampf(decay*_pan_speed + (1.-decay)*change/maxf(.0001,dt),-9.,9.)
	var threshold := maxf(.2,trigger)
	var rate := absf(_pan_speed)
	if _remaining == 0.:
		_turn_rate = 0.
		var offset := angle_difference(heading,yaw)
		var gesture := smoothstep(threshold, threshold+2.,rate)
		var start := lerpf(1.82,1.56,gesture)
		if rate < threshold or absf(offset) < start or offset*_pan_speed <= 0.:
			return heading
		# Finish looking slightly past the shoulder. Don't feed the final
		# degrees of an orbit back into the stance one frame at a time.
		_remaining = offset - signf(offset)*.34
		_peak = minf(turn_rate*.49,lerpf(2.12,3.04,gesture))
	else:
		var side := signf(_remaining)
		if side*change < 0. or rate > .75*threshold:
			_remaining = side * clampf(side*(_remaining+change),0.,PI)
	var accel := _peak/.19
	var ramp := accel*dt
	var stop_rate := sqrt(2.*accel*absf(_remaining) + .25*ramp*ramp) - .5*ramp
	_turn_rate = move_toward(_turn_rate, minf(_peak,stop_rate)*signf(_remaining),ramp)
	var step := _turn_rate * dt
	if absf(step) >= absf(_remaining)-.00001:
		step = _remaining
		_remaining = 0.
		_turn_rate = 0.
	else:
		_remaining -= step
	return wrapf(heading + step,-PI,PI)

func turn_remaining() -> float:
	return _remaining

func facing(heading: float, velocity: Vector3, intent: Vector3, dt: float, turn_rate: float, idle_trigger := 1.48) -> float:
	var travel := velocity.slide(Vector3.UP)
	if travel.length_squared() <= .0225 and intent.is_zero_approx():
		return _idle_facing(heading,dt,turn_rate,idle_trigger)
	# Always orient movement to the actual path, independently of idle gaze.
	if _remaining != 0.:
		_turn_rate = 0.
	_last_yaw = yaw
	_pan_speed = 0.
	_remaining = 0.
	if travel.length_squared() <= .0225:
		travel = intent
	var goal := atan2(-travel.x, -travel.z)
	var error := angle_difference(heading, goal)
	var requested := clampf(error * 15., -turn_rate, turn_rate)
	_turn_rate = move_toward(_turn_rate, requested, dt * 80.)
	var step := _turn_rate * dt
	if absf(step) >= absf(error) and step * error >= 0.:
		_turn_rate = 0.0
		return goal
	return wrapf(heading + step, -PI, PI)

func update_gaze(heading: float, glance: Vector2, dt: float) -> void:
	var angle := angle_difference(heading, yaw + glance.x)
	# If the camera is directly in front, look along the path again.
	# Fade before +/-PI so crossing behind never flips the neck.
	var side := clampf(angle, -1.52, 1.52) * (1. - smoothstep(1.95, 2.92, absf(angle)))
	var up := clampf(pitch + glance.y, -.79, .58)
	var target := Vector2(side, up)
	gaze = gaze.lerp(target, 1.0 - exp(-13.0 * dt))

func _track_height(y: float, grounded: bool, height: float, dt: float) -> void:
	if arm == 0.0 or dt == 0.0:
		_anchor_y = y
		_ground_y = y
		_focus_y = height
		return
	_focus_y = lerpf(_focus_y, height, 1. - exp(-14. * dt))
	if grounded:
		_ground_y = y
	# Hold most of a short jump inside the frame. On longer falls the
	# reference slides continuously instead of snapping to a new floor.
	var rise := clampf(y - _ground_y, -.18, .72)
	var target_y := y - rise * .51 * smoothstep(MIN_DISTANCE, DEFAULT_DISTANCE, _zoom)
	var response := 22. if rise > 0. and target_y > _anchor_y else 12.
	_anchor_y = lerpf(_anchor_y, target_y, 1. - exp(-response * dt))
	_anchor_y = clampf(_anchor_y, y - .54, y + .46)

func _safe_fraction(space: PhysicsDirectSpaceState3D, motion: Vector3) -> float:
	_probe.motion = motion
	var fraction := space.cast_motion(_probe)[0]
	return 1. if fraction >= 1. else maxf(0., fraction - .025 / motion.length())

# At a fixed FOV, keeping the ratio of lateral offset to depth constant
# keeps the chest in the same part of the frame. Limit travel at the ends.
func _offset(length: float) -> float:
	return shoulder * (smoothstep(-1., 1., _shoulder_blend) * 2. - 1.) \
		* clampf(length / DEFAULT_DISTANCE, .80, 1.30)

func follow(actor: CharacterBody3D, glance: Vector2, focus_height: float, dt: float) -> Transform3D:
	if not _probe:
		_probe = PhysicsShapeQueryParameters3D.new()
		_probe.exclude = [actor.get_rid()]
		_probe.shape = SphereShape3D.new()
		_probe.shape.radius = RADIUS
	var frame := view_basis(glance)
	# Follow the same XZ sample as the body. World-space trailing made the
	# camera close in during reversals and slide sideways during turns.
	var cut := arm == 0. or dt == 0.
	var obstructed := arm < _zoom - .001
	var speed := actor.get_real_velocity().slide(Vector3.UP).length()
	var extra := run_extension * smoothstep(2.7, 5.9, speed) * smoothstep(MIN_DISTANCE, DEFAULT_DISTANCE, distance)
	_extension = 0. if cut else lerpf(_extension, extra, 1. - exp(-dt / maxf(.001, follow_time)))
	var desired := lerpf(minf(MAX_DISTANCE, distance + _extension),minf(distance,1.58),focus_weight)
	_zoom = desired if cut else lerpf(_zoom, desired, 1. - exp(-14. * dt))
	# Tight shots frame the shoulders. Pulling back reveals the feet. Raise
	# the pivot when looking up so the boom clears the ground for longer.
	var close_up := 1. - smoothstep(MIN_DISTANCE, DEFAULT_DISTANCE, _zoom)
	var lift := maxf(close_up * .16, smoothstep(-.18, .5, -frame.z.y) * .20)
	_track_height(actor.global_position.y, actor.is_on_floor(), focus_height + lift, dt)
	var focus := actor.global_position + Vector3.UP * _focus_y
	_probe.collision_mask = actor.collision_mask
	_probe.transform = Transform3D(Basis.IDENTITY, focus)
	_shoulder_blend = move_toward(_shoulder_blend, _shoulder_target, 2. * dt / .30)
	var boom := frame.z * _zoom + Vector3.UP * (_anchor_y - actor.global_position.y)
	var side := frame.x * _offset(_zoom)
	var space := actor.get_world_3d().direct_space_state
	var fraction := _safe_fraction(space, boom + side)
	# A wall along the shoulder should cost lateral space before distance.
	# Only try another sweep when obstructed or easing back out of cover.
	var width := lerpf(_clearance, 1., 1. - exp(-10. * dt))
	if fraction < 1.:
		width = minf(width, fraction * .94)
	if width < .999 and not side.is_zero_approx():
		var narrow := _safe_fraction(space, boom + side * width)
		if narrow > fraction + .025 or (fraction == 1. and narrow == 1.):
			side *= width
			fraction = narrow
			_clearance = width
		else:
			_clearance = 1.
	else:
		_clearance = 1.
	var safe := maxf(.04, _zoom * fraction)
	# Pull in immediately, ease back out when the obstacle clears.
	arm = safe if cut or not obstructed or safe < arm else lerpf(arm, safe, 1. - exp(-9.0 * dt))
	var offset := (boom + side) * (arm / _zoom)
	# Against a back wall, keep a close shoulder view instead of shrinking
	# the lateral separation to zero. Verify the entire new diagonal.
	if arm < _zoom - .05 and _clearance == 1.:
		var close := boom * (arm / _zoom) + frame.x * _offset(arm)
		if _safe_fraction(space, close) == 1.:
			offset = close
	return Transform3D(frame, focus + offset)
