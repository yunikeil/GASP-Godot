extends Node3D

# Local +Y is up and -Z is forward. Each traveller owns its pose samples,
# orbit and queries. A remote actor never selects or moves a camera.
@onready var walker = get_parent()
@onready var camera: Camera3D = $Follow
@onready var _model := $Model
const Orbit = preload("res://mechanics/camera/third_person.gd")
@export_range(-1.2, 1.2, .01) var shoulder_offset := Orbit.DEFAULT_SHOULDER
@export_range(0., .5, .01) var follow_time := .18
@export_range(0., .4, .01) var run_extension := .13
@export_range(.8, 1.6, .01) var focus_height := 1.30
var pose_driver: Callable
var _driven: Skeleton3D
var view := 0
var glance := Vector2.ZERO
var orbit := Orbit.new()
var _history := preload("res://mechanics/character/pose_history.gd").new()
var _last_position := Vector3.ZERO
var _framing_scale := 1.
var _follow_distance := Orbit.DEFAULT_DISTANCE

func _ready() -> void:
	get_viewport().size_changed.connect(_refresh_framing)
	_refresh_framing()
	_model.hide()
	set_process(false)
	set_physics_process(false)

func _refresh_framing() -> void:
	# Follow keeps vertical FOV. Scale the offset for narrow windows and
	# cap it on ultrawide displays so the camera stays close to the actor.
	var size := get_viewport().get_visible_rect().size
	if size.y > 0.:
		_framing_scale = clampf(size.aspect() / (16. / 9.), .56, 1.18)

func follow_actor() -> void:
	view = 1
	glance = Vector2.ZERO
	_last_position = walker.global_position
	orbit.reset(walker.global_rotation.y,-.18,_follow_distance)
	reset_interpolation()
	_model.show()
	set_process(true)
	set_physics_process(true)
	_follow(0.0)
	camera.make_current()

func inspect_actor(observer: Camera3D) -> void:
	if view == 1:
		_follow_distance = orbit.distance
	view = 0
	glance = Vector2.ZERO
	_model.show()
	observer.make_current()

func reset_interpolation() -> void:
	_history.reset()
	orbit.cancel_turn()
	orbit.arm = 0.
	_model.transform = Transform3D.IDENTITY

func movement(axis: Vector2) -> Vector3:
	# A change of spawn point supplies a new forward direction.
	if _last_position.distance_squared_to(walker.global_position) > 1.0:
		orbit.reset(walker.global_rotation.y, orbit.pitch, orbit.distance)
		reset_interpolation()
	return orbit.direction(axis)

func visual_origin() -> Vector3:
	if not is_processing() or _history.current.rig_id == 0:
		return walker.global_position
	return _history.previous.actor.lerp(_history.current.actor, Engine.get_physics_interpolation_fraction())

func _physics_process(delta: float) -> void:
	if view != 0:
		_follow(delta)
	if not is_processing() or not _model.visible:
		_history.reset()
		return
	# Clear the last render offset before reading the next physics sample.
	_model.transform = Transform3D.IDENTITY
	_driven = pose_driver.call(delta) if pose_driver.is_valid() else null
	if _driven:
		_history.capture(_driven, walker.global_position, _model.global_transform, camera.global_transform, orbit.arm)
		return
func _process(_delta: float) -> void:
	if not is_instance_valid(_driven): return
	var aim := orbit.view_basis(glance) if view != 0 else Basis.IDENTITY
	_history.interpolate(_model, _driven, camera if view != 0 else null,
		Engine.get_physics_interpolation_fraction(), aim)

func _follow(delta: float) -> void:
	_last_position = walker.global_position
	var crouch: float = walker.standing_height - walker.capsule.height
	var focus := maxf(.33, focus_height - .70 * crouch)
	orbit.focus_weight = walker.focus_weight
	orbit.shoulder = lerpf(shoulder_offset,.58,orbit.focus_weight) * _framing_scale
	focus += .065*orbit.focus_weight
	orbit.follow_time = follow_time
	orbit.run_extension = run_extension
	orbit.update_gaze(walker.global_rotation.y, glance, delta)
	camera.global_transform = orbit.follow(walker, glance, focus, delta)
	_model.visible = orbit.arm > (.68 if _model.visible else .78)
