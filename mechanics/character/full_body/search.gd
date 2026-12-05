extends RefCounted

const Bank = preload("bank.gd")
const FootPlacement = preload("foot_rig.gd")
const Playback = preload("playback.gd")
const HISTORY_TIME := .05
const HORIZONS := [.35, .70, 1.]
const FORECAST_TIMES := [.35, .40, .50, .70 - 1. / 60., .70, 1. - 1. / 60., 1.]
const TRAJECTORY_SAMPLES := [0, 4, 6]
const TURN_DURATION := .35
const GROUND_BLEND := .50
const SLIDE_MAX_BLEND := .15
const SLIDE_CHAIN := [&"pelvis", &"thigh_l", &"calf_l", &"foot_l", &"ball_l",
		&"thigh_r", &"calf_r", &"foot_r", &"ball_r"]
const SLIDE_SOLES := [4, 8]
var bank: Bank
var motor: Resource
var speeds := PackedVector3Array()
var rate_speed_sum := 0.
var pose := PackedVector3Array()
var plant_anchors := PackedVector3Array()
var query := PackedVector3Array()
var reference := Transform3D.IDENTITY
var trajectory_turn := 0.
var candidates := 0
var result := ""
var frame := 0
var count := 0
var best_cost := INF
var _history: Array[Vector3] = []
var _angles: Array[float] = []
var _times: Array[float] = []
var _clock := 0.
var _goal := Vector3.ZERO
var _forward_limit := -1.
var _facing := Vector3.ZERO
var _slide_bones := PackedInt32Array()
var _slide_parents := PackedInt32Array()

func _init(data: Bank, dynamics: Resource):
	motor = dynamics
	speeds.resize(3)
	bank = data
	query.resize(5)

# Match a measured past segment and three future samples, all relative to
# the presented root. Releasing input predicts finite braking distance.
func predict(dt: float, point: Vector3, yaw: float, velocity: Vector3, goal: Vector3,
		goal_angle: float, strafe_limit := 0.) -> void:
	_clock += dt
	_times.append(_clock)
	_history.append(point)
	_angles.append(yaw)
	while _times.size() > 2 and _times[1] <= _clock - .30:
		_times.pop_front()
		_history.pop_front()
		_angles.pop_front()
	reference = Transform3D(Basis(Vector3.UP,yaw),point)
	_goal = goal
	var inv := reference.basis.transposed()
	query[0] = Vector3(0., velocity.length(), 0.)
	var recent := _times.size() - 1
	while recent > 0 and _times[recent] > _clock - HISTORY_TIME:
		recent -= 1
	var past := inv * (_history[recent]-point)
	past.y = angle_difference(yaw, _angles[recent])
	query[1] = past
	# Reuse the same directional speed caps for the trajectory and the
	# higher resolution maneuver search. The instantaneous cap changes
	# throughout a reversal, even with an unchanged forward command.
	_forward_limit = strafe_limit if strafe_limit > 0. else -1.
	_facing = Vector3.FORWARD.rotated(Vector3.UP,goal_angle) if strafe_limit > 0. else Vector3.ZERO
	var path := motor.forecast(velocity, goal, FORECAST_TIMES, _forward_limit, _facing) as PackedVector3Array
	# CMC_ABP.Update_Trajectory measures past and future travel over
	# [-.30, -.20] and [.40, .50] seconds, independent of mesh yaw.
	var before := _position_at(_clock - .20) - _position_at(_clock - .30)
	var after := path[2] - path[1]
	trajectory_turn = before.slide(Vector3.UP).signed_angle_to(after,Vector3.UP)
	# Pose Search uses the current and .70 s absolute velocity channels for
	# play rate. The normalized +1 s direction channel cannot supply speed.
	rate_speed_sum = velocity.length() + 60. * (path[4] - path[3]).length()
	speeds[0] = inv*velocity
	speeds[1] = inv * ((path[4] - path[3]) * 60.)
	speeds[2] = inv * ((path[6] - path[5]) * 60.)
	for i in HORIZONS.size():
		var future_point := path[TRAJECTORY_SAMPLES[i]]
		var travel := inv * future_point
		travel.y = angle_difference(yaw,goal_angle)
		if strafe_limit<=0. and i==0 and velocity.length()>1. and goal.length()>1.:
			var heading := atan2(-future_point.x, -future_point.z)
			travel.y = angle_difference(yaw,lerp_angle(heading,goal_angle,.55))
		query[i+2] = travel

func _position_at(time: float) -> Vector3:
	if time <= _times[0]: return _history[0]
	var i := _times.bsearch(time)
	if i >= _times.size(): return _history[-1]
	return _history[i-1].lerp(_history[i],inverse_lerp(_times[i-1],_times[i],time))

# Query 1 goes from the current root to the past. Require the previous
# segment and the instantaneous velocity to agree before using a tiny
# side component to choose between two otherwise valid turns.
func has_lateral_travel(course: Vector3) -> bool:
	const MIN_LATERAL_SPEED := .001
	var lateral := speeds[0].cross(course).y
	var prior := -query[1].cross(course).y
	return absf(lateral) > MIN_LATERAL_SPEED and absf(prior) > MIN_LATERAL_SPEED * HISTORY_TIME \
			and lateral * prior > 0.

func _cost(rows: PackedVector3Array, k: int, limit: float) -> float:
	# The past trajectory input is a position channel; its stored heading
	# component is not a feature of this schema.
	var cost := .3 * (rows[k + 1] - query[1]).slide(Vector3.UP).length_squared()
	for i in [2,3]:
		var diff := rows[k+i]-query[i]
		cost += .68*(diff.x*diff.x+diff.z*diff.z)+.75*(1.-cos(diff.y))
	cost += .10*rows[k+15].distance_squared_to(speeds[0])
	cost += .037*rows[k+16].distance_squared_to(speeds[1])
	# Keep direction distinct from a speed error at the longest horizon.
	var direction_weight := .056 * maxf(_goal.length_squared(), speeds[0].length_squared())
	cost += direction_weight * rows[k + 17].normalized().distance_squared_to(speeds[2].normalized())
	if cost >= limit or pose.is_empty():
		return cost
	cost += 1.5*(pose[5]-pose[7]).distance_squared_to(rows[k+5]-rows[k+7])
	for j in [5,7,9]:
		cost += 3.*pose[j].distance_squared_to(rows[k+j])
		cost += .014*pose[j+1].distance_squared_to(rows[k+j+1])
	var contact := pose[11]-rows[k+11]
	return cost + .24*(contact.x*contact.x+contact.y*contact.y)

static func _sample(rows: PackedVector3Array, frame: float, channel: int) -> Vector3:
	var cursor := maxf(frame, 0.)
	var row := mini(int(cursor) * Bank.WIDTH, rows.size() - Bank.WIDTH)
	var next := mini(row + Bank.WIDTH, rows.size() - Bank.WIDTH)
	return rows[row + channel].lerp(rows[next + channel], cursor - int(cursor))

static func trajectory_play_rate(rows: PackedVector3Array, cursor: float, query_speed: float) -> float:
	var current := _sample(rows, cursor, 15).slide(Vector3.UP).length()
	var predicted := _sample(rows, cursor, 16).slide(Vector3.UP).length()
	var recorded := current + predicted
	return clampf(query_speed / recorded, .85, 1.15) if recorded > .0001 else 1.

func _relative_foot_speed(rows: PackedVector3Array, frame: float, channel: int) -> Vector3:
	# PSS_Default differentiates positions in their own character spaces.
	# The stored absolute foot velocity still serves the planted slip cost.
	var before := maxf(0., frame - Bank.FPS / 60.)
	var after := maxf(frame, Bank.FPS / 60.)
	return (_sample(rows, after, channel) - _sample(rows, before, channel)) * 60.

# Compare the same two feet as the UE pose schema. Per-foot contact and
# ankle position also distinguish poses with the same foot-to-foot vector.
func _foot_pose_cost(rows: PackedVector3Array, cursor: float, from: PackedVector3Array, warp: float) -> float:
	var left := _sample(rows, cursor, 5).rotated(Vector3.UP, warp)
	var right := _sample(rows, cursor, 7).rotated(Vector3.UP, warp)
	var cost := 2. * (from[5] - from[7]).distance_squared_to(left - right)
	cost += 2. * (from[5].distance_squared_to(left) + from[7].distance_squared_to(right))
	for index in [6, 8]:
		var velocity := _relative_foot_speed(rows, cursor, index - 1).rotated(Vector3.UP, warp)
		cost += .02 * from[index].distance_squared_to(velocity)
	var contact := from[11] - _sample(rows, cursor, 11)
	return cost + .35 * (contact.x * contact.x + contact.y * contact.y)

func _plant_cost(rows: PackedVector3Array, cursor: float, from: PackedVector3Array,
		weight: float, root_delta: Vector3, warp: float, anchors: PackedVector3Array,
		planted: int) -> float:
	var k := int(cursor) * Bank.WIDTH
	var next := mini(k + Bank.WIDTH, rows.size() - Bank.WIDTH)
	var fraction := cursor - int(cursor)
	var contact := from[11].lerp(rows[k + 11].lerp(rows[next + 11], fraction), weight)
	var cost := 0.
	for side in anchors.size():
		if not (planted & (1 << side)):
			continue
		var index := 5 + 2 * side
		var foot := rows[k + index].lerp(rows[next + index], fraction).rotated(Vector3.UP, warp)
		var target := from[index].lerp(foot, weight) + root_delta
		# A clip may carry on with the current plant, or let its contact
		# curve unload that leg. Avoid keeping weight on a foot whose target
		# would leave FootPlacement's valid plant radius within the fade.
		var distance := (target - anchors[side]).slide(Vector3.UP).length()
		var overreach := maxf(0., distance / FootPlacement.UNPLANT_RADIUS - 1.)
		cost += 4. * smoothstep(FootPlacement.PLANT_CONTACT, 1., contact[side]) * overreach * overreach
	return cost

func _support_at_fade(rows: PackedVector3Array, entry: int, half: float, handoff: float,
		outgoing: PackedVector2Array, foot_fade: float, anchors: PackedVector3Array) -> Vector2i:
	var active := 0
	for side in anchors.size():
		if anchors[side].is_finite():
			active |= 1 << side
	var after_half := active
	for i in range(1, outgoing.size()):
		if active == 0:
			break
		var phase := i / float(outgoing.size() - 1)
		var before_middle := phase <= .5
		var sample_frame := lerpf(entry, half, phase * 2.) if before_middle else lerpf(half, handoff, phase * 2. - 1.)
		var k := int(sample_frame) * Bank.WIDTH
		var next := mini(k + Bank.WIDTH, rows.size() - Bank.WIDTH)
		var candidate_contact := rows[k + 11].lerp(rows[next + 11], sample_frame - int(sample_frame))
		var weight := smoothstep(0., foot_fade, phase * foot_fade)
		var contacts := outgoing[i].lerp(Vector2(candidate_contact.x, candidate_contact.y), weight)
		for side in anchors.size():
			if contacts[side] <= FootPlacement.PLANT_CONTACT:
				active &= ~(1 << side)
		if before_middle:
			after_half = active
	# Released and replanted contact belongs to a new anchor.
	return Vector2i(after_half, active)

func _turn_warp(rows: PackedVector3Array, cursor: float, motion: Vector3) -> float:
	var k := int(cursor) * Bank.WIDTH
	var next := mini(k + Bank.WIDTH, rows.size() - Bank.WIDTH)
	var fraction := cursor - int(cursor)
	var speed := rows[k + 15].lerp(rows[next + 15], fraction)
	var alpha := lerpf(rows[k + 12].y, rows[next + 12].y, fraction)
	return Playback.Sample.motion_angle(speed, motion) * clampf(alpha, 0., 1.)

func _point_on_path(path: PackedVector3Array, cursor: float) -> Vector3:
	var index := mini(int(cursor), path.size() - 1)
	return path[index].lerp(path[mini(index + 1, path.size() - 1)], cursor - int(cursor))

func _support_path(rows: PackedVector3Array, j: int, future: PackedVector3Array,
		matching_steps: int, preview_steps: int, half_time: float, end_time: float,
		reverse: Vector3, chained: bool) -> Vector3:
	var cost := 0.
	var support := 0.
	var misdirected_push := 0.
	var sample_yaw := rows[j * Bank.WIDTH].x
	var cursor := float(j)
	var half := cursor
	var handoff := cursor
	var fore_step := roundi(HORIZONS[1] * Bank.FPS)
	for tick in preview_steps:
		var before := int(cursor) * Bank.WIDTH
		var query_speed := future[tick].length() + future[tick + fore_step].length()
		var rate := trajectory_play_rate(rows, cursor, query_speed)
		# Playback presents the chosen frame on its first 60 Hz tick.
		var after := cursor + rate * (.5 if tick == 0 else 1.)
		if half_time >= tick and half_time <= tick + 1:
			half = lerpf(cursor, after, half_time - tick)
		if end_time >= tick and end_time <= tick + 1:
			handoff = lerpf(cursor, after, end_time - tick)
		cursor = after
		var offset := int(cursor) * Bank.WIDTH
		var fraction := cursor - int(cursor)
		var heading := lerpf(rows[offset].x, rows[offset + Bank.WIDTH].x, fraction) - sample_yaw
		if not reverse.is_zero_approx():
			# The motor, rather than the clip, decides when acceleration
			# resumes. A compatible take should already be turning into that
			# push. Compare the travel covered before its root is aligned.
			var push := maxf(0., future[tick].dot(reverse))
			var forward := Vector3.FORWARD.rotated(Vector3.UP, heading)
			misdirected_push += push * (1. - forward.dot(reverse)) / Bank.FPS
		if tick >= matching_steps:
			continue
		# Compare recorded and predicted root travel in the same frame at
		# the source sampling rate. A root mismatch adds slip during support.
		var recorded := rows[offset + 15].lerp(rows[offset + Bank.WIDTH + 15], fraction).rotated(Vector3.UP, heading) * rate
		var velocity_delta := (future[tick] - recorded).slide(Vector3.UP)
		cost += velocity_delta.length_squared()
		for side in 2:
			var last_contact := rows[before + 11][side]
			var contact := rows[offset + 11].lerp(rows[offset + Bank.WIDTH + 11], fraction)[side]
			var response := minf(last_contact, contact)
			var index := 6 + 2 * side
			var recorded_foot := rows[offset + index].lerp(rows[offset + Bank.WIDTH + index], fraction)
			recorded_foot = recorded_foot.rotated(Vector3.UP, heading).slide(Vector3.UP) * rate
			var extra_slip := maxf(0., (recorded_foot + velocity_delta).length() - recorded_foot.length())
			support += response * extra_slip * extra_slip
	# A turn off an established gait needs more anticipation than a change
	# of mind during slow push-off. Weight this term by incoming kinetic energy.
	var approach := maxf(0., -speeds[0].dot(reverse))
	var gait_fraction := clampf(approach / maxf(.01, _goal.length()), 0., 1.)
	# During a chained turn the exit forecast already accounts for the
	# new push. Ramp in its full weight as the approach reaches a running gait.
	if chained:
		var slow_gait := maxf(motor.walk, motor.crouch)
		gait_fraction = minf(1., speeds[0].length() / maxf(.01, slow_gait))
	var alignment := pow(misdirected_push * gait_fraction / FootPlacement.UNPLANT_RADIUS, 2.)
	return Vector3((.24 * cost + .30 * support) / matching_steps + alignment, half, handoff)

# Advance each active blend layer without mutating its cursor. This includes
# the last pivot when a player changes their mind before the fade completes.
func _continuation(layers: Array, t: float) -> PackedVector3Array:
	var sample_pose := PackedVector3Array()
	sample_pose.resize(Bank.WIDTH)
	for i in layers.size():
		var layer = layers[i]
		var cursor: float = layer.frame + t * layer.rate * Bank.FPS
		cursor = fposmod(cursor, layer.end) if layer.cyclic else minf(cursor, layer.end)
		for index in range(5, 12):
			var value := _sample(layer.rows, cursor, index)
			if index == 6 or index == 8:
				value = _relative_foot_speed(layer.rows, cursor, index - 1).rotated(Vector3.UP, layer.warp)
			elif index < 9:
				value = value.rotated(Vector3.UP, layer.warp)
			elif index < 11:
				value = value.rotated(Vector3.UP, layer.warp * .5)
			var bone := &"pelvis" if index == 9 or index == 10 else &"foot_l"
			var weight: float = 1. if i == 0 else layer.weight_at(layer.age + t, bone)
			sample_pose[index] = sample_pose[index].lerp(value, weight)
	return sample_pose

# Takeoff and landing clips have different lead-ins. Rank the left/right
# takes at the same physical event, including the feet halfway into the fade.
func choose_jump(keys: PackedStringArray, layers: Array, fade: float, landing: bool) -> void:
	var half := Playback.Sample.bone_duration(fade, &"foot_l") * .5
	var entry := _continuation(layers, 0.)
	var mid := _continuation(layers, half)
	best_cost = INF
	count += 1
	candidates = 0
	for key in keys:
		var rows: PackedVector3Array = bank.features[key]
		var event := 1
		while event < bank.count(key) - 1:
			var height := rows[event * Bank.WIDTH].z
			if (height <= .001 if landing else height >= .025):
				break
			event += 1
		# A moving landing absorbs weight on one foot before transferring
		# it to the next. Match the first loaded sole, not just root height.
		if landing and "_Stand_" not in key:
			var loaded := event
			while loaded < bank.count(key):
				var contacts := rows[loaded * Bank.WIDTH + 11]
				if maxf(contacts.x, contacts.y) >= FootPlacement.PLANT_CONTACT:
					event = loaded
					break
				loaded += 1
		var start := event - .5
		var cost := _foot_pose_cost(rows, start, entry, 0.)
		cost += _foot_pose_cost(rows, start + half * Bank.FPS, mid, 0.)
		candidates += 1
		if cost < best_cost:
			best_cost = cost
			result = key
			frame = event

func choose_maneuver(keys: PackedStringArray, prefix: String, both: bool, layers: Array,
		fade: float, chained := false, landing := false) -> bool:
	count += 1
	candidates = 0
	best_cost = INF
	result = ""
	var turning := _goal.length_squared() > .01
	var foot_fade := Playback.Sample.bone_duration(fade, &"foot_l")
	var refine_phase := _reversal_after_corner(prefix,layers)
	var phase_entry_weight := smoothstep(0.,1.,.25)/smoothstep(0.,1.,.5)
	var refined_cost := INF
	var horizons: Array[float] = []
	var matching_steps := ceili(maxf(foot_fade, TURN_DURATION) * Bank.FPS)
	var exit_course := reference.basis.transposed() * _goal.normalized()
	# A runner interrupted during braking still needs to match the next
	# push, even when the capsule has slowed below the walking pace.
	var slow_gait := maxf(motor.walk, motor.crouch)
	var interrupted := chained or landing or (_forward_limit > 0. and "_180" in prefix)
	var running := _goal.length() > slow_gait and (interrupted or speeds[0].length() > slow_gait)
	# After a reversal the actor may still be rotating when the
	# player asks for an obtuse corner. Forecast that push as well.
	var threshold := cos(1.96 if interrupted else 2.48)
	var reverse := exit_course if running and speeds[0].normalized().dot(exit_course) < threshold else Vector3.ZERO
	var preview := maxi(matching_steps, roundi(HORIZONS[1] * Bank.FPS)) if not reverse.is_zero_approx() else matching_steps
	for tick in range(1, preview + roundi(HORIZONS[1] * Bank.FPS) + 1):
		horizons.append(tick / Bank.FPS)
	var forecast: PackedVector3Array = motor.forecast(reference.basis * speeds[0], _goal, horizons, _forward_limit, _facing)
	var inverse := reference.affine_inverse()
	var anchors := PackedVector3Array()
	for anchor in plant_anchors:
		anchors.append(inverse * anchor if anchor.is_finite() else Vector3.INF)
	var path := PackedVector3Array([Vector3.ZERO])
	var future := PackedVector3Array()
	for point in forecast:
		var local := inverse.basis * point
		future.append((local - path[-1]) * Bank.FPS)
		path.append(local)
	var half_time := foot_fade * .5 * Bank.FPS
	var end_time := foot_fade * Bank.FPS
	var half_delta := _point_on_path(path, half_time)
	var handoff_delta := _point_on_path(path, end_time)
	var half_motion := future[int(half_time)]
	var end_motion := future[int(end_time)]
	var entry_pose := _continuation(layers, 0.) if not layers.is_empty() else pose
	var half_pose := _continuation(layers, foot_fade * .5)
	var end_pose := _continuation(layers, foot_fade)
	var outgoing_contact := PackedVector2Array()
	var intervals := ceili(foot_fade * Bank.FPS)
	for i in range(intervals + 1):
		var cursor := foot_fade * i / intervals
		var contact := _continuation(layers, cursor)[11]
		outgoing_contact.append(Vector2(contact.x, contact.y))
	for key in keys:
		if not (key.begins_with(prefix) or (both and "_Turn_" in key and "_180_" in key)):
			continue
		var rows: PackedVector3Array = bank.features[key]
		var end := bank.count(key) - 1
		var initial_yaw := rows[0].x
		var final_yaw := rows[end * Bank.WIDTH].x
		var arc := absf(final_yaw - initial_yaw)
		var onset := 0
		var last := 0
		if turning:
			while onset < end and absf(rows[onset * Bank.WIDTH].x - initial_yaw) < .05 * arc:
				onset += 1
			last = onset
			while last < end and absf(rows[last * Bank.WIDTH].x - initial_yaw) < .20 * arc:
				last += 1
		else:
			var approach_speed := rows[0].y
			while onset < end and rows[onset * Bank.WIDTH].y > .95 * approach_speed:
				onset += 1
			last = onset
			while last < end and rows[last * Bank.WIDTH].y > .50 * approach_speed:
				last += 1
		# Keep the approach and the first part of the recorded maneuver.
		# Entering after that skips the stance that produces its brake or turn.
		var first := maxi(0, onset - roundi(TURN_DURATION * Bank.FPS))
		var tail := maxi(ceili(fade * Bank.FPS * 1.15), ceili(preview * 1.15) + 1)
		var phase_cost := INF
		var preferred_phase := -1
		for j in range(first, mini(last, end - tail) + 1):
			candidates += 1
			var k := j * Bank.WIDTH
			var sample_yaw := rows[k].x
			var cost := .3 * (rows[k + 1] - query[1]).slide(Vector3.UP).length_squared()
			cost += .08 * rows[k + 15].distance_squared_to(speeds[0])
			if turning:
				cost += .68 * (rows[k + 2] - query[2]).slide(Vector3.UP).length_squared()
				cost += .45 * (1. - cos(rows[k + 2].y - query[2].y))
				cost += .75 * (1. - cos(rows[k + 3].y - query[3].y))
				cost += .75 * (1. - cos(final_yaw - sample_yaw - query[4].y))
			var path_match := _support_path(rows, j, future, matching_steps, preview, half_time, end_time, reverse, interrupted)
			# UE uses PSS_Stop with five times PSS_Default's trajectory weight.
			# During a landing there is no stable incoming gait to preserve.
			# The pivot must brake on the same step as the motor, or the
			# supporting leg will run out of reach before its toe releases.
			cost += path_match.x * (1. if turning and not landing else 5.)
			var entry_cost := 0.
			if not entry_pose.is_empty():
				var half := path_match.y
				var handoff := path_match.z
				var half_warp := _turn_warp(rows, half, half_motion)
				var end_warp := _turn_warp(rows, handoff, end_motion)
				entry_cost = _foot_pose_cost(rows,j,entry_pose,_turn_warp(rows,j,speeds[0]))
				cost += entry_cost
				cost += .8 * _foot_pose_cost(rows, half, half_pose, half_warp)
				cost += .25 * _foot_pose_cost(rows, handoff, end_pose, end_warp)
				var plant := _support_at_fade(rows, j, half, handoff, outgoing_contact, foot_fade, anchors)
				cost += _plant_cost(rows, half, half_pose, .5, half_delta, half_warp, anchors, plant.x)
				cost += _plant_cost(rows, handoff, end_pose, 1., handoff_delta, end_warp, anchors, plant.y)
			if refine_phase:
				var blend_cost := cost-entry_cost*(1.-phase_entry_weight)
				if blend_cost<phase_cost:
					phase_cost = blend_cost
					preferred_phase = j
			if cost < best_cost:
				best_cost = cost
				refined_cost = INF
				result = key
				frame = j
		# Keep the selected take and advance its push-off when the blended
		# pose fits a later entry better.
		if result==key and preferred_phase>frame:
			frame = preferred_phase
			refined_cost = phase_cost
	if is_finite(refined_cost):
		best_cost = refined_cost
	return not result.is_empty()

func _reversal_after_corner(prefix: String, layers: Array) -> bool:
	if not "_180" in prefix or layers.is_empty():
		return false
	var outgoing := layers[-1] as Playback.Sample
	if not "_Turn_" in outgoing.key:
		return false
	var end := outgoing.rows[outgoing.end*Bank.WIDTH].x
	var arc := absf(end-outgoing.rows[0].x)
	var remaining := absf(end-outgoing.yaw)
	# A completed corner still contributes feet during the reversal fade.
	# Once its yaw is within the normal replant range, give the old pose
	# less authority over the exact timing of the incoming step.
	return arc<2.48 and remaining<=FootPlacement.UNPLANT_ANGLE*FootPlacement.REPLANT_RATIO

func choose_slide(keys: PackedStringArray, layers: Array, fade: float) -> void:
	candidates = 0
	count += 1
	best_cost = INF
	result = ""
	var lead := _continuation(layers, 0.)
	var half := _continuation(layers, fade * .5)
	var half_step := fade * .5 * Bank.FPS
	for key in keys:
		var rows: PackedVector3Array = bank.features[key]
		# The final running step before the player settles into the slide.
		for i in range(14,20):
			candidates += 1
			var cost := _cost(rows, i * Bank.WIDTH, INF)
			if not layers.is_empty():
				cost += _foot_pose_cost(rows, i, lead, 0.)
				cost += _foot_pose_cost(rows, i + half_step, half, 0.)
			if cost < best_cost:
				best_cost = cost
				result = key
				frame = i

func recovery_transfer_side(sample: Playback.Sample) -> int:
	if not sample.key.begins_with("Slide_FootOut_Out_Moving_"):
		return -1
	var contacts := sample.feature(11)
	var secondary := minf(contacts.x,contacts.y)
	var next := _sample(sample.rows,sample.frame+1.,11)
	# Blend as the second foot accepts weight if the capsule is already
	# outpacing this source. Continuing to the nominal end would drag
	# the planted leg behind the source pose during the opposite swing.
	if (maxf(contacts.x,contacts.y) > FootPlacement.PLANT_CONTACT
			and secondary > .5 and secondary >= minf(next.x,next.y)
			and speeds[0].length() > sample.feature(15).slide(Vector3.UP).length()):
		return 0 if contacts.x < contacts.y else 1
	return -1

# Evaluate just the FK chains that reach the soles. Blending local rotations
# preserves the arc of the ball during toe-off as the outgoing stride fades.
func _slide_leg_pose(sample: Playback.Sample, cursor: float, age: float,
		locals: Array[Transform3D], blending: bool) -> void:
	cursor = fposmod(cursor, sample.end) if sample.cyclic else minf(cursor, sample.end)
	var a := int(cursor)*sample.stride
	var b := mini(int(cursor)+1,sample.end)*sample.stride
	var t := cursor-int(cursor)
	var yaw := _sample(sample.rows,cursor,0).x
	var root := Quaternion(Vector3.UP,sample.warp*.5-yaw)*sample.rotation(a).slerp(sample.rotation(b),t)
	for slot in _slide_bones.size():
		var offset := _slide_bones[slot]*Bank.CHANNELS
		var point := sample.point(a+offset).lerp(sample.point(b+offset),t)
		var rotation := sample.rotation(a+offset).slerp(sample.rotation(b+offset),t)
		if _slide_parents[slot] < 0:
			point = root*point
			rotation = root*rotation
		if blending:
			var weight := sample.weight_at(age,SLIDE_CHAIN[slot])
			var previous := locals[slot].basis.get_rotation_quaternion()
			point = locals[slot].origin.lerp(point,weight)
			if sample.profiled:
				if previous.dot(rotation) < 0.:
					rotation = -rotation
				rotation = (previous*(1.-weight)+rotation*weight).normalized()
			else:
				rotation = previous.slerp(rotation,weight)
		locals[slot] = Transform3D(Basis(rotation),point)

func _slide_risk(sample: Playback.Sample, path: PackedVector3Array, outgoing: Array,
		previous: PackedVector3Array, hip: float, dt: float) -> Vector2:
	var risk := Vector2.ZERO
	for tick in path.size():
		var locals: Array[Transform3D] = outgoing[tick].duplicate()
		_slide_leg_pose(sample,sample.frame+tick*dt*Bank.FPS,(tick+1)*dt,locals,true)
		risk.y = maxf(risk.y,absf(locals[0].origin.y-hip))
		hip = locals[0].origin.y
		for side in 2:
			var index: int = SLIDE_SOLES[side]
			var sole := locals[index]
			var parent := _slide_parents[index]
			while parent >= 0:
				sole = locals[parent]*sole
				parent = _slide_parents[parent]
			var point := sole.origin.rotated(Vector3.UP,PI)+path[tick]
			var height := maxf(point.y,previous[side].y)
			var support := 1.-smoothstep(.5*FootPlacement.PLANT_HEIGHT,FootPlacement.PLANT_HEIGHT,height)
			risk.x = maxf(risk.x,support*(point-previous[side]).slide(Vector3.UP).length())
			previous[side] = point
	return risk

func adjust_slide_entry_fade(player: Playback, remaining: float, dt: float) -> void:
	var entry := player.current
	var base_fade := entry.fade
	if player.layers.size() < 2 or _history.size() < 2 or dt <= 0.:
		return
	if _slide_bones.is_empty():
		var bones := PackedInt32Array()
		var parents := PackedInt32Array()
		for name in SLIDE_CHAIN:
			var bone := bank.bones.find(String(name))
			if bone < 0:
				return
			var parent := player.rig.get_bone_parent(player.slots[bone])
			parents.append(bones.find(player.slots.find(parent)))
			bones.append(bone)
		_slide_bones = bones
		_slide_parents = parents
	var speed := speeds[0].length()
	var course := speeds[0].normalized()
	var drag := maxf(0.,speed-motor.crouch)/remaining
	var path := PackedVector3Array([Vector3.ZERO])
	# Include the first steps past the end of the fade so the correction
	# cannot just postpone the low-foot sweep.
	var ticks := ceili(SLIDE_MAX_BLEND/dt)+2
	var outgoing := []
	for tick in range(ticks+1):
		if tick > 0:
			path.append(path[-1]+course*maxf(0.,speed-drag*dt*tick)*dt)
		var locals: Array[Transform3D] = []
		locals.resize(_slide_bones.size())
		var elapsed := (tick+1)*dt
		for i in range(player.layers.size()-1):
			var layer := player.layers[i]
			_slide_leg_pose(layer,layer.frame+elapsed*layer.rate*Bank.FPS,layer.age+elapsed,locals,i>0)
		outgoing.append(locals)
	var last_capsule := reference.basis.transposed()*(_history[-2]-reference.origin)
	var soles := PackedVector3Array()
	for index in SLIDE_SOLES:
		var point := player.rig.get_bone_global_pose(player.slots[_slide_bones[index]]).origin
		soles.append(last_capsule+point.rotated(Vector3.UP,PI))
	# Preserve the recorded descent velocity when a longer fade holds the
	# outgoing torso higher at the beginning of the slide.
	var hip_limit := 0.
	var last_frame := mini(entry.end,ceili(entry.frame+ticks*Bank.FPS*dt))
	for i in range(int(entry.frame),last_frame):
		var change := entry.rows[(i+1)*Bank.WIDTH+9].y-entry.rows[i*Bank.WIDTH+9].y
		hip_limit = maxf(hip_limit,absf(change)*Bank.FPS*dt*1.15)
	var travel_per_tick := speed*dt
	var best := INF
	var best_fade := base_fade
	for extra in range(ceili((SLIDE_MAX_BLEND-base_fade)/dt)+1):
		entry.fade = minf(base_fade+extra*dt,SLIDE_MAX_BLEND)
		var risk := _slide_risk(entry,path,outgoing,soles.duplicate(),player.pose[9].y,dt)
		if extra == 0 or (risk.x < best and risk.y <= hip_limit):
			best = risk.x
			best_fade = entry.fade
		if best <= travel_per_tick:
			break
	entry.fade = best_fade

# Keep a short tail available to finish the blend after a match.
func choose(keys: PackedStringArray, first := 0, last := 2147483647, tail := 17, support := -1) -> void:
	candidates = 0
	count += 1
	var best := INF
	result = ""
	var has_support := false
	for key in keys:
		var rows: PackedVector3Array = bank.features[key]
		var end := mini(bank.count(key)-1-tail,last)
		for index in range(first,end+1):
			candidates += 1
			var k := index*Bank.WIDTH
			# Preserve the new support during a weight transfer. Retain the
			# usual pose ranking as a fallback if this group has no such phase.
			var matches_support := support >= 0 and rows[k+11][support] > FootPlacement.PLANT_CONTACT
			if matches_support and not has_support:
				best = INF
				has_support = true
			elif has_support and not matches_support:
				continue
			var cost := _cost(rows,k,best)
			if cost < best:
				best = cost
				result = key
				frame = index
	best_cost = best
	assert(result != "", "Empty pose search window")

# Compare the continuation with other samples of the current gait. Preserve
# continuity on minor trajectory changes and at a clean loop seam.
func improve(key: String, cursor: int, candidates_in: PackedStringArray) -> bool:
	var rows: PackedVector3Array = bank.features[key]
	var cost := _cost(rows,cursor*Bank.WIDTH,INF)
	if cost<.35: return false
	choose(candidates_in)
	if result==key and absi(frame-cursor)<9: return false
	return best_cost+.28<cost*.67
