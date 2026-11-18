extends Node

const Bank = preload("res://mechanics/character/full_body/bank.gd")
const Traversal = preload("res://mechanics/character/full_body/traversal.gd")
@export_file("*.res") var traversal_path: String
var traversal: Traversal
var seat
const Controller = preload("res://mechanics/character/full_body/controller.gd")
const CLEARANCE_TURN_RATE := PI / 3.
const CLEARANCE_TURN_HOLD := .18
@export var skin: PackedScene
# Only load the motion archive when the lab is attached.
@export_file("*.res") var bank_path: String
@export_file("*.res") var lean_profile_path: String
## Optional for boots that extend below the source clip's ball/heel markers.
@export var ground_contact_soles := false
var bank: Bank
@onready var lab = get_parent()
const Rig = preload("res://mechanics/character/full_body/foot_rig.gd")
var feet: Rig
var controller: Controller
var actor: Node3D
var rig: Skeleton3D
var _aim_heading := NAN
var active := false
var _debug := false
@export var motor := preload("res://mechanics/character/full_body/motor.gd").new()
const Mover = preload("res://mechanics/character/full_body/mover.gd")
var _cmc
var goal := Vector3.ZERO
var low := false
var normal_run := true
var strafing := true
var aim_requested := false
var world_input := Vector2.ZERO
var _face_camera := false
var _forward_limit := 0.
var air_phase := -1.
var _descent := 0.
var _last_clearance_yaw := INF
var _turn_clearance_time := 0.

func _ready() -> void:
	ground_contact_soles = ground_contact_soles or "--ground-soles" in OS.get_cmdline_user_args()
	call_deferred("_attach")

func _attach() -> void:
	var w = lab.walker
	if ResourceLoader.exists(bank_path):
		bank = load(bank_path) as Bank
	if not bank:
		push_error("GASP motion archive unavailable at " + bank_path)
		lab.get_node("Caption").say("GASP · Animation bank unavailable",6.)
		return
	actor = skin.instantiate()
	lab.model.add_child(actor)
	actor.rotation.y = PI
	actor.hide()
	rig = actor.find_child("Skeleton3D",true,false)
	w.traveller.pose_driver = _animate
	w.movement_driver = _move
	lab.prediction_source = _prediction
	actor.show()
	active = true
	lab.gear.bind_native(rig,actor.transform*rig.transform)
	w.walk_speed = motor.walk
	w.crouch_speed = motor.crouch
	var drop: float = w.standing_height-w.capsule.height
	w.standing_height = 1.72
	w.standing_center = .87
	w.capsule.radius = .30
	w.crouch_drop = .52
	w.floor_snap_length = .035
	w.capsule.height = w.standing_height-minf(drop,w.crouch_drop)
	w.body.position.y = w.standing_center-.5*minf(drop,w.crouch_drop)
	w.traveller.reset_interpolation()
	rig.reset_bone_poses()
	controller = Controller.new(bank,rig,motor)
	if not lean_profile_path.is_empty() and ResourceLoader.exists(lean_profile_path):
		var profile := load(lean_profile_path) as Controller.LeanProfile
		if profile:
			controller.lean_layer = Controller.LeanProfile.Driver.new(profile,rig)
	if not traversal_path.is_empty():
		var actions := load(traversal_path) as Bank
		if actions and actions.bones == bank.bones:
			traversal = Traversal.new(actions)
		else:
			push_error("Missing or incompatible traversal data")
	feet = Rig.new(rig,w)
	feet.ground_contact_soles = ground_contact_soles

func switch_motor() -> String:
	var w = lab.walker
	if not active or not w.is_on_floor() or w.crouch_slide.active or (traversal and traversal.active) or (seat and seat.phase != 0):
		return "Stand on the ground to switch controllers"
	if motor is Mover:
		motor = _cmc
	else:
		_cmc = motor
		motor = Mover.new()
	w.crouch_slide.dynamics = motor as Mover
	w.walk_speed = motor.walk
	w.crouch_speed = motor.crouch
	controller.motor = motor
	controller.resume_motion(w.global_position,w.velocity.slide(Vector3.UP))
	return "Mover" if motor is Mover else "CMC"

func reset_motor() -> void:
	if motor is Mover: motor.reset_motion()

func _face_aim(delta: float) -> void:
	var w = lab.walker
	var heading: float = lab.model.global_rotation.y
	var focus: float = w.focus_weight if w.is_on_floor() and lab.gear.loadout.held else 0.
	if is_nan(_aim_heading):
		if focus == 0.: return
		_aim_heading = heading
	var goal_yaw := lerp_angle(heading,w.traveller.orbit.yaw,focus)
	_aim_heading = rotate_toward(_aim_heading,goal_yaw,delta*10.)
	lab.model.global_rotation.y = _aim_heading
	if focus == 0. and absf(angle_difference(heading,_aim_heading)) < .001:
		_aim_heading = NAN

func _move(dt: float, direction: Vector3, command, jump: bool) -> bool:
	if not active: return false
	var w = lab.walker
	if seat and seat.phase!=0 and seat.advance(dt,w,controller,not direction.is_zero_approx(),command.sprint):
		reset_motor()
		air_phase = -1.
		return true
	var mover := motor as Mover
	var flat: Vector3 = w.velocity.slide(Vector3.UP)
	var grounded: bool = w.is_on_floor()
	var slide = w.crouch_slide
	low = (command.crouch and command.active) or (w.capsule.height<w.standing_height-.005 and w.test_move(w.global_transform,Vector3.UP*(w.standing_height-w.capsule.height)))
	if not world_input.is_zero_approx() and command.active:
		direction = Vector3(world_input.x,0.,world_input.y).normalized()
	var facing := Vector3.FORWARD.rotated(Vector3.UP,w.traveller.orbit.yaw)
	_face_camera = (strafing or aim_requested) and w.traveller.view==1
	var sprint: bool = command.sprint and not (mover and aim_requested) and motor.can_sprint(direction,facing,_face_camera)
	_forward_limit = motor.crouch if low else (motor.sprint if sprint else (motor.run if normal_run else motor.walk))
	if sprint and not low: _face_camera = false
	var speed := motor.speed_limit(_forward_limit,flat,facing,_face_camera)
	# As in SandboxCharacter_CMC, both the camera and keys supply world input.
	goal = direction*speed
	if traversal and traversal.move(dt,w,controller,direction,jump or (command.active and command.jump_held and w.allow_jump),low):
		if mover: mover.reset_motion(w.velocity.slide(Vector3.UP))
		_descent = 0.
		w.sprint_blend = smoothstep(motor.walk,motor.sprint,w.velocity.slide(Vector3.UP).length())
		w.traveller.orbit.cancel_turn()
		air_phase = 1.99 if traversal.finished and traversal.probe.kind=="Vault" else -1.
		_aim_heading = NAN
		return true
	var jump_velocity := float(w.velocity.y)
	if slide.active:
		flat = mover.move_slide(flat,direction,dt,slide.age,w.get_floor_normal()) if mover else slide.move(flat,direction,dt)
	elif grounded:
		flat = motor.advance(flat,direction,_forward_limit,dt,false,speed)
		if jump and not low:
			jump_velocity = motor.jump_speed
			grounded = false
	elif mover:
		flat = mover.advance(flat,direction,_forward_limit,dt,true,speed)
	# CMC preserves takeoff momentum. Mover has its own air control.
	if mover:
		var target: float = w.global_rotation.y
		if _face_camera: target = w.traveller.orbit.yaw
		elif not direction.is_zero_approx(): target = atan2(-direction.x,-direction.z)
		w.traveller.orbit.cancel_turn()
		w.global_rotation.y = mover.advance_facing(w.global_rotation.y,target,flat.length(),dt,not direction.is_zero_approx(),not grounded,slide.active)
	elif _face_camera and grounded:
		w.traveller.orbit.cancel_turn()
		w.global_rotation.y = w.traveller.orbit.yaw
	elif not direction.is_zero_approx():
		w.traveller.orbit.cancel_turn()
		var desired := atan2(-direction.x,-direction.z)
		if grounded:
			w.global_rotation.y = desired
	elif w.traveller.view != 0 and grounded:
		w._face_travel(direction,dt)
	var fall := 0. if grounded else motor.gravity*dt
	if mover and not grounded: fall = jump_velocity-mover.advance_vertical(jump_velocity,dt)
	w.velocity = flat+Vector3.UP*(jump_velocity-.5*fall)
	_descent = maxf(0.,-w.velocity.y)
	w.move_and_slide()
	if w.is_on_floor():
		if air_phase>=1. and air_phase<2.:
			air_phase = 2.
		elif air_phase>=2.:
			air_phase += dt/.3
			if air_phase>=3.: air_phase = -1.
		w.velocity.y = 0.
	else:
		w.velocity.y -= .5*fall
		air_phase = clampf(1.5-.5*w.velocity.y/motor.jump_speed,1.,1.999)
	w.sprint_blend = smoothstep(motor.walk,motor.sprint,flat.length())
	return true

func _animate(delta: float) -> Skeleton3D:
	if not active: return null
	var w = lab.walker
	var slide = w.crouch_slide
	if (traversal and traversal.active) or (seat and seat.phase!=0):
		lab.model.global_transform = Transform3D(Basis(Vector3.UP,controller.yaw),controller.origin)
		feet.resolve(w.global_position,controller.player.pose,false,false,delta)
		lab.gear.carry_native(delta)
		if _debug:
			lab.get_node("Caption").say(controller.player.current.key,.25)
		return rig
	var wall: bool = w.is_on_wall() and w.is_on_floor()
	var airborne: bool = not w.is_on_floor()
	var travel: Vector3 = w.velocity.slide(Vector3.UP)
	if wall:
		travel = w.get_real_velocity().slide(Vector3.UP)
	var intent := travel if airborne else goal
	# Falling speed alone cannot predict a landing. Sweep the actual body
	# through the remaining anticipation interval, rejecting side walls.
	var near_floor := not airborne
	if airborne and _descent > 0.:
		var hit := KinematicCollision3D.new()
		var lead: float = .20*2.*motor.jump_speed/motor.gravity
		var path: Vector3 = w.velocity*lead-Vector3.UP*(.5*motor.gravity*lead*lead)
		near_floor = w.test_move(w.global_transform,path,hit) and hit.get_normal().y>=cos(w.floor_max_angle)
	controller.strafe_limit = _forward_limit if _face_camera else 0.
	controller.update(delta,w.global_position,w.global_rotation.y,travel,intent,
			low,air_phase,slide.age,slide.remaining if slide.active else 0.,
			w.traveller.orbit.turn_remaining() if w.traveller.view != 0 else 0.,wall,near_floor,_descent)
	lab.model.global_transform = Transform3D(Basis(Vector3.UP,controller.yaw),controller.origin)
	_face_aim(delta)
	# A foot can still be releasing the old support when the new heading
	# has settled. Keep swing clearance available through that handoff.
	if is_finite(_last_clearance_yaw) and absf(angle_difference(_last_clearance_yaw, controller.yaw)) > CLEARANCE_TURN_RATE * delta:
		_turn_clearance_time = CLEARANCE_TURN_HOLD
	else:
		_turn_clearance_time = maxf(0., _turn_clearance_time - delta)
	_last_clearance_yaw = controller.yaw
	feet.avoid_shoe_overlap = controller.state == "Pivot" or _turn_clearance_time > 0.
	feet.landing_transfer = controller.landing_transfer and not goal.is_zero_approx()
	var supported: bool = w.is_on_floor() and controller.state not in ["Slide","SlideIn","Recover"]
	feet.resolve(w.global_position,controller.player.pose,supported,controller.state=="Stop",
			delta,controller.lean,controller.player.layers.size()>1)
	controller.search.plant_anchors = feet.plants()
	var view := Vector2.INF
	if airborne and w.traveller.view != 0:
		var orbit = w.traveller.orbit
		view = Vector2(orbit.yaw,orbit.pitch) + w.traveller.glance
	controller.air_look.apply(delta,airborne,controller.yaw,view)
	lab.gear.solve_native(delta)
	if _debug:
		var clip := controller.player.current
		lab.get_node("Caption").say("%s   ·   %s   ·   %d / %d   ·   %d poses" % [controller.group,clip.key,clip.frame,clip.end,controller.search.candidates],.25,true)
	return rig

func _prediction() -> Dictionary:
	if not active or not controller or controller.state=="" or (traversal and traversal.active): return {}
	return {"frame":controller.search.reference, "trajectory":controller.search.query.slice(2)}

func _input(event: InputEvent) -> void:
	if not actor or not event is InputEventKey or not event.pressed or event.echo: return
	match event.physical_keycode:
		KEY_F7: _debug = not _debug
		KEY_F8:
			normal_run = not normal_run
			lab.get_node("Caption").say("W  ·  Run" if normal_run else "W  ·  Walk",1.5)
