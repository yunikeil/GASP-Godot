extends Resource

# A mesh-space additive layer. Translations are offsets in local parent
# space. Each rotation is a delta in skeleton space, including IK targets.
@export var bones: PackedStringArray
@export var left: Array[Transform3D]
@export var right: Array[Transform3D]
@export var transition_speed := 1.5

class Driver:
	var profile: Resource
	var left_pos := PackedVector3Array()
	var right_pos := PackedVector3Array()
	var rig: Skeleton3D
	var weights := Vector3(0., 1., 0.)
	var slots := PackedInt32Array()
	var parents := PackedInt32Array()
	var active := PackedInt32Array()
	var component: Array[Quaternion] = []
	var delta: Array[Quaternion] = []
	var left_rot: Array[Quaternion] = []
	var right_rot: Array[Quaternion] = []

	func _init(source: Resource, skeleton: Skeleton3D):
		profile = source
		rig = skeleton
		if profile.left.size() != profile.bones.size() or profile.right.size() != profile.bones.size():
			return
		for i in profile.bones.size():
			var joint := rig.find_bone(profile.bones[i])
			if joint < 0:
				slots.clear()
				return
			slots.append(joint)
			var parent := rig.get_bone_parent(joint)
			var local_parent := slots.find(parent) if parent >= 0 else -1
			parents.append(local_parent)
			if parent >= 0 and local_parent < 0:
				slots.clear()
				return
			component.append(Quaternion.IDENTITY)
			delta.append(Quaternion.IDENTITY)
			left_pos.append(profile.left[i].origin)
			right_pos.append(profile.right[i].origin)
			left_rot.append(profile.left[i].basis.get_rotation_quaternion())
			right_rot.append(profile.right[i].basis.get_rotation_quaternion())
			if _affected(profile.left,i,local_parent) or _affected(profile.right,i,local_parent):
				active.append(i)

	func _affected(side: Array[Transform3D], i: int, parent: int) -> bool:
		var frame := side[parent].basis if parent >= 0 else Basis.IDENTITY
		return not side[i].basis.is_equal_approx(frame) or side[i].origin.length_squared() > 0.0000000001

	func reset() -> void:
		weights = Vector3(0., 1., 0.)

	func update(dt: float, amount: float) -> void:
		if slots.is_empty():
			return
		amount = clampf(amount,-1.,1.)
		var goal := Vector3(maxf(-amount,0.),1.-absf(amount),maxf(amount,0.))
		# The CMC blend space limits the change of each weight independently.
		for axis in 3:
			weights[axis] = move_toward(weights[axis],goal[axis],dt*profile.transition_speed)
		weights /= weights.x + weights.y + weights.z
		if weights.y >= .99999:
			return
		# Preserve the input component rotations until the whole layer has
		# been evaluated. Child bones inherit their parent's change once.
		for i in slots.size():
			var parent := parents[i]
			var q := rig.get_bone_pose_rotation(slots[i])
			component[i] = component[parent]*q if parent >= 0 else q
			delta[i] = (left_rot[i]*weights.x + Quaternion.IDENTITY*weights.y + right_rot[i]*weights.z).normalized()
		for i in active:
			var joint := slots[i]
			var parent := parents[i]
			var q := delta[i]*component[i]
			if parent >= 0:
				q = (delta[parent]*component[parent]).inverse()*q
			rig.set_bone_pose_rotation(joint,q.normalized())
			var offset := left_pos[i]*weights.x + right_pos[i]*weights.z
			rig.set_bone_pose_position(joint,rig.get_bone_pose_position(joint)+offset)
