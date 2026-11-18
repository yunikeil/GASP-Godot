extends RefCounted

# One reusable input sample per actor. X right, Y backwards.
# Jump and use are pulses. All other buttons are levels.
var active := false
var axis := Vector2.ZERO
var look := Vector2.ZERO
var sprint := false
var crouch := false
var brake := false
var jump := false
var jump_held := false
var use := false
var _space_down := false

func read_keyboard(enabled: bool, walking: bool) -> void:
	active = enabled
	jump = false
	axis = Vector2.ZERO
	if enabled:
		axis.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		axis.y = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	sprint = enabled and walking and Input.is_physical_key_pressed(KEY_SHIFT)
	crouch = enabled and walking and Input.is_physical_key_pressed(KEY_CTRL)
	brake = enabled and not walking and Input.is_physical_key_pressed(KEY_SPACE)
	jump_held = false
	if enabled and walking:
		if InputMap.has_action("jump"):
			jump_held = Input.is_action_pressed("jump")
			jump = Input.is_action_just_pressed("jump")
		else:
			jump_held = Input.is_physical_key_pressed(KEY_SPACE)
			jump = jump_held and not _space_down
			_space_down = jump_held

func stop() -> void:
	active = false
	axis = Vector2.ZERO
	sprint = false
	crouch = false
	brake = false
	jump = false
	jump_held = false
	_space_down = false
	use = false
