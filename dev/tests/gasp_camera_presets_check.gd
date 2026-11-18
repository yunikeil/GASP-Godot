extends SceneTree

const Presets = preload("res://integrations/gasp_camera.gd")
const Walker = preload("res://mechanics/character/walker.tscn")

var failed := false

func _initialize() -> void:
	call_deferred("_test")

func _check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failed = true

func _frames(count: int) -> void:
	for i in count:
		await physics_frame

func _test() -> void:
	var mouse := Input.mouse_mode
	var scene := Node3D.new()
	root.add_child(scene)
	var walker := Walker.instantiate() as CharacterBody3D
	scene.add_child(walker)
	walker.set_physics_process(false)
	walker.traveller.follow_actor()
	walker.traveller.orbit.reset(0., 0.)
	var base_camera: Camera3D = walker.traveller.camera
	var base_camera_fov := base_camera.fov
	var adapter := Presets.new()
	scene.add_child(adapter)
	adapter.attach(walker.traveller)
	await _frames(3)
	_check(root.get_camera_3d() == base_camera, "Attaching the adapter must retain the existing view")
	# Expected framing from GASP 5.7's exported CameraRig_*_*.t3d files at
	# zero yaw and pitch. The Godot actor pivot is at foot level.
	var expected := [
		[Vector3(.40, 1.48, 1.65), Vector3(.40, 1.48, 1.40), Vector3(.40, 1.48, .75)],
		[Vector3(.40, 1.28, 2.20), Vector3(.50, 1.38, 1.80), Vector3(.50, 1.38, 1.60)],
		[Vector3(.40, 1.48, 3.00), Vector3(.60, 1.38, 2.50), Vector3(.60, 1.38, 2.20)],
	]
	for style in expected.size():
		adapter.cycle()
		for mode in 3:
			adapter.strafing = mode == 1
			walker.focus_weight = 1. if mode == 2 else 0.
			await _frames(75)
			var camera := adapter.active_camera()
			if camera == null:
				_check(false, "Preset view became inactive")
				quit(1)
				return
			var name := "%s, mode %d" % [Presets.LABELS[style], mode]
			var relative := camera.global_position - walker.global_position
			var horizontal_fov := rad_to_deg(2. * atan(tan(deg_to_rad(camera.fov * .5)) * (16. / 9.)))
			_check(relative.distance_to(expected[style][mode]) < .008, "Incorrect GASP offset for %s: %s" % [name, relative])
			_check(absf(horizontal_fov - (70. if mode == 2 else 80.)) < .01, "Incorrect GASP FOV for %s" % name)
			_check(absf(camera.near - .02) < .001, "Incorrect GASP near plane")
	walker.focus_weight = 0.
	walker.traveller.orbit.rotate_by(Vector2(.4, -.27))
	await _frames(70)
	var active := adapter.active_camera()
	var frame: Basis = walker.traveller.orbit.view_basis(Vector2.ZERO)
	_check(active.global_basis.z.distance_to(frame.z) < .0005, "Camera must rotate with the existing input orbit")
	adapter.switch_shoulder()
	await _frames(30)
	var boom_origin := walker.global_position + Vector3.UP * .98
	_check(absf((active.global_position - boom_origin).dot(frame.x) + .4) < .006, "Shoulder swap must mirror the lateral offset")
	walker.traveller.orbit.reset(0., 0.)
	walker.capsule.height -= walker.crouch_drop
	await _frames(25)
	_check(absf(active.global_position.y - walker.global_position.y - .98) < .008, "Crouch must apply the rig's -50 cm camera offset")
	walker.capsule.height = walker.standing_height
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(5., 5., .3)
	shape.shape = box
	wall.add_child(shape)
	scene.add_child(wall)
	wall.position.z = 1.65
	await _frames(5)
	_check(active.global_position.z < 1.44, "GASP camera must sweep before crossing a wall")
	wall.queue_free()
	await _frames(4)
	_check(active.global_position.z < 2., "Camera must ease out after the wall clears")
	await _frames(75)
	_check(absf(active.global_position.z - 3.) < .005, "Camera must recover full arm length")
	var observer := Camera3D.new()
	scene.add_child(observer)
	walker.traveller.inspect_actor(observer)
	await _frames(3)
	_check(root.get_camera_3d() == observer, "Selected preset must yield to the inspection view")
	walker.traveller.follow_actor()
	await _frames(3)
	_check(root.get_camera_3d() == active, "Selected preset must return on leaving inspection")
	_check(adapter.cycle() == "GASP Close" and root.get_camera_3d() == active, "Expected Close after Far")
	_check(is_equal_approx(base_camera.fov, base_camera_fov), "Presets must preserve the existing camera lens")
	_check(mouse == Input.mouse_mode, "Camera preset check changed the mouse mode")
	print("GASP camera presets checked: nine rig offsets, lens, crouch, shoulder, collision, inspection and preset wraparound")
	quit(1 if failed else 0)
