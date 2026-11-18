extends RefCounted

# Additive component-space look on top of the current sampled pose. The
# pelvis and the movement/IK chains are deliberately outside this chain.
const BONES := [&"spine_01", &"spine_02", &"spine_03", &"spine_04", &"spine_05",
		&"neck_01", &"neck_02", &"head"]
const WEIGHTS := [.08,.14,.21,.27,.30, .30,.32,.38]
const CHEST_LIMIT := deg_to_rad(41.)
const NECK_LIMIT := deg_to_rad(58.)

var _rig: Skeleton3D
var _chain := PackedInt32Array()
var _chest := Vector2.ZERO
var _neck := Vector2.ZERO
var _side := 0.

func _init(rig: Skeleton3D) -> void:
	_rig = rig
	for name in BONES:
		var id := rig.find_bone(name)
		if id < 0:
			_chain.clear()
			return
		_chain.append(id)

func reset() -> void:
	_chest = Vector2.ZERO
	_neck = Vector2.ZERO
	_side = 0.

func _follow(current: Vector2, target: Vector2, response: float, limit: float, dt: float) -> Vector2:
	var step := (target-current) * (1.-exp(-response*dt))
	return current + step.limit_length(limit*dt)

func apply(dt: float, airborne: bool, heading: float, view: Vector2) -> void:
	if _chain.is_empty():
		return
	if not airborne and _chest.length_squared() + _neck.length_squared() < .000001:
		reset()
		return
	var inverse := _rig.global_basis.orthonormalized().transposed()
	var up := inverse * Vector3.UP
	var right := inverse * Vector3.RIGHT.rotated(Vector3.UP,heading)
	var torso := Vector2.ZERO
	var neck := Vector2.ZERO
	if airborne and view.is_finite():
		var angle := angle_difference(heading,view.x)
		# Keep the chosen shoulder across the +/-PI seam. Switching to
		# the other side requires bringing the view back out of that sector.
		if absf(angle) < 2.45 or _side == 0.:
			_side = signf(angle)
		else:
			angle = _side * absf(angle)
		var turn := clampf(angle,-CHEST_LIMIT-NECK_LIMIT,CHEST_LIMIT+NECK_LIMIT)
		# The chase camera normally looks slightly down at the runner.
		# Keep the sampled head pose in that range.
		var pitch := clampf(view.y-clampf(view.y,-.22,.04),-.64,.52)
		torso = Vector2(turn * CHEST_LIMIT / (CHEST_LIMIT + NECK_LIMIT),pitch * .24)
		neck = Vector2(turn,pitch) - torso
	else:
		_side = 0.
	_chest = _follow(_chest,torso,10. if airborne else 16.,4.,dt)
	_neck = _follow(_neck,neck,18.,7.,dt)
	# Twist around the inclined spine so the forward bend in a jump does
	# not swing sideways. The neck progressively levels the gaze again.
	var axis := (_rig.get_bone_global_pose(_chain[5]).origin - _rig.get_bone_global_pose(_chain[0]).origin).normalized()
	var spine_up := up.lerp(axis,.78).normalized()
	var total := Vector2.ZERO
	var previous := Quaternion.IDENTITY
	var level := 0.
	for i in _chain.size():
		var bone := _chain[i]
		total += (_chest if i < 5 else _neck) * WEIGHTS[i]
		if i >= 5:
			level += WEIGHTS[i]
		var twist := spine_up.lerp(up,level).normalized()
		var offset := Quaternion(twist,total.x) * Quaternion(right,total.y)
		# The parent has already rotated. Apply only the remaining delta
		# in that parent's current coordinate frame.
		var parent := _rig.get_bone_global_pose(_rig.get_bone_parent(bone)).basis.get_rotation_quaternion()
		var local := parent.inverse() * offset * previous.inverse() * parent
		_rig.set_bone_pose_rotation(bone,(local * _rig.get_bone_pose_rotation(bone)).normalized())
		previous = offset
