extends Node

enum Style { CLOSE, MEDIUM, FAR }
enum Mode { FREECAM, STRAFE, AIM }

const LABELS := ["GASP Close", "GASP Medium", "GASP Far"]
# UE 5.7 CameraRig_{Close,Medium,Far}_{Freecam,Strafe,Aim}. Order is camera-
# local right, up and back in metres, then BoomArmOffset up in metres.
const OFFSETS := [
	[Vector4(.40, .30, 1.65, 1.20), Vector4(.40, .30, 1.40, 1.20), Vector4(.40, .30, .75, 1.20)],
	[Vector4(.40, .30, 2.20, 1.00), Vector4(.50, .40, 1.80, 1.00), Vector4(.50, .40, 1.60, 1.00)],
	[Vector4(.40, .50, 3.00, 1.00), Vector4(.60, .40, 2.50, 1.00), Vector4(.60, .40, 2.20, 1.00)],
]
const POSITION_DAMPING := [20., 30., 0.]
const LENS := [80., 80., 70.]
const NEAR_PLANE := .02
# The CMC GameplayCamera sits at CharacterMesh0: 86 cm capsule centre
# minus 88 cm mesh offset. The Godot walker starts at foot level.
const CONTEXT_HEIGHT := -.02
const CROUCH_OFFSET := .50
const SAFE_OFFSET := Vector3(.20, 1.50, 0.)
const COLLISION_RADIUS := .10
const COLLISION_RELEASE := 10.
const AIM_BLEND_TIME := .20
const DEFAULT_BLEND_TIME := 1.

var strafing := false
var aim_requested := false
var style := -1
var _traveller: Node3D
var _actor: CharacterBody3D
var _camera: Camera3D
var _probe: PhysicsShapeQueryParameters3D
var _previous := Transform3D.IDENTITY
var _sample := Transform3D.IDENTITY
var _last_actor := Vector3.ZERO
var _last_pivot := Vector3.ZERO
var _damped_pivot := Vector3.ZERO
var _pivot_velocity := Vector3.ZERO
var _last_mode := -1
var _last_style := -1
var _offset := Vector4.ZERO
var _from_offset := Vector4.ZERO
var _fov := 80.
var _from_fov := 80.
var _blend_time := 0.
var _blend_duration := DEFAULT_BLEND_TIME
var _right_shoulder := true
var _shoulder := 1.
var _crouch := 0.
var _clearance := 1.
var _release_velocity := 0.
var _cut := true

func _ready() -> void:
	process_physics_priority = 20
	process_priority = 20
	set_physics_process(false)
	set_process(false)

func attach(traveller: Node3D) -> void:
	_traveller = traveller
	_actor = traveller.get_parent() as CharacterBody3D
	_camera = Camera3D.new()
	_camera.name = "GASPCamera"
	_camera.far = traveller.camera.far
	_camera.near = NEAR_PLANE
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	add_child(_camera)
	_camera.top_level = true
	var sphere := SphereShape3D.new()
	sphere.radius = COLLISION_RADIUS
	_probe = PhysicsShapeQueryParameters3D.new()
	_probe.shape = sphere
	_probe.exclude = [_actor.get_rid()]

func cycle() -> String:
	select_style((style+1)%LABELS.size())
	return LABELS[style]

func select_style(value: int) -> void:
	style = value
	set_physics_process(true)
	set_process(true)

func active_camera() -> Camera3D:
	return _camera if is_instance_valid(_camera) and _camera.current else null

func switch_shoulder() -> void:
	_right_shoulder = not _right_shoulder

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_traveller) or _traveller.view != 1:
		_cut = true
		return
	if not _camera.current and not _traveller.camera.current:
		_cut = true
		return
	var actor_position := _actor.global_position
	var cut := _cut or _last_actor.distance_squared_to(actor_position) > 1.
	_last_actor = actor_position
	var mode := Mode.FREECAM
	if aim_requested or _actor.focus_weight > .05:
		mode = Mode.AIM
	elif strafing:
		mode = Mode.STRAFE
	_blend_framing(mode, cut, delta)
	var frame: Basis = _traveller.orbit.view_basis(_traveller.glance)
	var context := actor_position + Vector3.UP * CONTEXT_HEIGHT
	var target_pivot := context + Vector3.UP * _offset.w
	_update_pivot(target_pivot, 0. if style == Style.CLOSE else POSITION_DAMPING[mode], cut, delta)
	var crouch_height: float = _actor.standing_height - _actor.capsule.height
	var crouch_target := clampf(crouch_height / maxf(.01, _actor.crouch_drop), 0., 1.)
	_crouch = crouch_target if cut else move_toward(_crouch, crouch_target, delta / AIM_BLEND_TIME)
	var side := 1. if _right_shoulder else -1.
	_shoulder = side if cut else move_toward(_shoulder, side, delta * 8.)
	var desired := _damped_pivot + frame * Vector3(_offset.x * _shoulder, _offset.y - CROUCH_OFFSET * _crouch, _offset.z)
	var safe_offset := Vector3(SAFE_OFFSET.x * _shoulder, SAFE_OFFSET.y, SAFE_OFFSET.z)
	var safe := context + _actor.global_basis * safe_offset
	var last_clearance := _clearance
	var position := _avoid_collision(safe, desired, cut, delta)
	_previous = _sample
	_sample = Transform3D(frame, position)
	if cut or last_clearance - _clearance > .025:
		_previous = _sample
	_camera.global_transform = _sample
	# Unreal uses a 16:9 horizontal reference for these authored lens angles.
	_camera.fov = rad_to_deg(2. * atan(tan(deg_to_rad(_fov * .5)) * (9. / 16.)))
	if not _camera.current:
		_camera.make_current()
	_cut = false

func _process(_delta: float) -> void:
	if not _cut and _camera.current:
		_camera.global_transform = _previous.interpolate_with(_sample, Engine.get_physics_interpolation_fraction())

func _blend_framing(mode: int, cut: bool, delta: float) -> void:
	var target: Vector4 = OFFSETS[style][mode]
	var fov: float = LENS[mode]
	if cut:
		_offset = target
		_fov = fov
	if style != _last_style or mode != _last_mode or cut:
		_from_offset = _offset
		_from_fov = _fov
		_blend_time = 0.
		_blend_duration = AIM_BLEND_TIME if mode == Mode.AIM else DEFAULT_BLEND_TIME
		_last_style = style
		_last_mode = mode
	_blend_time = minf(_blend_time + delta, _blend_duration)
	var t := _blend_time / _blend_duration
	var weight := t * t * t * (t * (t * 6. - 15.) + 10.)
	_offset = _from_offset.lerp(target, weight)
	_fov = lerpf(_from_fov, fov, weight)

func _update_pivot(target: Vector3, rate: float, cut: bool, delta: float) -> void:
	if cut or rate <= 0.:
		_damped_pivot = target
		_pivot_velocity = Vector3.ZERO
	else:
		# The prefab's three frequency values are identical. Integrate the
		# critical spring in a frame where its target moves at constant speed.
		var target_velocity := (target - _last_pivot) / delta
		var equilibrium := 2. * target_velocity / rate
		var error := _damped_pivot - _last_pivot + equilibrium
		var speed := _pivot_velocity - target_velocity
		var slope := speed + error * rate
		var decay := exp(-rate * delta)
		_damped_pivot = target - equilibrium + (error + slope * delta) * decay
		_pivot_velocity = target_velocity + (speed - slope * rate * delta) * decay
	_last_pivot = target

func _avoid_collision(safe: Vector3, desired: Vector3, cut: bool, delta: float) -> Vector3:
	_probe.collision_mask = _actor.collision_mask
	_probe.transform = Transform3D(Basis.IDENTITY, safe)
	_probe.motion = desired - safe
	var fraction := _actor.get_world_3d().direct_space_state.cast_motion(_probe)[0]
	if cut or fraction <= _clearance:
		_clearance = fraction
		_release_velocity = 0.
	else:
		var distance := _clearance - fraction
		var slope := _release_velocity + distance * COLLISION_RELEASE
		var decay := exp(-COLLISION_RELEASE * delta)
		_clearance = clampf(fraction + (distance + slope * delta) * decay, _clearance, fraction)
		_release_velocity = (_release_velocity - slope * COLLISION_RELEASE * delta) * decay
	return safe.lerp(desired, _clearance)
