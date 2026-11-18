extends Node3D
## Inspect the unwarped skeleton independently of the movement controller.
const Playback = preload("res://mechanics/character/full_body/playback.gd")
const Bank = preload("res://mechanics/character/full_body/bank.gd")
const DIR := "res://mechanics/character/full_body/"
var index: Dictionary = preload(DIR+"library.json").data
var banks := {}
var actor := preload(DIR+"performer.scn").instantiate()
var camera := Camera3D.new()
var clips := ItemList.new()
var info := Label.new()
var search := LineEdit.new()
var progress := HSlider.new()
var player: Playback
var paused := false
var angle := -.58
var distance := 4.1
var selected := ""

func _ready():
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	add_child(actor)
	add_child(camera)
	camera.fov = 36.
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("192839")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("baccdf")
	env.ambient_light_energy = .83
	camera.environment = env
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52.,-30.,0.)
	light.shadow_enabled = true
	light.light_energy = 1.65
	add_child(light)
	var floor_mesh := MeshInstance3D.new()
	var platform := CylinderMesh.new()
	platform.top_radius = 1.55
	platform.bottom_radius = 1.6
	platform.height = .12
	platform.material = StandardMaterial3D.new()
	platform.material.albedo_color = Color("466583")
	floor_mesh.mesh = platform
	floor_mesh.position.y = -.062
	add_child(floor_mesh)
	_build_ui()
	filter_clips("")
	for i in clips.item_count:
		if "M_Neutral_Run_Loop_F" in clips.get_item_text(i):
			select(i)
			break

func _build_ui():
	var ui := CanvasLayer.new()
	add_child(ui)
	var panel := VBoxContainer.new()
	ui.add_child(panel)
	panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_left = 48
	panel.offset_right = 882
	panel.offset_top = 54
	panel.offset_bottom = -54
	panel.add_theme_constant_override("separation",18)
	var title := Label.new()
	title.text = "GASP    /    UEFN      ·      1,374"
	title.add_theme_font_size_override("font_size",46)
	panel.add_child(title)
	search.placeholder_text = "Search   ·   Sprint, Vault, Relaxed…"
	search.clear_button_enabled = true
	search.text_changed.connect(filter_clips)
	search.text_submitted.connect(func(_value): clips.grab_focus())
	search.add_theme_font_size_override("font_size",32)
	panel.add_child(search)
	clips.size_flags_vertical = Control.SIZE_EXPAND_FILL
	clips.add_theme_font_size_override("font_size",26)
	clips.add_theme_constant_override("v_separation",10)
	clips.item_selected.connect(select)
	panel.add_child(clips)
	var footer := VBoxContainer.new()
	ui.add_child(footer)
	footer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_left = 960
	footer.offset_right = -56
	footer.offset_top = -184
	footer.offset_bottom = -42
	footer.add_theme_constant_override("separation",18)
	info.add_theme_font_size_override("font_size",30)
	footer.add_child(info)
	progress.step = .1
	progress.focus_mode = Control.FOCUS_NONE
	progress.value_changed.connect(func(frame):
		paused = true
		player.evaluate(0.,frame))
	footer.add_child(progress)
	var help := Label.new()
	help.add_theme_font_size_override("font_size",27)
	help.text = "Space   Play / pause       RMB   Orbit       Wheel   Zoom       F4   Back to course"
	footer.add_child(help)

func filter_clips(query: String):
	clips.clear()
	for label in index:
		if query.is_empty() or label.findn(query)>=0:
			clips.add_item(label)
	if clips.item_count: select(0)

func bank_for(id: String) -> Bank:
	if not banks.has(id): banks[id] = load(DIR+id+".res")
	return banks[id]

func select(i: int):
	clips.select(i)
	clips.ensure_current_is_visible()
	selected = clips.get_item_text(i)
	var item: Array = index[selected]
	var bank := bank_for(item[0])
	if not player: player = Playback.new(bank,actor.find_child("Skeleton3D",true,false))
	player.layers.clear()
	player.play(item[1],0.,.01,bank.count(item[1])>1,false,bank)
	player.evaluate(.01,0.)
	paused = false
	progress.max_value = maxi(player.current.end,1)
	progress.editable = player.current.end>0

func _input(event):
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode in [KEY_F1, KEY_F4]:
			get_tree().change_scene_to_file("res://scenes/demos/default_level.tscn")
			return
		if event.physical_keycode==KEY_SPACE and not search.has_focus():
			get_viewport().set_input_as_handled()
			paused = not paused
		if event.physical_keycode==KEY_ESCAPE: search.release_focus()
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		angle -= event.relative.x*.006
	if event is InputEventMouseButton and event.pressed and event.position.x>900:
		if event.button_index==MOUSE_BUTTON_WHEEL_UP: distance = maxf(distance-.25,2.)
		if event.button_index==MOUSE_BUTTON_WHEEL_DOWN: distance = minf(distance+.25,8.)

func _process(dt):
	if not player: return
	if not paused: player.evaluate(dt)
	var sample := player.current
	actor.rotation.y = PI+sample.yaw
	var point := Vector3.UP*.95
	var offset := Vector3(0.,.25,-distance).rotated(Vector3.UP,angle)
	camera.look_at_from_position(point+offset,point)
	camera.h_offset = -distance*.19
	progress.set_value_no_signal(sample.frame)
	info.text = "%s     /     %d  ·  %d     %s" % [selected,sample.frame,sample.end,"Ⅱ" if paused else ""]
