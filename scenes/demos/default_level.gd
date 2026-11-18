extends Node3D

const NativeGear = preload("res://integrations/uefn_equipment.gd")
@export var npc_level := false
var shortcuts := preload("res://ui/shortcuts.gd").new()
var _jump_pad := false
var crowd
var camera_presets := preload("res://integrations/gasp_camera.gd").new()
var visuals := preload("res://integrations/gasp_visuals.gd").new()
const Foley = preload("res://integrations/gasp_foley.gd")
var foley := Foley.new()
@export_range(-40., 0., .5, "suffix:dB") var foley_volume_db := Foley.DEFAULT_VOLUME_DB:
	set(value):
		foley_volume_db = value
		foley.volume_db = value
var _impact := MeshInstance3D.new()

const GEAR_MODELS = [preload("res://scenes/demos/carbine.tres"),preload("res://scenes/demos/sidearm.tres")]
var _cursor_released := false
var _allow_capture := false
var input_sample := preload("res://mechanics/controls/intent.gd").new()
var _crouch_toggled := false
var gear := NativeGear.new()
var reticle := preload("res://scenes/demos/aim_reticle.gd").new()
@onready var walker = $Walker
@onready var model: Node3D = $Walker/Traveller/Model

func _enter_tree() -> void:
	process_physics_priority = -100
	$Walker.bind_input(input_sample)

func _ready() -> void:
	_allow_capture = walker.mouse_capture_allowed()
	gear.attach(walker,model)
	for spec in GEAR_MODELS:
		gear.equip(spec)
	var hud := CanvasLayer.new()
	add_child(hud)
	hud.add_child(reticle)
	reticle.hide()
	walker.traveller.follow_actor()
	_sync_cursor()
	add_child(shortcuts)
	add_child(camera_presets)
	camera_presets.attach(walker.traveller)
	add_child(visuals)
	visuals.attach.call_deferred($FullBody)
	add_child(foley)
	foley.attach($FullBody)
	if npc_level:
		$Course.free()
		crowd = preload("res://scenes/demos/npc_level.gd").new()
		add_child(crowd)
		crowd.setup(self)
	else:
		$Course.enable_station()
	camera_presets.select_style(camera_presets.Style.MEDIUM)
	shortcuts.character(npc_level)
	gear.fired.connect(_on_shot)
	var mark := SphereMesh.new()
	mark.radius = .042
	mark.height = .084
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("ffac51")
	mark.material = material
	_impact.mesh = mark
	_impact.hide()
	add_child(_impact)

func _on_shot(origin: Vector3, impact: Vector3) -> void:
	_impact.visible = origin.distance_to(impact) < 119.99
	_impact.global_position = impact
	if _impact.visible:
		_impact.scale = Vector3.ONE
		create_tween().tween_property(_impact,"scale",Vector3.ONE*.15,.15)

func _physics_process(dt: float) -> void:
	input_sample.read_keyboard(true,true)
	input_sample.crouch = _crouch_toggled
	if _cursor_released: gear.loadout.set_aim(false)
	gear.update(dt,not _cursor_released and not input_sample.jump and walker.is_on_floor())
	if walker.focus_weight > 0.: input_sample.sprint = false
	var body = $FullBody
	body.world_input = Vector2.ZERO
	if input_sample.active:
		body.world_input = Input.get_vector("ui_left","ui_right","ui_up","ui_down")
		if Input.get_connected_joypads().size()>0:
			var id := Input.get_connected_joypads()[0]
			var stick := Vector2(Input.get_joy_axis(id,JOY_AXIS_LEFT_X),Input.get_joy_axis(id,JOY_AXIS_LEFT_Y))
			if stick.length()>.2:
				input_sample.axis = stick
				body.world_input = Vector2.ZERO
			input_sample.sprint = input_sample.sprint or Input.is_joy_button_pressed(id,JOY_BUTTON_LEFT_SHOULDER)
			input_sample.jump = input_sample.jump or _jump_pad
			input_sample.jump_held = input_sample.jump_held or Input.is_joy_button_pressed(id,JOY_BUTTON_A)
			var look := Vector2(Input.get_joy_axis(id,JOY_AXIS_RIGHT_X),Input.get_joy_axis(id,JOY_AXIS_RIGHT_Y))
			if look.length()>.2:
				walker.traveller.orbit.yaw -= look.x*dt*PI
				walker.traveller.orbit.pitch = clampf(walker.traveller.orbit.pitch-look.y*dt*PI,-1.3,1.3)
	_jump_pad = false
	camera_presets.aim_requested = body.aim_requested
	camera_presets.strafing = body.strafing or body.aim_requested

func teleport_to_target():
	if $FullBody.traversal.active or (crowd and crowd.player_action.phase!=0): return
	var eye := get_viewport().get_camera_3d()
	if not eye: return
	var cast := PhysicsShapeQueryParameters3D.new()
	var shape := SphereShape3D.new()
	shape.radius = .32
	cast.shape = shape
	cast.transform = Transform3D(Basis.IDENTITY,eye.global_position)
	cast.motion = -eye.global_basis.z*100.
	cast.exclude = [walker.get_rid()]
	var space: PhysicsDirectSpaceState3D = walker.get_world_3d().direct_space_state
	var span := space.cast_motion(cast)
	if span[0]>=1.: return
	cast.transform.origin += cast.motion*span[1]
	cast.motion = Vector3.ZERO
	var hit := space.get_rest_info(cast)
	if hit.is_empty(): return
	var point: Vector3 = hit.point+hit.normal*.50
	# UE teleports the capsule centre. Reject a destination with no headroom.
	cast.shape = walker.capsule
	cast.transform.origin = point+Vector3.UP*.87
	if not space.intersect_shape(cast,1).is_empty(): return
	walker.global_position = point
	walker.velocity = Vector3.ZERO
	walker.reset_momentum()
	$FullBody.reset_motor()
	walker.traveller.reset_interpolation()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_A: _jump_pad = true
			JOY_BUTTON_B: _crouch_toggled = not _crouch_toggled
			JOY_BUTTON_Y:
				if crowd: crowd.interact()
			JOY_BUTTON_RIGHT_SHOULDER: $FullBody.normal_run = not $FullBody.normal_run
			JOY_BUTTON_RIGHT_STICK: $FullBody.strafing = not $FullBody.strafing
			JOY_BUTTON_DPAD_RIGHT: $Caption.say(visuals.cycle(),1.5,true)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_N: $Caption.say($FullBody.switch_motor(),1.5,true); return
			KEY_F4:
				get_tree().change_scene_to_file("res://scenes/demos/animation_library.tscn")
				return
			KEY_F1:
				if npc_level: get_tree().change_scene_to_file("res://scenes/demos/default_level.tscn")
				return
			KEY_J: teleport_to_target(); return
			KEY_F9:
				get_tree().change_scene_to_file("res://scenes/demos/default_level.tscn" if npc_level else "res://scenes/demos/npc_level.tscn")
				return
			KEY_E:
				if crowd: crowd.interact()
				return
			KEY_R:
				$FullBody.reset_motor()
				if crowd: crowd.player_action.cancel(walker)
				_crouch_toggled = false
				gear.loadout.reset()
				walker.focus_weight = 0.
				walker.position = Vector3(0,.01,0)
				walker.velocity = Vector3.ZERO
				walker.rotation.y = 0.
				walker.reset_momentum()
				walker.traveller.orbit.reset(0.,-.18)
			KEY_F5: $Caption.say(camera_presets.cycle(),1.5,true); return
			KEY_M: $Caption.say(visuals.cycle(),1.5,true); return
			KEY_CTRL:
				$FullBody.normal_run = not $FullBody.normal_run
			KEY_V:
				camera_presets.switch_shoulder()
				walker.traveller.orbit.switch_shoulder()
			KEY_C: _crouch_toggled = not _crouch_toggled
			KEY_P: _toggle_prediction()
			KEY_1: gear.loadout.select(&"carbine")
			KEY_2: gear.loadout.select(&"sidearm")
			KEY_H:
				gear.loadout.set_aim(false)
				gear.loadout.select(&"")
			KEY_ESCAPE:
				_cursor_released = true
				$FullBody.aim_requested = false
				_sync_cursor()
	if event is InputEventMouse and _cursor_released:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_cursor_released = false
			_sync_cursor()
		return
	if event is InputEventMouseMotion:
		walker.traveller.orbit.mouse_look(event,walker.sensitivity*lerpf(1.,.68,walker.focus_weight))
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_MIDDLE:
				if event.pressed: $FullBody.strafing = not $FullBody.strafing
			MOUSE_BUTTON_RIGHT:
				$FullBody.aim_requested = event.pressed
				gear.loadout.set_aim(event.pressed)
			MOUSE_BUTTON_LEFT:
				if input_sample.active and event.pressed: gear.trigger()

func _process(_dt: float) -> void:
	reticle.show_aim(walker.focus_weight if gear.loadout.ready else 0.,gear.blocked)
	if _preview: _prediction()

func _sync_cursor() -> void:
	if _allow_capture:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _cursor_released else Input.MOUSE_MODE_CAPTURED

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_EXIT_TREE:
		_cursor_released = true
		if _allow_capture and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# Draw the last motion-matching query in its original world frame.
# P toggles this overlay. No geometry or material when disabled.
var _preview: MeshInstance3D
var prediction_source: Callable

func _toggle_prediction() -> void:
	if _preview:
		_preview.queue_free()
		_preview = null
		return
	_preview = MeshInstance3D.new()
	_preview.mesh = ImmediateMesh.new()
	_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.vertex_color_use_as_albedo = true
	ink.cull_mode = BaseMaterial3D.CULL_DISABLED
	_preview.material_override = ink
	add_child(_preview)
	_preview.top_level = true
	$Caption.say("P  ·  Predicted path at 0.35 / 0.70 / 1.00 s",3.)

func _prediction() -> void:
	var snapshot: Dictionary = prediction_source.call() if prediction_source.is_valid() else {}
	_preview.visible = walker.travel_requested and not snapshot.is_empty()
	if _preview.visible: _draw_path(snapshot.frame,snapshot.trajectory)

func _draw_path(frame: Transform3D, trajectory) -> void:
	_preview.global_transform = frame
	var path := _preview.mesh as ImmediateMesh
	path.clear_surfaces()
	path.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var last := Vector3.UP*.075
	for sample in trajectory:
		var point := Vector3(sample.x, last.y, sample.z)
		var heading := Vector3.FORWARD.rotated(Vector3.UP, sample.y)
		var cross := heading.cross(Vector3.UP)*.094
		var edge := (point-last).normalized().cross(Vector3.UP)*.014
		path.surface_set_color(Color("28d4cd"))
		for vertex in [last-edge,last+edge,point+edge,point+edge,point-edge,last-edge]:
			path.surface_add_vertex(vertex)
		path.surface_set_color(Color("ffc547"))
		for vertex in [point+heading*.15,point-cross-heading*.076,point+cross-heading*.076]:
			path.surface_add_vertex(vertex)
		last = point
	path.surface_end()
