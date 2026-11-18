extends CharacterBody3D

const Intent = preload("res://mechanics/controls/intent.gd")
@export var sensitivity := .0025
@export var allow_jump := true
@export var walk_speed := 1.55
@export var crouch_speed := .95
@export var crouch_drop := .62
@export var turn_rate := 8.8
@export var idle_pan_speed := 85.
@onready var traveller := $Traveller
@onready var body: CollisionShape3D = $Body
@onready var capsule: CapsuleShape3D = body.shape
@onready var standing_height := capsule.height
@onready var standing_center := body.position.y
var crouch_slide := preload("res://mechanics/character/crouch_slide.gd").new()
var external_input: Intent
var movement_driver: Callable
var travel_requested := false
var focus_weight := 0.
var sprint_blend := 0.

func bind_input(source: Intent) -> void:
	external_input = source

static func mouse_capture_allowed() -> bool:
	var args := OS.get_cmdline_args()
	return DisplayServer.get_name() != "headless" and "--script" not in args and "-s" not in args \
		and "--no-mouse-capture" not in OS.get_cmdline_user_args()

func _update_crouch(held: bool, delta: float) -> void:
	var drop := clampf(crouch_drop, 0.0, standing_height - 2.0 * capsule.radius)
	var target := standing_height - drop if held else standing_height
	if is_equal_approx(capsule.height, target):
		return
	# Sweep the current capsule upward before extending it under a low ceiling.
	var rise := target - capsule.height
	if rise > 0.0 and test_move(global_transform, Vector3.UP * rise):
		return
	var rate := 3.6
	if rise < 0. and not crouch_slide.active and is_on_floor():
		# Take the load over the last running step. Never force a rise
		# when a player enters a low space with some speed left.
		var speed := Vector2(velocity.x,velocity.z).length()
		var sprint := smoothstep(walk_speed, maxf(walk_speed+.1,crouch_slide.reference_speed), speed)
		rate *= lerpf(1.,.28,sprint)
	capsule.height = move_toward(capsule.height, target, rate * delta)
	var lowered := standing_height - capsule.height
	body.position.y = standing_center - lowered * 0.5

func reset_momentum() -> void:
	crouch_slide.reset()
	travel_requested = false
	sprint_blend = 0.
	traveller.reset_interpolation()

func _physics_process(delta: float) -> void:
	if not external_input or not movement_driver.is_valid(): return
	var command := external_input
	var jump := command.active and allow_jump and command.jump
	crouch_slide.update(self,command.active and command.crouch,jump,delta)
	var direction := Vector3.ZERO
	if command.active:
		_update_crouch(command.crouch or crouch_slide.active,delta)
		direction = traveller.movement(command.axis)
	travel_requested = not direction.is_zero_approx()
	movement_driver.call(delta,direction,command,jump)

func _face_travel(direction: Vector3, delta: float) -> void:
	if focus_weight > 0.:
		traveller.orbit.cancel_turn()
		global_rotation.y = rotate_toward(global_rotation.y,traveller.orbit.yaw,delta*9.)
		return
	global_rotation.y = traveller.orbit.facing(global_rotation.y,velocity,direction,delta,turn_rate,deg_to_rad(idle_pan_speed))
