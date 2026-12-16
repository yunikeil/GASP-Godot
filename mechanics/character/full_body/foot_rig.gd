extends RefCounted

# CMC FootPlacement and LegIK settings, converted from centimetres.
const PLANT_CONTACT := .99
const PLANT_HEIGHT := .10
const UNPLANT_RADIUS := .20
const RELEASE_STIFFNESS := 100.
const SEPARATION_STIFFNESS := 4600.
const REPLANT_RATIO := .20
const STOP_UNPLANT_RADIUS := .40
const STOP_REPLANT_RATIO := .75
const UNPLANT_ANGLE := PI / 3.
const MAX_EXTENSION_RATIO := .50
const MIN_EXTENSION_RATIO := .20
const PELVIS_REBALANCE_WEIGHT := .30
const PELVIS_HORIZONTAL_LIMIT := .10
const HEEL_LIFT_RATIO := .50
const SOFT_IK_LENGTH := .99
const SHOE_CLEARANCE_TRAVEL := .26
const SHOE_CLEARANCE_RESERVE := .02
const SHOE_CLEARANCE_MARGIN := .031
const CLEARANCE_SUPPORT_MIN := .38
const CLEARANCE_SWING_MAX := .64

class Spring:
	var value := Vector3.ZERO
	var velocity := Vector3.ZERO

	func reset(target := Vector3.ZERO) -> void:
		value = target
		velocity = Vector3.ZERO

	func advance(target: Vector3, stiffness: float, dt: float) -> void:
		var frequency := sqrt(stiffness)
		var decay := exp(-frequency * dt)
		var displacement := value - target
		var trend := velocity + frequency * displacement
		value = target + (displacement + trend * dt) * decay
		velocity = (velocity - frequency * trend * dt) * decay

class Leg:
	var thigh: int
	var calf: int
	var ankle: int
	var ball: int
	var ik_foot: int
	var wants_plant := false
	var planted := false
	var valid := false
	var weight := 0.
	var alignment := 0.
	var release_retention := 0.
	var fully_unaligned := true
	var can_reach := false
	var input := Transform3D.IDENTITY
	var unaligned := Transform3D.IDENTITY
	var aligned := Transform3D.IDENTITY
	var goal := Transform3D.IDENTITY
	var foot_to_ball := Vector3.ZERO
	var ball_height := 0.
	var plane := Plane(Vector3.UP, 0.)
	var surface := Plane(Vector3.UP, 0.)
	var on_surface := false
	var sole_ankle := PackedVector3Array()
	var sole_toe := PackedVector3Array()
	var sole_toe_weights := PackedFloat32Array()
	var source_height := 0.
	var authored_extension := 0.
	var previous_ball := Vector3.INF
	var twist := 0.
	var offset := Spring.new()
	var swing_offset := Spring.new()
	var toe_clearance := 0.
	var separation := Spring.new()
	var previous_separation_goal := Vector3.INF
	var floor_height := Spring.new()
	var floor_normal := Spring.new()

	func _init(rig: Skeleton3D, side: String):
		thigh = rig.find_bone("thigh_" + side)
		calf = rig.find_bone("calf_" + side)
		ankle = rig.find_bone("foot_" + side)
		ball = rig.find_bone("ball_" + side)
		# UEFN bind poses are Z-up before playback converts the root.
		ball_height = absf(rig.get_bone_global_rest(ball).origin.z - rig.get_bone_global_rest(rig.find_bone("root")).origin.z)
		ik_foot = rig.find_bone("ik_foot_" + side)

	func reset() -> void:
		wants_plant = false
		planted = false
		valid = false
		weight = 0.
		alignment = 0.
		release_retention = 0.
		fully_unaligned = true
		can_reach = false
		previous_ball = Vector3.INF
		twist = 0.
		offset.reset()
		swing_offset.reset()
		toe_clearance = 0.
		separation.reset()
		previous_separation_goal = Vector3.INF

var rig: Skeleton3D
var legs: Array[Leg]
var pelvis: int
var lift := 0.
# Enable only for poses that need model-specific swing clearance.
var avoid_shoe_overlap := false
var landing_transfer := false
# Optional floor constraint for the skinned heel and toe during contact.
var ground_contact_soles := false
# Radii of the capsules around each boot and the lower leg, in metres.
var shoe_radius := 0.076
var shin_radius := .046
var _root: int
var _ik_root: int
var _pelvis_offset := Spring.new()
var _height_center := NAN
var _query := PhysicsRayQueryParameters3D.new()
var _floor_normal_limit: float
var _last := Vector3.INF
var _soles_calibrated := false

func _init(skeleton: Skeleton3D, body: CharacterBody3D):
	rig = skeleton
	pelvis = rig.find_bone("pelvis")
	_root = rig.find_bone("root")
	_ik_root = rig.find_bone("ik_foot_root")
	legs = [Leg.new(rig, "l"), Leg.new(rig, "r")]
	_query.exclude = [body.get_rid()]
	_query.collision_mask = body.collision_mask
	_floor_normal_limit = cos(body.floor_max_angle)

# Cache vertices driven by the ankle and toe joints in the two skin-bind
# spaces. Keep their two weights so toe-off bends the sampled sole too.
func _calibrate_soles() -> void:
	_soles_calibrated = true
	for node in rig.find_children("*", "MeshInstance3D", true, false):
		var model := node as MeshInstance3D
		var skin := model.skin
		if not skin or not model.mesh or model.get_node_or_null(model.skeleton) != rig:
			continue
		var joints := PackedInt32Array()
		joints.resize(skin.get_bind_count())
		for i in joints.size():
			var name := skin.get_bind_name(i)
			joints[i] = skin.get_bind_bone(i) if name == &"" else rig.find_bone(name)
		for surface in model.mesh.get_surface_count():
			var data := model.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
			if vertices.is_empty() or data[Mesh.ARRAY_BONES] == null or data[Mesh.ARRAY_WEIGHTS] == null:
				continue
			var binds: PackedInt32Array = data[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
			var stride := binds.size() / vertices.size()
			for leg in legs:
				for v in vertices.size():
					var heel := Vector3.ZERO
					var toe := Vector3.ZERO
					var toe_weight := 0.
					var weight := 0.
					for slot in range(v * stride, (v + 1) * stride):
						var influence := weights[slot]
						if influence <= 0.:
							continue
						var bind := binds[slot]
						var joint := joints[bind]
						if joint != leg.ankle and joint != leg.ball:
							break
						var point := (skin.get_bind_pose(bind) * vertices[v]) * influence
						if joint == leg.ball:
							toe += point
							toe_weight += influence
						else:
							heel += point
						weight += influence
					if is_equal_approx(weight, 1.):
						leg.sole_ankle.append(heel)
						leg.sole_toe.append(toe)
						leg.sole_toe_weights.append(toe_weight)

func _sole_lift(leg: Leg, ankle: Transform3D) -> float:
	if not leg.on_surface or leg.sole_ankle.is_empty():
		return 0.
	var toe := ankle * rig.get_bone_pose(leg.ball)
	var normal := leg.surface.normal
	var heel_up := ankle.basis.transposed() * normal
	var toe_up := toe.basis.transposed() * normal
	var ankle_height := leg.surface.distance_to(ankle.origin)
	var toe_offset := normal.dot(toe.origin - ankle.origin)
	var clearance := 0.
	for i in leg.sole_ankle.size():
		var height := (ankle_height + heel_up.dot(leg.sole_ankle[i])
				+ toe_up.dot(leg.sole_toe[i]) + toe_offset * leg.sole_toe_weights[i])
		clearance = minf(clearance, height)
	return -clearance / normal.y

func _world(bone: int) -> Transform3D:
	return rig.global_transform * rig.get_bone_global_pose(bone)

func plants() -> PackedVector3Array:
	var anchors := PackedVector3Array()
	for leg in legs:
		anchors.append(leg.aligned.origin if leg.planted else Vector3.INF)
	return anchors

func _height(plane: Plane, point: Vector3) -> float:
	return point.y - plane.distance_to(point) / maxf(.001, plane.normal.y)

func _floor(leg: Leg, point: Vector3, base: Vector3, dt: float) -> void:
	_query.from = point + Vector3.UP * .75
	_query.to = point - Vector3.UP
	var hit := rig.get_world_3d().direct_space_state.intersect_ray(_query)
	var floor_point := Vector3(point.x, base.y, point.z)
	var normal := Vector3.UP
	leg.on_surface = not hit.is_empty() and hit.normal.y >= _floor_normal_limit
	if leg.on_surface:
		floor_point = hit.position
		normal = hit.normal
		leg.surface = Plane(normal, floor_point)
	var height := Vector3.UP * floor_point.y
	if leg.valid:
		leg.floor_height.value.y = _height(leg.plane, point)
		leg.floor_height.advance(height, 1000., dt)
		leg.floor_normal.advance(normal, 450., dt)
		# Limit penetration into the traced floor while the plane catches up.
		floor_point.y = maxf(leg.floor_height.value.y, floor_point.y - .20)
		normal = leg.floor_normal.value.normalized()
	else:
		leg.floor_height.reset(height)
		leg.floor_normal.reset(normal)
	leg.plane = Plane(normal, floor_point)

func _place(leg: Leg, contact: float, strength: float, base: Vector3,
		source: Plane, root_basis: Basis, dt: float, stopping: bool) -> void:
	var ankle := _world(leg.ankle)
	leg.foot_to_ball = ankle.affine_inverse() * _world(leg.ball).origin
	leg.input = _world(leg.ik_foot) if leg.ik_foot >= 0 else ankle
	leg.authored_extension = _world(leg.thigh).origin.distance_to(leg.input.origin)
	var input_ball := leg.input * leg.foot_to_ball
	var ankle_height := leg.input.origin.y - _height(source, leg.input.origin)
	var ball_height := input_ball.y - _height(source, input_ball)
	leg.source_height = minf(ankle_height, ball_height)
	# CMC maps contact to a manual speed of (1 - contact) * 100,
	# then uses thresholds 1 and 100 for planting and heel alignment.
	leg.alignment = clampf(contact / PLANT_CONTACT, 0., 1.)
	var retention := .96 * pow(leg.alignment, 1.5)
	leg.release_retention = maxf(retention, lerpf(leg.release_retention, retention, 1. - exp(-dt / .045)))
	var radius := STOP_UNPLANT_RADIUS if stopping else UNPLANT_RADIUS
	var replant := STOP_REPLANT_RATIO if stopping else REPLANT_RATIO
	var wanted := leg.wants_plant
	var previous := leg.aligned
	leg.wants_plant = strength > 0. and contact > PLANT_CONTACT and leg.source_height < PLANT_HEIGHT
	var gap := (previous.origin - leg.input.origin).slide(Vector3.UP).length()
	if not leg.wants_plant:
		leg.planted = false
	elif leg.planted:
		leg.planted = gap <= radius and leg.twist <= UNPLANT_ANGLE
	elif not wanted:
		# A fresh contact may already be out of reach during a pivot.
		leg.planted = not leg.valid or gap <= radius
	else:
		leg.planted = gap <= radius * replant and leg.twist <= UNPLANT_ANGLE * REPLANT_RATIO

	# During the landing blend the input ankle can be far from the
	# support we just solved. Measure reach to the ball from the hip
	# instead of rejecting a valid plant on the animated ankle gap.
	if landing_transfer and leg.previous_ball.is_finite() and strength > 0.:
		var low := leg.plane.distance_to(leg.previous_ball) < .08
		var loaded := contact >= (.55 if leg.planted else .85)
		if low and loaded and leg.source_height < PLANT_HEIGHT:
			var hip := _world(leg.thigh).origin
			var knee := _world(leg.calf).origin
			var chain := hip.distance_to(knee) + knee.distance_to(ankle.origin)
			var target := leg.previous_ball - leg.input.basis * leg.foot_to_ball
			leg.planted = hip.distance_to(target) <= chain + leg.foot_to_ball.length() * HEEL_LIFT_RATIO
	if leg.planted:
		# A planted ball is fixed in world space. Keep the incoming foot
		# orientation and store the release offset in root space.
		var anchor := leg.unaligned * leg.foot_to_ball if leg.valid else input_ball
		if landing_transfer and leg.previous_ball.is_finite():
			anchor = leg.previous_ball
		leg.offset.reset(root_basis.transposed() * (anchor - input_ball).slide(Vector3.UP))
		leg.swing_offset.reset()
		leg.fully_unaligned = false
	else:
		leg.offset.advance(Vector3.ZERO, 250. if stopping else RELEASE_STIFFNESS, dt)
		leg.fully_unaligned = leg.fully_unaligned or is_zero_approx(leg.alignment)

	leg.unaligned = leg.input
	leg.unaligned.origin += root_basis * leg.offset.value * strength
	if not leg.planted:
		# As the contact releases, restore the swing driven by the captured
		# bones. The pose already includes the body turn, and the floor trace
		# still applies at the resulting position.
		var swing := 1. - leg.alignment
		var correction := root_basis.transposed() * (ankle.origin - leg.input.origin).slide(Vector3.UP) * swing
		leg.swing_offset.advance(correction, 1600., dt)
		leg.unaligned.origin += root_basis * leg.swing_offset.value
		var fk_extension := _world(leg.thigh).origin.distance_to(ankle.origin)
		leg.authored_extension = lerpf(leg.authored_extension, fk_extension, swing)
		if leg.previous_ball.is_finite():
			# Retain some positional continuity as the contact curve unloads.
			# At full swing the ball follows the captured trajectory freely.
			var ball := leg.unaligned * leg.foot_to_ball
			var retained := pow(leg.release_retention, 60. * dt)
			var travel := (leg.previous_ball - ball).slide(Vector3.UP)
			# Don't re-lock a released foot to its last solved position.
			# Outside the plant radius relax the extra displacement at
			# the release spring's natural frequency.
			var excess := maxf(0.,travel.length()-radius)
			leg.unaligned.origin += travel * retained * exp(-excess / radius * sqrt(RELEASE_STIFFNESS) * dt)
	_floor(leg, leg.unaligned.origin, base, dt)
	var floor_delta := Quaternion(source.normal, leg.plane.normal)
	leg.goal = leg.unaligned
	leg.goal.basis = Basis(floor_delta) * leg.input.basis
	leg.goal.origin.y = _height(leg.plane, leg.goal.origin) + ankle_height
	leg.aligned = leg.goal
	# PivotAroundBall uses the input ankle yaw. The only possible change
	# in twist comes from tilting into the floor plane at a slope boundary.
	var rotation_change := (leg.goal.basis * leg.input.basis.inverse()).get_rotation_quaternion()
	var twist := Vector3(rotation_change.x, rotation_change.y, rotation_change.z).dot(leg.plane.normal)
	leg.twist = 2. * absf(atan2(twist,absf(rotation_change.w)))
	leg.weight = strength * (1. if leg.planted else 0.)
	leg.valid = true

func _rotate(index: int, rotation: Basis) -> void:
	var parent := _world(rig.get_bone_parent(index)).basis
	rig.set_bone_pose_rotation(index, (parent.inverse() * rotation).orthonormalized().get_rotation_quaternion())

func _extension_at(hip: Vector3, foot: Vector3, length: float) -> float:
	var horizontal_squared := (foot - hip).slide(Vector3.UP).length_squared()
	return foot.y - hip.y + sqrt(maxf(0., length * length - horizontal_squared))

func _pelvis_target() -> Vector3:
	var horizontal := Vector3.ZERO
	for leg in legs:
		horizontal += (leg.goal.origin - leg.input.origin).slide(Vector3.UP)
	horizontal = (horizontal * (PELVIS_REBALANCE_WEIGHT / legs.size())).limit_length(PELVIS_HORIZONTAL_LIMIT)
	var desired_low := INF
	var desired_average := 0.
	var extension_high := INF
	var compression_low := -INF
	for leg in legs:
		var hip := _world(leg.thigh).origin
		var knee := _world(leg.calf).origin
		var foot := _world(leg.ankle).origin
		var chain := hip.distance_to(knee) + knee.distance_to(foot)
		var extension := leg.authored_extension
		hip += horizontal
		var target := leg.goal.origin
		var roll := (leg.input.origin - target).slide(Vector3.UP)
		target += roll.limit_length(leg.foot_to_ball.length()) * HEEL_LIFT_RATIO
		# A large horizontal displacement should not make both feet and
		# the pelvis sink. Let the reach solve recover the remaining distance.
		var offset := (target - hip).slide(Vector3.UP)
		var height := maxf(hip.y - target.y - PELVIS_HORIZONTAL_LIMIT, 0.)
		var horizontal_limit := sqrt(maxf(0., extension * extension - height * height))
		horizontal_limit = maxf(horizontal_limit, (leg.input.origin - hip).slide(Vector3.UP).length())
		target += offset.limit_length(horizontal_limit) - offset
		var desired := _extension_at(hip, target, extension)
		desired_low = minf(desired_low, desired)
		desired_average += desired / legs.size()
		var max_extension := extension + maxf(0., chain - extension) * MAX_EXTENSION_RATIO
		extension_high = minf(extension_high, _extension_at(hip, target, max_extension))
		var min_extension := minf(extension, chain * MIN_EXTENSION_RATIO)
		compression_low = maxf(compression_low, target.y - hip.y + min_extension - leg.source_height)
	var range_average := desired_average - desired_low
	var range_top := maxf(0., extension_high - desired_low)
	var spread := range_average + range_top
	var blended := desired_low + range_average * range_top / spread if spread > .00001 else desired_low
	return horizontal + Vector3.UP * clampf(blended, minf(compression_low, extension_high), extension_high)

# Preserve the ball constraint when there is a feasible heel position on
# both the hip's reach sphere and the shoe's rigid pivot circle.
func _roll_locked_heel(leg: Leg, hip: Vector3, distance_limit: float, physical_limit: float) -> bool:
	var ball := leg.goal*leg.foot_to_ball
	var from_ball := leg.goal.origin-ball
	var to_hip := hip-ball
	var shoe := from_ball.length()
	var radius := to_hip.length()
	if shoe<.001 or radius<.001:
		return false
	var nearest := absf(radius-shoe)
	if nearest>physical_limit+.0001:
		return false
	var radial_squared_sum := radius*radius+shoe*shoe
	var denominator := 2.*radius*shoe
	var desired_angle := acos(clampf((radial_squared_sum-distance_limit*distance_limit)/denominator,-1.,1.))
	var physical_angle := acos(clampf((radial_squared_sum-physical_limit*physical_limit)/denominator,-1.,1.))
	var axis := to_hip/radius
	var pole := from_ball.slide(axis).normalized()
	if pole.is_zero_approx():
		return false
	var source_angle := (from_ball/shoe).angle_to(axis)
	# Use the remaining physical reach when the authored bend limit
	# would otherwise force a large added change of heel pitch.
	var angle := minf(maxf(desired_angle,source_angle-.29),physical_angle)
	var direction := axis*cos(angle)+pole*sin(angle)
	var target := ball+direction*shoe
	if target.y < _height(leg.plane,target)+minf(0.,leg.source_height):
		return false
	leg.goal.basis = Basis(Quaternion(from_ball/shoe,direction))*leg.goal.basis
	leg.goal.origin = target
	return true

func _limit_target(leg: Leg, hip: Vector3, chain: float) -> void:
	var desired := leg.authored_extension
	var max_extension := desired + maxf(0., chain - desired) * MAX_EXTENSION_RATIO
	var displacement := leg.goal.origin - hip
	var extension := displacement.length() - max_extension
	var physical_limit := chain*SOFT_IK_LENGTH
	var rolled_on_ball := (extension>0. and leg.planted
			and _roll_locked_heel(leg,hip,minf(max_extension,physical_limit),physical_limit))
	if extension > 0. and not rolled_on_ball:
		var ball := leg.goal * leg.foot_to_ball
		var direction := displacement.normalized()
		if (leg.planted and leg.can_reach) or (not leg.planted and not leg.fully_unaligned):
			var heel_pull := minf(leg.foot_to_ball.length(), extension) * leg.alignment
			var before := (ball - leg.goal.origin).normalized()
			var after := (ball - (leg.goal.origin - direction * heel_pull)).normalized()
			if not before.is_zero_approx() and not after.is_zero_approx():
				leg.goal.basis = Basis(Quaternion(before, after)) * leg.goal.basis
		if not leg.planted:
			leg.can_reach = false
		leg.goal.origin = hip + direction * max_extension
	else:
		leg.can_reach = true
	var ball := leg.goal * leg.foot_to_ball
	var clearance := minf(leg.goal.origin.y - _height(leg.plane, leg.goal.origin),
			ball.y - _height(leg.plane, ball))
	leg.goal.origin.y -= minf(0., clearance - minf(0., leg.source_height))
	leg.goal.origin.y = minf(leg.goal.origin.y, hip.y - minf(desired, chain * MIN_EXTENSION_RATIO))

func _overlap(heel: Vector3, toe: Vector3, heel_support: Vector3, toe_support: Vector3,
		ankle: Vector3, knee: Vector3, margin: float) -> bool:
	var shoe := Geometry3D.get_closest_points_between_segments(heel,toe,heel_support,toe_support)
	var shin := Geometry3D.get_closest_points_between_segments(heel,toe,ankle,knee)
	var shoe_reach := 2. * shoe_radius + margin
	var shin_reach := shoe_radius + shin_radius + margin
	return (shoe[0].distance_squared_to(shoe[1]) < shoe_reach*shoe_reach
			or shin[0].distance_squared_to(shin[1]) < shin_reach*shin_reach)

func _required_clearance(heel: Vector3, toe: Vector3, other_heel: Vector3, other_toe: Vector3,
		ankle: Vector3, knee: Vector3, outward: Vector3, margin: float) -> float:
	if not _overlap(heel,toe,other_heel,other_toe,ankle,knee,margin):
		return 0.
	var low := 0.
	var high := SHOE_CLEARANCE_TRAVEL
	for j in 7:
		var candidate := (low+high)*.5
		var shift := outward*candidate
		if _overlap(heel+shift,toe+shift,other_heel,other_toe,ankle,knee,margin):
			low = candidate
		else:
			high = candidate
	return high

func _separate(leg: Leg, support: Leg, dt: float) -> void:
	var ankle := _world(support.ankle).origin
	var knee := _world(support.calf).origin
	var support_forward := _world(support.ball).origin-ankle
	var swing_forward := leg.goal.basis*leg.foot_to_ball
	var heel := leg.goal.origin-swing_forward*.35
	var toe := leg.goal.origin+swing_forward*1.35
	var other_heel := ankle-support_forward*.35
	var other_toe := ankle+support_forward*1.35
	var outward := (_world(leg.thigh).origin-_world(support.thigh).origin).slide(Vector3.UP).normalized()
	# Plan around the planted leg before the free leg reaches it. The
	# immediate constraint also handles sudden changes of direction.
	var hard := _required_clearance(heel,toe,other_heel,other_toe,ankle,knee,outward,0.)
	var soft := _required_clearance(heel,toe,other_heel,other_toe,ankle,knee,outward, SHOE_CLEARANCE_MARGIN)
	var reserved := hard + SHOE_CLEARANCE_RESERVE * smoothstep(0., .04, hard)
	if dt > .00001 and leg.previous_separation_goal.is_finite():
		var velocity := ((leg.goal.origin-leg.previous_separation_goal)/dt).limit_length(12.)
		for fraction in [.35,.65,1.]:
			var shift := velocity*.082*float(fraction)
			var ahead := _required_clearance(heel+shift,toe+shift,other_heel,other_toe,ankle,knee,outward, SHOE_CLEARANCE_MARGIN)
			soft = maxf(soft,ahead*lerpf(1.,.80,float(fraction)))
	leg.separation.advance(outward*soft,SEPARATION_STIFFNESS,dt)
	var offset := minf(SHOE_CLEARANCE_TRAVEL + SHOE_CLEARANCE_RESERVE,
			maxf(reserved, leg.separation.value.dot(outward)))
	leg.goal.origin += outward*offset

func _transfer_support(leg: Leg, dt: float) -> void:
	# A landing and an outgoing pivot can have opposite support legs.
	# During their blend the airborne shoe can sweep tangentially along
	# the floor even when neither curve marks it as planted. Give that
	# swing clearance proportional to its actual speed over the surface.
	var clearance := 0.
	if (landing_transfer or avoid_shoe_overlap) and not leg.planted and leg.on_surface and leg.previous_ball.is_finite():
		var ball := leg.goal * leg.foot_to_ball
		var travel := (ball - leg.previous_ball).slide(leg.plane.normal)
		var pace := travel.length() / maxf(dt,.00001)
		var free := 1. - smoothstep(.25,1.,leg.alignment)
		# A pivot needs toe clearance too. Reserve the landing hold
		# for the first shoe touching down after a jump.
		var hold := 0.
		if landing_transfer:
			var other := legs[1] if leg == legs[0] else legs[0]
			var low := 1. - smoothstep(.04,.08,leg.plane.distance_to(ball))
			var loaded := smoothstep(.3,.9,other.alignment)
			var higher := smoothstep(-.01,.04,leg.source_height - other.source_height)
			var reachable := 1. - smoothstep(.08,UNPLANT_RADIUS,travel.length())
			hold = low * (1.-maxf(loaded,higher)) * reachable
			leg.goal.origin -= travel * hold
		if landing_transfer:
			# A released shoe moving at stride speed needs clearance even
			# if the outgoing clip still contributes a contact curve.
			free = maxf(free, smoothstep(1., 3., pace) * (1. - hold))
		clearance = smoothstep(.3,2.,pace) * free * lerpf(.075,.04,hold)
	leg.toe_clearance = move_toward(leg.toe_clearance,clearance,dt * 1.6)
	if leg.toe_clearance > 0. and not leg.planted:
		var height := leg.plane.distance_to(leg.goal * leg.foot_to_ball)
		leg.goal.origin.y += maxf(0.,leg.toe_clearance-height)

func _solve(leg: Leg, strength: float, dt: float, support: Leg = null) -> void:
	var hip := _world(leg.thigh)
	var knee := _world(leg.calf)
	var foot := _world(leg.ankle)
	var chain := hip.origin.distance_to(knee.origin) + knee.origin.distance_to(foot.origin)
	if landing_transfer or avoid_shoe_overlap or leg.toe_clearance > 0.:
		_transfer_support(leg, dt)
	_limit_target(leg, hip.origin, chain)
	var before_separation := leg.goal.origin
	if support and strength > .75 and not leg.planted and leg.alignment < CLEARANCE_SWING_MAX:
		_separate(leg,support,dt)
	elif leg.planted:
		leg.separation.reset()
	elif not leg.separation.value.is_zero_approx():
		# Ease out the sidestep without reapplying the fraction already
		# retained from the last solved ball position.
		leg.separation.advance(Vector3.ZERO,SEPARATION_STIFFNESS,dt)
		leg.goal.origin += leg.separation.value * (1. - pow(leg.release_retention, 60. * dt))
	leg.previous_separation_goal = before_separation
	leg.goal = foot.interpolate_with(leg.goal, strength)
	# The outgoing flight pose can still dominate before the contact
	# curve rises. Keep its toe above the actual surface during handoff.
	if landing_transfer and leg.on_surface:
		var ball := leg.goal * leg.foot_to_ball
		var depth := leg.ball_height - leg.surface.distance_to(ball)
		leg.goal.origin.y += maxf(0., depth) / leg.surface.normal.y
	if ground_contact_soles and strength > 0. and leg.alignment > 0.:
		# Enforce the traced plane after the pelvis and leg-extension targets
		# are chosen. Release the correction with the authored contact weight.
		# Vertical correction preserves the ball's planar lock.
		leg.goal.origin.y += _sole_lift(leg, leg.goal) * leg.alignment
	_solve_chain(leg, hip, knee, foot)

# A descending toe can reach the ground just before the capsule. Only
# correct penetration, without planting a foot or starting Land in midair.
func clear_descending_feet(base: Vector3) -> void:
	for leg in legs:
		var ball := _world(leg.ball).origin
		if ball.y - leg.ball_height >= base.y:
			continue
		_query.from = Vector3(ball.x, base.y + leg.ball_height, ball.z)
		_query.to = ball - Vector3.UP * leg.ball_height
		var hit := rig.get_world_3d().direct_space_state.intersect_ray(_query)
		if hit.is_empty() or hit.normal.y < _floor_normal_limit:
			continue
		var ankle := _world(leg.ankle)
		leg.goal = ankle
		leg.goal.origin.y += hit.position.y + leg.ball_height / hit.normal.y - ball.y
		_solve_chain(leg, _world(leg.thigh), _world(leg.calf), ankle)

func _solve_chain(leg: Leg, hip: Transform3D, knee: Transform3D, foot: Transform3D) -> void:
	var upper := knee.origin - hip.origin
	var lower := foot.origin - knee.origin
	var chain := upper.length() + lower.length()
	if leg.ik_foot >= 0:
		var parent := _world(rig.get_bone_parent(leg.ik_foot))
		var target := parent.affine_inverse() * leg.goal
		rig.set_bone_pose_position(leg.ik_foot, target.origin)
		rig.set_bone_pose_rotation(leg.ik_foot, target.basis.get_rotation_quaternion())
	var line := leg.goal.origin - hip.origin
	if line.is_zero_approx() or upper.is_zero_approx() or lower.is_zero_approx():
		return
	var axis := line.normalized()
	var length := maxf(line.length(), absf(upper.length() - lower.length()) + .00001)
	var soft := chain * (1. - SOFT_IK_LENGTH)
	var hard := chain - soft
	if length > hard:
		length = hard + soft * (1. - exp(-(length - hard) / soft))
	var along := (upper.length_squared() - lower.length_squared() + length * length) / (2. * length)
	var across := sqrt(maxf(0., upper.length_squared() - along * along))
	# Rotate the entire original bend plane toward the effector before
	# changing its flexion. Projecting it straight onto the new plane can
	# reverse a knee when the effector moves across the old bend axis.
	var original_axis := (foot.origin - hip.origin).normalized()
	var hinge := upper.slide(original_axis)
	if hinge.is_zero_approx():
		hinge = rig.global_basis.z.slide(original_axis)
	var pole := Quaternion(original_axis, axis) * hinge.normalized()
	var thigh_direction := axis * along + pole * across
	_rotate(leg.thigh, Basis(Quaternion(upper.normalized(), thigh_direction.normalized())) * hip.basis)
	var shin := _world(leg.calf)
	var from := _world(leg.ankle).origin - shin.origin
	_rotate(leg.calf, Basis(Quaternion(from.normalized(), (axis * length - thigh_direction).normalized())) * shin.basis)
	_rotate(leg.ankle, leg.goal.basis)

func resolve(base: Vector3, features: PackedVector3Array, grounded: bool, stopping: bool,
		dt: float, lean := 0., _blending := false, steadiness := 0.) -> void:
	if not grounded or _last.distance_squared_to(base) > 1.:
		for leg in legs:
			leg.reset()
		_pelvis_offset.reset()
		_height_center = NAN
		lift = 0.
	_last = base
	if not grounded:
		return
	if ground_contact_soles and not _soles_calibrated:
		_calibrate_soles()
	var source := Plane(Vector3.UP, base)
	var root_basis := _world(_root).basis.orthonormalized()
	if _ik_root >= 0:
		var root := _world(_ik_root)
		# FBX retains the authored bone's local Z-up basis; the imported
		# global orientation maps it onto Godot's world Y-up.
		source = Plane(root.basis.z.normalized(), root.origin)
	for i in legs.size():
		var strength := 1. - clampf(features[14][i], 0., 1.)
		_place(legs[i], features[11][i], strength, base, source, root_basis, dt, stopping)
	_pelvis_offset.advance(_pelvis_target().limit_length(2.5), 100., dt)
	var offset := _pelvis_offset.value * (1. - clampf(features[13].z, 0., 1.))
	# Absorb the stride crests with knee flexion. Foot targets were captured
	# above, so the planted soles remain fixed and no spine bones stretch.
	if steadiness > 0.:
		var height := _world(pelvis).origin.y + offset.y - base.y
		if is_nan(_height_center): _height_center = height
		_height_center = lerpf(_height_center,height,1.-exp(-dt/.12))
		offset.y -= clampf(height - _height_center + .026,0.,.06) * steadiness
	else:
		_height_center = NAN
	lift = offset.y
	var parent := _world(rig.get_bone_parent(pelvis)).basis
	rig.set_bone_pose_position(pelvis, rig.get_bone_pose_position(pelvis) + parent.inverse() * offset)
	if not is_zero_approx(lean):
		var hip := _world(pelvis)
		_rotate(pelvis, Basis(-rig.global_basis.z.normalized(), lean) * hip.basis)
	var primary := 0
	if avoid_shoe_overlap and legs[1].release_retention>legs[0].release_retention:
		primary = 1
	# Solve the loaded leg first so the swing leg sees its final position.
	for slot in 2:
		var i := primary if slot == 0 else 1-primary
		var leg := legs[i]
		var support := legs[primary]
		var obstacle: Leg
		if avoid_shoe_overlap and i != primary and (support.planted or support.release_retention > CLEARANCE_SUPPORT_MIN):
			obstacle = support
		_solve(leg, 1. - clampf(features[14][i], 0., 1.), dt, obstacle)
		leg.previous_ball = _world(leg.ball).origin
