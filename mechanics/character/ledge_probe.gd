extends RefCounted

# A ledge is defined by the surface hit, the support beyond it and clearance
# for a standing capsule. No actor labels or course coordinates are needed.
var obstacle: PhysicsBody3D
var edge: Vector3
var forward: Vector3
var height: float
var landing: float
var depth: float
var kind: String
var _space: PhysicsDirectSpaceState3D
var _ray := PhysicsRayQueryParameters3D.new()
var _volume := PhysicsShapeQueryParameters3D.new()

func _cast(a: Vector3, b: Vector3) -> Dictionary:
	_ray.from = a
	_ray.to = b
	return _space.intersect_ray(_ray)

func _clear(feet: Vector3) -> bool:
	_volume.transform = Transform3D(Basis.IDENTITY,feet+Vector3.UP*(_volume.shape.height*.5+.035))
	return _space.intersect_shape(_volume,1).is_empty()

var _trace := CapsuleShape3D.new()

# SandboxCharacter_CMC.GetTraversalCheckInputs, centimetres converted to metres.
func find(body: CharacterBody3D, capsule: CapsuleShape3D, direction: Vector3, reach: float, air: bool) -> bool:
	_space = body.get_world_3d().direct_space_state
	_ray.exclude = [body.get_rid()]
	_ray.collision_mask = body.collision_mask
	_volume.exclude = _ray.exclude
	_volume.collision_mask = body.collision_mask
	var feet := body.global_position
	_trace.radius = .30
	_trace.height = 1.72 if air else 1.20
	_volume.shape = _trace
	_volume.transform = Transform3D(Basis.IDENTITY,feet+Vector3.UP*.86)
	var motion := direction*reach + Vector3.UP*(.5 if air else 0.)
	_volume.motion = motion
	var span := _space.cast_motion(_volume)
	_volume.motion = Vector3.ZERO
	if span[0] >= 1.: return false
	_volume.transform.origin += motion*span[1]+direction*.002
	var face := _space.get_rest_info(_volume)
	if face.is_empty() or not instance_from_id(face.collider_id).is_in_group(&"traversable"): return false
	if face.normal.dot(direction) >= 0.: return false
	forward = -Vector3(face.normal).slide(Vector3.UP).normalized()
	var contact: Vector3 = face.point
	# LevelBlock_Traversable clamps the contact along the ledge spline.
	# For a box this is a straight segment with half MinLedgeWidth at each end.
	var collider := instance_from_id(face.collider_id) as CollisionObject3D
	obstacle = collider as PhysicsBody3D
	if not obstacle: return false
	var owner_id := collider.shape_find_owner(face.shape)
	var shape := collider.shape_owner_get_shape(owner_id,0) as BoxShape3D
	if shape:
		var frame := collider.global_transform*collider.shape_owner_get_transform(owner_id)
		var local := frame.affine_inverse()*contact
		var axis := (frame.basis.inverse()*forward).abs().max_axis_index()
		if axis == Vector3.AXIS_Y: return false
		var side := 2-axis
		var limit := shape.size[side]*.5-.30
		if limit < 0.: return false
		local[side] = clampf(local[side],-limit,limit)
		local[axis] = -signf((frame.basis.inverse()*forward)[axis])*shape.size[axis]*.5
		contact = frame*local
		forward = -frame.basis[axis].normalized()*signf(local[axis])
	var above := contact + forward*.035
	above.y = feet.y + 2.80
	var hit := _cast(above,above-Vector3.UP*2.85)
	if hit.is_empty() or hit.normal.y < .97 or hit.rid != face.rid: return false
	edge = hit.position - forward*.035
	height = edge.y-feet.y
	if height <= 0.: return false
	_volume.shape = capsule
	var clearance := capsule.radius+.02
	if not _clear(edge-forward*clearance) or not _clear(edge+forward*clearance): return false
	# CHT_TraversalMontages_CMC. A thick platform has no back warp targets.
	var beyond := edge+forward*.60-Vector3.UP*.05
	var back := _cast(beyond,edge-Vector3.UP*.05)
	depth = 0.
	landing = 0.
	kind = "Mantle"
	if back.is_empty() or back.rid != face.rid:
		return _clear(edge+forward*.5)
	var width: float = (back.position-edge).dot(forward)
	if width >= .59: return _clear(edge+forward*.5)
	var far := edge+forward*(width+clearance)
	if not _clear(far): return false
	var support := _cast(far+Vector3.UP*.02,far-Vector3.UP*(height+.50))
	if support.is_empty():
		kind = "Vault"
		depth = width
		landing = -INF
		return true
	landing = support.position.y-edge.y
	if not _clear(far+Vector3.UP*landing): return false
	if landing >= -.10: return true
	if landing > -.50: return false
	kind = "Hurdle"
	depth = width
	return true
