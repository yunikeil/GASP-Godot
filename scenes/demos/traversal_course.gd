extends Node3D
# UE 5.7 DefaultLevel, relative to PlayerStart. Only this station owns the layout.
const Layout = preload("res://scenes/demos/course_layout.json")
const Grid = preload("res://scenes/demos/course_grid.gdshader")
const NAMES := ["HURDLE", "CLIMB", "COMBO", "VAULT", "CATCH", "DROP", "SLOPE"]

# LevelVisuals style 01 (also NPC), 02 and 03 use linear colours in Unreal.
const HAZE := [Color(.261349,.261177,.302083), Color(.484375,.655383,1.), Color(.539931,.447917,1.)]
const FLOOR := [Color(.105,.105,.105), Color(.510417,.510417,.510417), Color(.258463,.236978,.541667)]
const SOLID := [Color(.3,.3,.3), Color(.510417,.510417,.510417), Color(.510417,.510417,.510417)]
const LEDGE := [Color(.18,.50,.43), Color(.25,.25,.25), Color(.85,.264066,.132812)]

var pads: Array[Vector3] = []
var destinations: Array[Vector3] = []
var _cooldown := 0.
var _floor: ShaderMaterial
var _solid: ShaderMaterial
var _ledge: ShaderMaterial
@onready var lab = get_parent()

func _material(floor_grid := false) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = Grid
	mat.set_shader_parameter("floor_grid",floor_grid)
	return mat

func _apply_style(index: int) -> void:
	var env: Environment = lab.get_node("Environment").environment
	# Match the horizon with fixed exposure in Godot. UE fog density is 0.3 / 0.2 / 0.2.
	var haze: Color = HAZE[index] * (.59 if index == 0 else .46)
	haze.a = 1.
	env.background_color = haze.linear_to_srgb()
	env.fog_light_color = env.background_color
	env.fog_depth_end = 78. if index == 0 else 112.
	_floor.set_shader_parameter("tint", FLOOR[index].linear_to_srgb())
	_solid.set_shader_parameter("tint", SOLID[index].linear_to_srgb())
	_ledge.set_shader_parameter("tint", LEDGE[index].linear_to_srgb())

func _ready() -> void:
	_solid = _material()
	_ledge = _material()
	_floor = _material(not lab.npc_level)
	lab.get_node("Floor/Grid").material_override = _floor
	_apply_style(0 if lab.npc_level else 2)
	for row in Layout.data.blocks:
		_block(row)
	for pair in Layout.data.pads:
		var id := int(pair[1])
		var pos := _vec(pair[0])
		pads.append(pos)
		destinations.append(_vec(Layout.data.destinations[str(id)]))
		_pad(pos,id)
	for i in 7:
		var x := float(i-3)*8.
		var id := [1,2,3,4,5,7,6][i] as int
		_label(Vector3(x,.015,-22.),"%02d   /   %s"%[id,NAMES[id-1]],.009,true)

func _vec(v: Array) -> Vector3:
	return Vector3(v[0],v[1],v[2])

func _block(row: Array) -> void:
	var body := StaticBody3D.new()
	var surface := MeshInstance3D.new()
	var collider := CollisionShape3D.new()
	var size := _vec(row[1])
	body.rotation_degrees.x = row[2]
	body.position = _vec(row[0])
	if row[4]:
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = size.x*.5
		cylinder.bottom_radius = size.x*.5
		cylinder.height = size.y
		var shape := CylinderShape3D.new()
		shape.radius = size.x*.5
		shape.height = size.y
		body.position.y += size.y*.5
		collider.shape = shape
		surface.mesh = cylinder
	else:
		var box := BoxMesh.new()
		box.size = size
		var shape := BoxShape3D.new()
		shape.size = size
		body.position += body.basis * Vector3(size.x,size.y,-size.z)*.5
		collider.shape = shape
		surface.mesh = box
	surface.material_override = _ledge if row[3] else _solid
	if row[3]: body.add_to_group(&"traversable")
	body.add_child(surface)
	body.add_child(collider)
	add_child(body)

func _pad(pos: Vector3, id: int) -> void:
	var disk := CylinderMesh.new()
	disk.height = .018
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("214fdf")
	disk.material = mat
	var plate := MeshInstance3D.new()
	plate.mesh = disk
	plate.position = pos + Vector3.UP*.009
	add_child(plate)
	_label(pos + Vector3.UP*.022,"↑ %02d"%id,.006,true)
	if pos.z > -2.:
		_label(pos + Vector3.UP*1.04,"01   /   HURDLE\nSPACE  ·  VAULT",.0026,false)

func _label(pos: Vector3, caption: String, scale_px: float, flat: bool) -> void:
	var mark := Label3D.new()
	mark.text = caption
	mark.font_size = 48
	mark.pixel_size = scale_px
	mark.outline_size = 5
	mark.outline_modulate = Color("313967")
	mark.position = pos
	if flat:
		mark.rotation.x = -PI*.5
		# Fade floor lettering before it collapses into single-pixel glints.
		mark.visibility_range_end = 12.
		mark.visibility_range_end_margin = 4.
		mark.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	else:
		mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(mark)

func _physics_process(dt: float) -> void:
	_cooldown -= dt
	var w = lab.walker
	if _cooldown > 0. or not w or not w.is_on_floor(): return
	if not _buttons.is_empty(): _station_step(w.global_position)
	for i in pads.size():
		var offset: Vector3 = w.global_position-pads[i]
		if absf(offset.y) > .12 or offset.length_squared() > .25: continue
		w.reset_momentum()
		w.velocity = Vector3.ZERO
		w.global_position = destinations[i]+Vector3.UP*.012
		w.global_rotation.y = 0.
		w.traveller.orbit.reset(0.,-.18)
		w.traveller.reset_interpolation()
		_cooldown = .45
		return
# UE DefaultLevel button locations relative to PlayerStart.
var _buttons := []
var _over := -1

func enable_station():
	add_child(preload("res://scenes/demos/parkour_landscape.scn").instantiate())
	for row in [
		[Vector3(-2,0,2),"01",Color(.057292,.057292,.057292)],
		[Vector3(0,0,2),"02",Color(.359375,.359375,.359375)],
		[Vector3(2,0,2),"03",Color(.174138,.160482,.354167)],
		[Vector3(3.5,0,-1),"F5    CAMERA",Color(.109288,.028993,.577581)],
		[Vector3(5,0,-1),"M    MODEL",Color(.109777,.338542,.093452)],
		[Vector3(-6.126681,0,2.009715),"F9    NPC",Color(.1,.37,.31)]
	]:
		var plate := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(1.,.02,1.)
		var paint := StandardMaterial3D.new()
		paint.albedo_color = row[2].linear_to_srgb()
		mesh.material = paint
		plate.mesh = mesh
		plate.position = row[0]+Vector3.UP*.01
		add_child(plate)
		_buttons.append(plate)
		_label(plate.position+Vector3.UP*.025,row[1],.0023,true)
	_label(Vector3(-6.126681,1.,2.009715),"NPC LEVEL",.004,false)

func _station_step(position: Vector3):
	var selected := -1
	for i in _buttons.size():
		var d: Vector3 = (position-_buttons[i].position).abs()
		if d.x<.5 and d.z<.5 and d.y<.24: selected = i
	if selected == _over: return
	_over = selected
	match selected:
		0,1,2:
			_apply_style(selected)
		3: lab.get_node("Caption").say(lab.camera_presets.cycle(),1.5,true)
		4: lab.get_node("Caption").say(lab.visuals.cycle(),1.5,true)
		5: get_tree().call_deferred("change_scene_to_file","res://scenes/demos/npc_level.tscn")
