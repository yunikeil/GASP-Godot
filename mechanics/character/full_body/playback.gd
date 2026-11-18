extends RefCounted

const Bank = preload("bank.gd")
const SPINE_SHARE := .5
const DIRECTION_THRESHOLD := 135. * PI / 180.
const ROOT_COMPENSATION_LIMIT := 45. * PI / 180.
# FastFeet+Root_Weight from the UE 5.7 UEFN skeleton. Weight factors
# divide the nominal duration, and only the explicitly listed bones use them.
const ROOT_BLEND_SCALE := 10.
const LEG_BLEND_SCALE := 1.5
const PROFILE_LEGS := [
	&"ik_foot_root",&"ik_foot_l",&"ik_foot_r",
	&"thigh_l",&"calf_l",&"calf_twist_01_l",&"calf_twist_02_l",&"foot_l",&"ball_l",&"thigh_twist_01_l",
	&"thigh_r",&"calf_r",&"calf_twist_01_r",&"calf_twist_02_r",&"foot_r",&"ball_r",&"thigh_twist_01_r",
]

class Sample:
	var key: String
	var transforms: PackedFloat32Array
	var rows: PackedVector3Array
	var end: int
	var frame := 0.
	var cyclic := false
	var rate := 1.
	var age := 0.
	var fade := .15
	var profiled := false
	var advance_on_entry := false
	var yaw := 0.
	var delta := Vector3.ZERO
	var turn := 0.
	var stride: int
	var warp := 0.
	var _warp_angle := 0.
	var _warp_correction := 0.
	var _warp_direction := Vector3.ZERO
	var _warp_turn := 0.

	func _init(bank: Bank, name: String, start: float, blend: float, loop: bool, use_profile := false):
		key = name
		rows = bank.features[name]
		transforms = bank.unpack(name)
		end = bank.count(name)-1
		stride = bank.bones.size()*Bank.CHANNELS
		cyclic = loop
		frame = start
		fade = blend
		profiled = use_profile
		yaw = feature(0).x

	static func blend_scale(bone: StringName) -> float:
		if bone == &"root":
			return ROOT_BLEND_SCALE
		return LEG_BLEND_SCALE if bone in PROFILE_LEGS else 1.

	static func bone_duration(duration: float, bone: StringName) -> float:
		return duration/blend_scale(bone)

	static func bone_weight(elapsed: float, duration: float, bone: StringName) -> float:
		return 1. if duration <= 0. else smoothstep(0.,bone_duration(duration,bone),elapsed)

	func weight_at(elapsed: float, bone: StringName = &"") -> float:
		if fade <= 0.:
			return 1.
		return bone_weight(elapsed,fade,bone) if profiled else smoothstep(0.,fade,elapsed)

	func feature(index: int) -> Vector3:
		var j := int(frame)*Bank.WIDTH+index
		return rows[j].lerp(rows[mini(j+Bank.WIDTH,end*Bank.WIDTH+index)],frame-int(frame))

	func point(offset: int) -> Vector3:
		return Vector3(transforms[offset],transforms[offset+1],transforms[offset+2])

	func rotation(offset: int) -> Quaternion:
		return Quaternion(transforms[offset+3],transforms[offset+4],transforms[offset+5],transforms[offset+6]).normalized()

	func origin() -> Vector3:
		return point(stride*int(frame)).lerp(point(stride*mini(end,int(frame)+1)),frame-int(frame))

	func advance(dt: float, position: float) -> void:
		var previous := origin()
		var next := frame+dt*rate*Bank.FPS if position < 0. else position
		if age == 0. and position < 0. and not advance_on_entry:
			next = frame
		var cycles := floori(next/end) if cyclic else 0
		frame = clampf(next-cycles*end,0.,end)
		var offset := origin()-previous+(point(end*stride)-point(0))*cycles
		delta = offset.rotated(Vector3.UP,PI-yaw).slide(Vector3.UP)
		var angle := feature(0).x
		turn = angle-yaw+(rows[end*Bank.WIDTH].x-rows[0].x)*cycles
		yaw = angle
		age += dt

	static func motion_angle(root_velocity: Vector3, locomotion: Vector3) -> float:
		root_velocity = root_velocity.slide(Vector3.UP)
		locomotion = locomotion.slide(Vector3.UP)
		if root_velocity.length_squared() < .01 or locomotion.length_squared() < .01:
			return 0.
		var angle := root_velocity.signed_angle_to(locomotion,Vector3.UP)
		return wrapf(angle+PI,-PI,PI) if absf(angle)>DIRECTION_THRESHOLD else angle

	func orient(dt: float, locomotion: Vector3) -> void:
		var alpha := clampf(feature(12).y,0.,1.)
		if alpha <= .0001:
			warp = 0.
			_warp_angle = 0.
			_warp_correction = 0.
			_warp_direction = Vector3.ZERO
			return
		var velocity := delta/maxf(.00001,dt)
		if age <= dt and not advance_on_entry:
			# A held first frame has no measured displacement yet.
			velocity = feature(15).slide(Vector3.UP)*rate
		var direction := velocity.normalized() if velocity.length_squared() >= .01 else Vector3.ZERO
		var target := 0.
		if direction != Vector3.ZERO and locomotion.length_squared() >= .01:
			target = motion_angle(velocity,locomotion)
			if direction.rotated(Vector3.UP,target).dot(locomotion)<0.:
				direction = -direction
			if _warp_direction != Vector3.ZERO:
				var previous := _warp_direction.rotated(Vector3.UP,-_warp_turn)
				var correction := direction.signed_angle_to(previous,Vector3.UP)
				if absf(correction) < ROOT_COMPENSATION_LIMIT:
					_warp_correction += correction
				var payback := _warp_correction*minf(1.,45.*dt)
				_warp_angle = wrapf(_warp_angle+payback,-PI,PI)
				_warp_correction -= payback
			delta = delta.rotated(Vector3.UP,target)
		else:
			direction = Vector3.ZERO
			_warp_correction = 0.
		if age <= dt:
			_warp_angle = target
		else:
			_warp_angle = lerpf(_warp_angle,target,minf(1.,8.*dt))
		_warp_direction = direction
		_warp_turn = turn
		_warp_angle *= alpha
		warp = _warp_angle

var bank: Bank
var rig: Skeleton3D
var slots := PackedInt32Array()
var layers: Array[Sample] = []
var current: Sample
var displacement := Vector3.ZERO
var rotation_delta := 0.
var pose := PackedVector3Array()
var _pelvis: int
var _spines := PackedInt32Array()
var _ik_root: int
var _ik_feet := PackedInt32Array()
var _root_children := PackedByteArray()
var _root_reference: Transform3D
var _root_reference_rotation: Quaternion
var _profile_scales := PackedFloat32Array()

func _init(data: Bank, skeleton: Skeleton3D):
	bank = data
	rig = skeleton
	for bone in bank.bones:
		var slot := rig.find_bone(bone)
		assert(slot >= 0)
		slots.append(slot)
		_profile_scales.append(Sample.blend_scale(bone))
	_root_reference = rig.get_bone_rest(slots[0])
	_root_reference_rotation = _root_reference.basis.get_rotation_quaternion()
	for slot in slots:
		_root_children.append(int(rig.get_bone_parent(slot)==slots[0]))
	_pelvis = bank.bones.find("pelvis")
	_ik_root = bank.bones.find("ik_foot_root")
	for name in ["spine_01","spine_02","spine_03","spine_04","spine_05"]:
		var index := bank.bones.find(name)
		if index >= 0: _spines.append(index)
	for name in ["ik_foot_l","ik_foot_r"]:
		var index := bank.bones.find(name)
		if index >= 0: _ik_feet.append(index)
	pose.resize(Bank.WIDTH)

func play(key: String, frame: float, fade: float, cyclic := false, profiled := false, source: Bank = null) -> void:
	current = Sample.new(source if source else bank,key,frame,fade,cyclic,profiled)
	layers.append(current)
	if layers.size()>4:
		layers.pop_front()

# Continue outgoing clips during a blend. Never read a render-interpolated
# transform as simulation input. Only the root is split from the recorded pose.
func evaluate(dt: float, position := -1., locomotion := Vector3.ZERO) -> void:
	locomotion = locomotion.slide(Vector3.UP)
	for i in range(layers.size()-1,0,-1):
		if layers[i].age+dt >= layers[i].fade:
			layers = layers.slice(i)
			break
	for sample in layers:
		sample.advance(dt, position if sample == current else -1.)
		sample.orient(dt,locomotion)
		var first := sample == layers[0]
		var weight := 1. if first else sample.weight_at(sample.age)
		var root_weight := 1. if first else sample.weight_at(sample.age,&"root")
		var feet_weight := 1. if first else sample.weight_at(sample.age,&"foot_l")
		displacement = displacement.lerp(sample.delta,root_weight)
		rotation_delta = lerpf(rotation_delta,sample.turn,root_weight)
		for j in Bank.WIDTH:
			var features := sample.feature(j)
			if j == 11:
				# Skeleton curve metadata links contact_l/r to foot_l/r.
				pose[j] = Vector3(lerpf(pose[j].x,features.x,feet_weight),
						lerpf(pose[j].y,features.y,feet_weight),lerpf(pose[j].z,features.z,weight))
			else:
				var feature_weight := root_weight if j >= 12 and j <= 14 else weight
				if j == 6 or j == 8: feature_weight = feet_weight
				pose[j] = pose[j].lerp(features,feature_weight)
		var a := int(sample.frame)*sample.stride
		var b := mini(int(sample.frame)+1,sample.end)*sample.stride
		var t := sample.frame-int(sample.frame)
		var root := Quaternion.IDENTITY
		var child_to_rest := Quaternion.IDENTITY
		var child_shift := _root_reference_rotation.inverse()*(-_root_reference.origin)
		var spine_parent := Quaternion.IDENTITY
		var ik_parent := Quaternion.IDENTITY
		var warp_torso := sample.warp*SPINE_SHARE
		var warp_feet := sample.warp*(1.-SPINE_SHARE)
		var warp_spine := -warp_torso/maxi(_spines.size(),1)
		for j in slots.size():
			var index := slots[j]
			var p := sample.point(a).lerp(sample.point(b),t)
			var q := sample.rotation(a).slerp(sample.rotation(b),t)
			if j == 0:
				root = Quaternion(Vector3.UP,warp_torso-sample.yaw)*q
				child_to_rest = _root_reference_rotation.inverse()*root
				p = _root_reference.origin
				q = _root_reference_rotation
			elif absf(sample.warp) > .0001:
				# Component-space yaw converted to the sample's local bone axes.
				# Accumulate the unblended chain so every layer gets its own warp.
				if j == _pelvis:
					spine_parent = root*q
				elif j in _spines:
					q = Quaternion(spine_parent.inverse()*Vector3.UP,warp_spine)*q
					spine_parent *= q
				elif j == _ik_root:
					q = Quaternion(root.inverse()*Vector3.UP,warp_feet)*q
					ik_parent = root*q
				elif j in _ik_feet:
					# Keep the sole orientation after its parent turns the target.
					q = Quaternion(ik_parent.inverse()*Vector3.UP,-warp_feet)*q
			if _root_children[j]:
				# ResetRoot preserves direct children in component space. Bake
				# the change into each local child before mixing the samples.
				p = child_to_rest*p+child_shift
				q = child_to_rest*q
			var bone_weight := weight
			if sample.profiled:
				match _profile_scales[j]:
					ROOT_BLEND_SCALE: bone_weight = root_weight
					LEG_BLEND_SCALE: bone_weight = feet_weight
			if bone_weight < 1.:
				p = rig.get_bone_pose_position(index).lerp(p,bone_weight)
				var previous := rig.get_bone_pose_rotation(index)
				if sample.profiled:
					if previous.dot(q) < 0.: q = -q
					q = (previous*(1.-bone_weight)+q*bone_weight).normalized()
				else:
					q = previous.slerp(q,bone_weight)
			rig.set_bone_pose_position(index,p)
			rig.set_bone_pose_rotation(index,q)
			a += Bank.CHANNELS
			b += Bank.CHANNELS
	# Pose Search uses the pose before ground placement, in root-aligned
	# game axes. Read the actual mixed chain, including the IK target warp.
	if _ik_feet.size() == 2:
		pose[5] = _game_point(_ik_feet[0])
		pose[7] = _game_point(_ik_feet[1])
	if _pelvis >= 0:
		pose[9] = _game_point(_pelvis)

func _game_point(bone: int) -> Vector3:
	var point := rig.get_bone_global_pose(slots[bone]).origin
	return Vector3(-point.x,point.y,-point.z)
