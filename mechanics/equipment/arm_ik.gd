extends RefCounted

# Targets and the elbow pole are in the same space as the supplied skeleton frame.
var rig: Skeleton3D
var frame: Transform3D
var upper: int
var lower: int
var wrist: int
var _a: float
var _b: float
var reach: float

func _init(skeleton: Skeleton3D, space: Transform3D, arm: int, forearm: int, hand: int) -> void:
	rig = skeleton
	frame = space
	upper = arm
	lower = forearm
	wrist = hand
	_a = rig.get_bone_rest(lower).origin.length()
	_b = rig.get_bone_rest(wrist).origin.length()
	reach = _a + _b - .003

func pose(bone: int) -> Transform3D:
	return frame * rig.get_bone_global_pose(bone)

func orient(bone: int, orientation: Basis, weight: float) -> void:
	var parent := pose(rig.get_bone_parent(bone)).basis
	var local := (parent.inverse()*orientation).orthonormalized().get_rotation_quaternion()
	rig.set_bone_pose_rotation(bone,rig.get_bone_pose_rotation(bone).slerp(local,weight))

func guide(goal: Transform3D, pole: Vector3, weight: float) -> void:
	if weight <= 0.: return
	var shoulder := pose(upper)
	var start := pose(wrist)
	var span := start.origin.lerp(goal.origin,weight) - shoulder.origin
	if span.length_squared() < .000001: return
	var axis := span.normalized()
	var distance := clampf(span.length(),absf(_a-_b)+.001,reach)
	var along := (_a*_a-_b*_b+distance*distance)/(2.*distance)
	var elbow := pose(lower)
	var bend := (elbow.origin-shoulder.origin).normalized().lerp(pole,weight).slide(axis)
	if bend.length_squared() < .00001: bend = axis.cross(Vector3.RIGHT if absf(axis.x)<.8 else Vector3.UP)
	var joint := axis*along + bend.normalized()*sqrt(maxf(0.,_a*_a-along*along))
	var swing := Quaternion((elbow.origin-shoulder.origin).normalized(),joint.normalized())
	orient(upper,Basis(swing)*shoulder.basis,1.)
	var forearm := pose(lower)
	var direction := (axis*distance-joint).normalized()
	swing = Quaternion((pose(wrist).origin-forearm.origin).normalized(),direction)
	var free := Basis(swing)*forearm.basis
	# Pronation is a rotation of the forearm about its long axis.
	# Align the neutral wrist frame to the grip before solving wrist flexion.
	var neutral := goal.basis * rig.get_bone_rest(wrist).basis.inverse()
	var shaft := (neutral*rig.get_bone_rest(wrist).origin).normalized()
	var aligned := Basis(Quaternion(shaft,direction))*neutral
	orient(lower,free.orthonormalized().slerp(aligned.orthonormalized(),weight),1.)
	orient(wrist,goal.basis,weight)
