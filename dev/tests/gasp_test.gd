extends SceneTree
var failed := false
var mouse := Input.mouse_mode

func _initialize():
	call_deferred("test")

func check(ok: bool, message: String):
	if not ok:
		failed = true
		push_error(message)

# UE reference routes start walking with orientation driven by movement.
func walking_level():
	var level = load("res://scenes/demos/default_level.tscn").instantiate()
	var body = level.get_node("FullBody")
	body.normal_run = false
	body.strafing = false
	return level

func frames(n: int):
	for i in n:
		await physics_frame

func press(key: Key, down: bool):
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func tap(key: Key):
	press(key,true)
	await frames(2)
	press(key,false)
	await frames(2)

func test():
	quit(1)
