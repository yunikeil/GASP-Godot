extends RefCounted

# A pair of local poses per visible actor. Keep simulation, foot probes and
# IK on the physics tick, then render the body and camera at the same time.
class Sample:
	var rig_id := 0
	var actor := Vector3.ZERO
	var model := Transform3D.IDENTITY
	var camera := Transform3D.IDENTITY
	var radius := 0.0
	var shoulder := 0.0
	var bones: Array[Transform3D] = []

	func read(rig: Skeleton3D, origin: Vector3, pose: Transform3D, view: Transform3D, arm: float) -> void:
		rig_id = rig.get_instance_id()
		actor = origin
		model = pose
		camera = view
		radius = arm
		shoulder = (view.origin - origin).dot(view.basis.x) if arm > 0. else 0.
		if bones.size() != rig.get_bone_count():
			bones.resize(rig.get_bone_count())
		for i in bones.size():
			bones[i] = rig.get_bone_pose(i)

var previous := Sample.new()
var current := Sample.new()

func reset() -> void:
	current.rig_id = 0
	previous.rig_id = 0

func capture(rig: Skeleton3D, origin: Vector3, pose: Transform3D, view: Transform3D, arm: float) -> void:
	var swap := previous
	previous = current
	current = swap
	current.read(rig, origin, pose, view, arm)
	if previous.rig_id != current.rig_id or previous.actor.distance_squared_to(origin) > 1.0:
		previous.read(rig, origin, pose, view, arm)

func interpolate(model: Node3D, rig: Skeleton3D, camera: Camera3D, fraction: float, aim: Basis) -> void:
	if current.rig_id != rig.get_instance_id():
		return
	model.global_transform = previous.model.interpolate_with(current.model, fraction)
	if camera:
		camera.global_transform = _view(fraction, aim)
	for i in current.bones.size():
		var a := previous.bones[i]
		var b := current.bones[i]
		if a != b:
			rig.set_bone_pose(i, a.interpolate_with(b, fraction))

func _view(t: float, aim: Basis) -> Transform3D:
	# Rotate the shoulder and boom together. Interpolating a world-space
	# shoulder separately makes the subject slide under the cursor on turns.
	var old := previous.camera.basis
	var new := current.camera.basis
	var a := previous.camera.origin - old.z * previous.radius - old.x * previous.shoulder
	var b := current.camera.origin - new.z * current.radius - new.x * current.shoulder
	if current.radius < previous.radius - .10:
		t = 1.
	var radius := minf(current.radius, lerpf(previous.radius, current.radius, t))
	var side := lerpf(previous.shoulder, current.shoulder, t)
	# A fast mouse turn can skip the old orientation. The character and its
	# pivot still need to move at the same time within this physics step.
	var frame := new if old.z.dot(new.z) < .95 else old.slerp(new, t)
	# Respond between physics ticks within the clearance of the swept
	# camera sphere. Bigger turns must wait for the next collision check.
	var delta := (aim.z - frame.z) * radius + (aim.x - frame.x) * side
	var travel := delta.length()
	frame = aim if travel <= .08 else Basis.looking_at(-frame.slerp(aim, .08 / travel).z, Vector3.UP)
	return Transform3D(frame, a.lerp(b, t) + frame.z * radius + frame.x * side)
