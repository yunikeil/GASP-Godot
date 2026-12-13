extends Node3D

const Items = preload("res://mechanics/equipment/loadout.gd")
const Item = preload("res://mechanics/equipment/item.gd")
const Sling = preload("res://mechanics/equipment/sling.gd")
var _slings: Dictionary[StringName, Sling] = {}
var loadout := Items.new()
var mounts := {}
var visuals := {}
var target := Vector3.ZERO
var blocked := false
var _walker
var _query := PhysicsRayQueryParameters3D.new()



const Arm = preload("res://mechanics/equipment/arm_ik.gd")
# Contact on the anterior side of the UEFN shoulder ball, in rifle axes.
const SHOULDER_CONTACT := Vector3(.022,.012,-.058)
# Stock over the right shoulder, receiver nearly parallel to the back.
var _back_mount := Transform3D(
	Basis(Vector3.BACK,-.55) * Basis(Vector3.RIGHT,-1.57) * Basis(Vector3.BACK,1.53),
	Vector3(.022,-.085,.166)
)
var _butt := Vector3.ZERO
var right: Arm
var left: Arm
var _spine: int
var _hips: int
var _neck: int
var _lumbar: int
var _head_chain := PackedInt32Array()
var _aim_rest: Array[Basis] = []
var _neck_center := Vector3.INF
var _grip_hand := {}
var _support_hand := {}
var _fingers: Array[Dictionary] = []
var _kick := 0.
var _cooldown := 0.
var _trigger := false
var _hands_free := false
signal fired(origin: Vector3, impact: Vector3)

func attach(walker, model) -> void:
	_walker = walker
	model.add_child(self)
	for key in [&"Back",&"Hip"]:
		var point := Marker3D.new()
		point.name = key
		add_child(point)
		mounts[key] = point
	_query.exclude = [walker.get_rid()]
	_query.collision_mask = walker.collision_mask
	process_priority = walker.traveller.process_priority + 1
	set_process(false)

func _add_visual(spec: Item) -> bool:
	if not spec or not spec.model or not mounts.has(spec.mount):
		return false
	var visual := spec.model.instantiate() as Node3D
	if not visual:
		return false
	var grip := visual.get_node_or_null("Grip") as Marker3D
	var muzzle := visual.get_node_or_null("Muzzle") as Marker3D
	var support := visual.get_node_or_null("Support") as Marker3D
	if not grip or not muzzle or not loadout.equip(spec):
		visual.free()
		return false
	add_child(visual)
	var pin := visual.get_node_or_null("Sling") as Marker3D
	if pin and spec.swing_limit > 0.:
		var sling := Sling.new(pin.transform, spec)
		sling.name = str(spec.id) + "Physics"
		add_child(sling)
		_slings[spec.id] = sling
	visuals[spec.id] = [visual,grip.transform,muzzle.transform,support]
	_sync()
	set_process(true)
	return true

func unequip(id: StringName) -> void:
	if not visuals.has(id):
		return
	if _slings.has(id):
		_slings[id].free()
		_slings.erase(id)
	loadout.unequip(id)
	var visual: Node3D = visuals[id][0]
	visuals.erase(id)
	visual.hide()
	visual.queue_free()
	set_process(not visuals.is_empty())

func update(dt: float, can_focus: bool) -> void:
	loadout.advance(dt,can_focus)
	_walker.focus_weight = smoothstep(0.,1.,loadout.aim)

func _process(_dt: float) -> void:
	# The render pose is interpolated after physics. Sample it again so
	# neither the grip nor stored props trail the wrist by one frame.
	if is_visible_in_tree():
		_sync(0., Engine.get_physics_interpolation_fraction())

func _trace(start: Vector3, end: Vector3) -> Vector3:
	_query.from = start
	_query.to = end
	var hit := get_world_3d().direct_space_state.intersect_ray(_query)
	return hit.get("position",end)

func equip(spec: Item) -> bool:
	if not spec or not spec.model: return false
	var item := spec.duplicate() as Item
	if item.id == &"carbine":
		item.draw_time = .85
		item.stow_time = .80
		item.low_pitch = -23.
	else:
		item.low = Vector3(-.126,-.22,-.392)
		item.raised = Vector3(-.116,.116,-.53)
		item.low_pitch = -32.
	if not _add_visual(item): return false
	if item.id == &"carbine":
		_butt = visuals[item.id][0].get_node("Butt").position
	return true

func bind_native(rig: Skeleton3D, space: Transform3D) -> void:
	right = Arm.new(rig,space,rig.find_bone("upperarm_r"),rig.find_bone("lowerarm_r"),rig.find_bone("hand_r"))
	left = Arm.new(rig,space,rig.find_bone("upperarm_l"),rig.find_bone("lowerarm_l"),rig.find_bone("hand_l"))
	_spine = rig.find_bone("spine_03")
	_hips = rig.find_bone("pelvis")
	_neck = rig.find_bone("neck_01")
	_lumbar = rig.find_bone("spine_01")
	_head_chain = PackedInt32Array([_neck,rig.find_bone("neck_02"),rig.find_bone("head")])
	_aim_rest.clear()
	_neck_center = Vector3.INF
	# UEFN bind poses are Z-up. Playback removes the root conversion.
	var upright := Basis(Vector3.RIGHT,PI*.5)*space.basis
	for bone in _head_chain:
		_aim_rest.append((upright*rig.get_bone_global_rest(bone).basis).orthonormalized())
	for side in ["r","l"]:
		var hand := {}
		for digit in ["index","middle","ring","pinky"]:
			for i in 3:
				var bone := rig.find_bone("%s_0%d_%s" % [digit,i+1,side])
				if bone == -1: continue
				var curl: float = [1.03,.39,.16][i]
				if side == "l": curl *= .49
				if digit == "index" and side == "r": curl = [.25,-.63,-.31][i]
				var rest := rig.get_bone_rest(bone).basis.get_rotation_quaternion()
				hand[bone] = [rest,rest*Quaternion(Vector3.BACK,curl)]
				if side == "r":
					var angle: float = [.74,.26,.12][i]
					var spread := -.19 if i == 0 else 0.
					if digit == "index":
						angle = [-.31,.10,.20][i]
						spread = [-.34,.04,.05][i]
					_grip_hand[bone] = [rest,rest*Quaternion(Vector3.UP,spread)*Quaternion(Vector3.BACK,angle)]
				else:
					# The index has further to reach around the slanted palm.
					var angle := curl
					if digit == "index": angle = [.19,.14,-.12][i]
					if digit == "middle": angle = [.55,.30,.10][i]
					if digit in ["ring","pinky"]: angle = [.61,.28,.05][i]
					_support_hand[bone] = [rest,rest*Quaternion(Vector3.BACK,angle)]
		_fingers.append(hand)
	# Oppose the thumb on the near side of the handguard.
	var thumb := rig.find_bone("thumb_01_l")
	var base := rig.get_bone_rest(thumb).basis.get_rotation_quaternion()
	_support_hand[thumb] = [base,Quaternion(Vector3.UP,.23)*base]
	_sync()

func _close(hand: Dictionary, weight: float) -> void:
	for bone in hand:
		var pair: Array = hand[bone]
		right.rig.set_bone_pose_rotation(bone,pair[0].slerp(pair[1],weight))

func _sync(dt := 0., fraction := 1.) -> void:
	if not right: return
	# UEFN spine and pelvis use local X up, Y back and Z right.
	var spine := right.pose(_spine)
	var hip := right.pose(_hips)
	var axes := Basis(Vector3.BACK,Vector3.RIGHT,Vector3.UP)
	mounts[&"Back"].transform = spine * Transform3D(axes,Vector3.ZERO) * _back_mount
	mounts[&"Hip"].transform = hip * Transform3D(axes*Basis(Vector3.RIGHT,-1.47),axes*Vector3(.177,-.022,.016))
	for item in loadout.slots.values():
		var entry: Array = visuals[item.id]
		var socket: Marker3D = mounts[item.mount]
		var sling: Sling = _slings.get(item.id)
		var in_hand: bool = item == loadout.current and loadout.held and not _hands_free
		if sling:
			if dt > 0.:
				sling.advance(global_transform * socket.transform, dt, in_hand)
			var free := 1.
			if item == loadout.current and not _hands_free:
				free -= smoothstep(0., Items.GRAB, loadout.progress)
			socket.transform = sling.pose(socket.transform, fraction, free)
		if in_hand:
			entry[0].transform = right.pose(right.wrist)*entry[1].affine_inverse()
		else:
			entry[0].transform = socket.transform

func carry_native(dt: float) -> void:
	# Leave both hands free for the lip, preserving the selected slot.
	_trigger = false
	_hands_free = true
	_neck_center = Vector3.INF
	_sync(dt)

func trigger() -> void:
	_trigger = loadout.ready and loadout.aiming and _cooldown <= 0.

func _fit(pose: Transform3D, grip: Transform3D, support: Transform3D) -> Transform3D:
	for arm in [right,left]:
		var shoulder: Vector3 = arm.pose(arm.upper).origin
		var span: Vector3 = pose*(grip.origin if arm == right else support.origin)-shoulder
		pose.origin += span.limit_length(arm.reach)-span
	return pose

func _seat_stock(frame: Basis, shoulder: Vector3, support: Vector3) -> Transform3D:
	# Rotate around the shoulder rather than translating the stock when
	# a fast camera turn puts the fore-end outside the support arm's reach.
	var offset := SHOULDER_CONTACT-_butt
	var span := frame*(offset+support)
	var width := left.pose(left.upper).origin-shoulder
	if span.distance_squared_to(width) > left.reach*left.reach:
		var cosine := (span.length_squared()+width.length_squared()-left.reach*left.reach) / (2.*span.length()*width.length())
		var excess := span.angle_to(width)-acos(clampf(cosine,-1.,1.))
		frame = Basis(span.cross(width).normalized(),excess)*frame
	return Transform3D(frame,shoulder+frame*offset)

func _aim(item: Item, shoulder: Vector3, entry: Array) -> Transform3D:
	var camera: Camera3D = _walker.get_viewport().get_camera_3d()
	if camera == null: camera = _walker.traveller.camera
	var eye := camera.global_position
	target = _trace(eye,eye-camera.global_basis.z*120.)
	var local := to_local(target)
	var muzzle: Vector3 = entry[2].origin
	var braced := item.mount == &"Back"
	var offset := SHOULDER_CONTACT-_butt if braced else item.raised+Vector3.BACK*_kick*.4
	var result := Transform3D(Basis.IDENTITY,shoulder+offset)
	# Solve sight convergence around the active pivot.
	for i in 4:
		var axis := local-result.origin-result.basis*Vector3(muzzle.x,muzzle.y,0.)
		var limit := .24 if braced else .72
		var yaw := clampf(atan2(-axis.x,-axis.z),-limit,limit)
		var pitch := clampf(atan2(axis.y,Vector2(axis.x,axis.z).length()),-1.28,1.16)
		result.basis = Basis.from_euler(Vector3(pitch+_kick,yaw,0.))
		result.origin = shoulder+result.basis*offset
		if not braced: result = _fit(result,entry[1],entry[3].transform)
	return result

func _brace(arm: Arm, line: Vector3, weight: float) -> void:
	var clavicle := arm.rig.get_bone_parent(arm.upper)
	var base := arm.pose(clavicle)
	var current := (arm.pose(arm.upper).origin-base.origin).normalized()
	var turn := Quaternion(current,line.normalized())
	arm.orient(clavicle,Basis(turn)*base.basis,weight)

func _steady_aim(dt: float, focus: float, long_gun: bool) -> void:
	# Counter the gait in model space so moving the camera has no filter lag.
	# Rotate below the shoulders before solving the stock and both hands.
	var point := right.pose(_neck).origin
	if not _neck_center.is_finite(): _neck_center = point
	_neck_center = _neck_center.lerp(point,1.-exp(-dt/.20))
	var lower := right.pose(_lumbar)
	var axis := point-lower.origin
	var delta := _neck_center-point
	delta.y = 0.
	delta.z *= .45
	var balance := Quaternion(axis.normalized(),(axis+delta.limit_length(.08)).normalized())
	right.orient(_lumbar,Basis(balance)*lower.basis,focus*.96)

	# Aim along the view, retaining a little of the captured motion. Use
	# absolute bone frames so each child accounts for its parent's correction.
	var pitch := clampf(_walker.traveller.orbit.pitch,-.65,.55)
	var sight := Basis.from_euler(Vector3(pitch,0.,-.10 if long_gun else 0.))
	for i in _head_chain.size():
		right.orient(_head_chain[i],sight*_aim_rest[i],focus*.9)

func _shoulder_weapon(dt: float, draw: float, focus: float, long_gun: bool) -> void:
	if draw <= 0.: return
	# Keep the support shoulder forward.
	var chest := right.pose(_spine).basis
	var facing := atan2(chest.y.x,chest.y.z)
	var stance := lerpf(-.33,-.51,focus) if long_gun else -.09
	var twist := clampf(angle_difference(facing,stance),-.85,.85)*draw
	var elevation := clampf(_walker.traveller.orbit.pitch*.65,-.60,.55)*focus if long_gun else 0.
	right.orient(_spine,Basis(Vector3.RIGHT,elevation)*Basis(Vector3.UP,twist)*chest,1.)
	if focus > 0.: _steady_aim(dt,focus,long_gun)
	if long_gun:
		var frame := Basis(Vector3.RIGHT,elevation)
		_brace(right,frame*Vector3(.91,-.08,.40),draw)
		_brace(left,frame*Vector3(-.69,-.04,-.73),draw)
	elif focus > 0.:
		# Two-handed pistol grip. Remove the running arm swing at the
		# clavicles so the sight line does not drift away from the head.
		_brace(right,Vector3(.98,-.05,-.16),focus)
		_brace(left,Vector3(-.98,-.05,-.16),focus)

func solve_native(dt: float) -> void:
	_hands_free = false
	var shoot := _trigger
	_trigger = false
	_cooldown = maxf(0.,_cooldown-dt)
	_kick *= exp(-22.*dt)
	blocked = false
	var item := loadout.current
	_sync(dt)
	if not item:
		_neck_center = Vector3.INF
		return
	var entry: Array = visuals[item.id]
	var grip: Transform3D = entry[1]
	var support: Transform3D = entry[3].transform
	var p := loadout.progress
	var weight := smoothstep(0.,Items.GRAB,p)
	var draw := smoothstep(Items.GRAB,1.,p)
	var focus: float = _walker.focus_weight*smoothstep(.72,1.,p)
	var long_gun := item.mount == &"Back"
	if focus <= 0.: _neck_center = Vector3.INF
	_shoulder_weapon(dt,draw,focus,long_gun)
	var shoulder := right.pose(right.upper).origin
	var lower := Basis.from_euler(Vector3(deg_to_rad(item.low_pitch),.035 if long_gun else .12,0.))
	var pose := Transform3D(lower,shoulder+item.low)
	if focus > 0.:
		pose = pose.interpolate_with(_aim(item,shoulder,entry),focus)
	if long_gun:
		pose = _seat_stock(pose.basis,shoulder,support.origin)
	else:
		pose = _fit(pose,grip,support)
	var start: Transform3D = mounts[item.mount].transform * grip
	var goal := start.interpolate_with(pose*grip,draw)
	var pole := Vector3(.69,-1.,.34)
	if long_gun:
		# Bring the stock under the arm with the elbow outside the arc.
		var outer := shoulder+Vector3(.252,-.519,.094)
		var front := shoulder+Vector3(.20,-.39,-.35)
		goal.origin = start.origin.bezier_interpolate(outer,front,(pose*grip).origin,draw)
		goal.origin.x += .095*sin(PI*weight)
		pole = Vector3(.98,.25,.5).lerp(Vector3(.56,-.88,.32),draw)
		var clear := sin(PI*draw)
		pole.x += clear*.85
		pole.z += clear*.38
		goal.basis = Basis(Vector3.BACK,.64*clear)*goal.basis
	else:
		var via := shoulder+item.via
		goal.origin = start.origin.bezier_interpolate(via,via,(pose*grip).origin,draw)
		goal.origin.x += .17*sin(PI*weight)
	right.guide(goal,pole,weight)
	var assist := smoothstep(.57,.98,p)
	_close(_grip_hand if long_gun else _fingers[0],weight)
	_close(_support_hand if long_gun else _fingers[1],smoothstep(.82,.99,p) if long_gun else assist)
	if not loadout.held: return
	var gun := right.pose(right.wrist)*grip.affine_inverse()
	entry[0].transform = gun
	# Lift the open palm to meet the incoming fore-end. Following the
	# moving muzzle from the hip would fully extend the elbow mid-draw.
	if long_gun:
		var meet := pose.interpolate_with(gun,smoothstep(.80,.98,p))*support
		meet.origin.y -= .048*sin(assist*PI)
		left.guide(meet,Vector3(-.58,-1.,.28),assist)
	else:
		left.guide(gun*support,Vector3(-.41,-1.,.28),assist)
	if focus < .01: return
	var muzzle: Transform3D = global_transform*gun*entry[2]
	var tip := muzzle.origin
	var aligned := -muzzle.basis.z.normalized().dot((target-tip).normalized())
	blocked = _trace(to_global(shoulder),tip).distance_to(tip) > .005 or aligned < (.99999 if long_gun and _kick < .002 else .997)
	if not blocked:
		blocked = _trace(tip,target).distance_to(target) > .05
	if shoot and loadout.ready and focus > .98 and not blocked:
		_cooldown = .16
		_kick = .065 if long_gun else .105
		fired.emit(tip,_trace(tip,tip-muzzle.basis.z*120.))
