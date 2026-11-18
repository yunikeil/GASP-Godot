extends RefCounted

const Bank = preload("bank.gd")
const Controller = preload("controller.gd")
const Sample = preload("playback.gd").Sample
const Probe = preload("../ledge_probe.gd")
var probe := Probe.new()
var bank: Bank
var active := false
var catching := false
var finished := false
var _ignored: PhysicsBody3D
var _clip: Sample
var _first: int
var _last: float
var _grip: float
var _start: Vector3
var _offset: Vector3
var _back_offset: Vector3
var _end_offset: Vector3
var _edge_y: float
var _yaw: float
var _initial_yaw: float
var _visual: Vector3
var _last_position: Vector3
var _reference_z: float

func _init(data: Bank):
	bank = data

const Chooser = preload("traversal_cmc.json")
const HISTORY_TIME := .4
var _row: Dictionary
var _history_time := 0.
var _history_times: Array[float] = []
var _history_roots: Array[Vector3] = []
var _left := Vector3.ZERO
var _right := Vector3.ZERO
var _left_velocity := Vector3.ZERO
var _right_velocity := Vector3.ZERO

func _within(value: float, limits: Array) -> bool:
	return value >= limits[0] and value <= limits[1]

func _remember_pose(c: Controller, point: Vector3, dt: float) -> void:
	var pose := c.player.pose
	if not c.origin.is_equal_approx(point):
		_history_times.clear()
		_history_roots.clear()
	_history_time += dt
	if not _history_times.is_empty():
		_left_velocity = (pose[5]-_left)/dt
		_right_velocity = (pose[7]-_right)/dt
	else:
		_left_velocity = Vector3.ZERO
		_right_velocity = Vector3.ZERO
	_left = pose[5]
	_right = pose[7]
	_history_times.append(_history_time)
	_history_roots.append(point)
	while _history_times.size() > 2 and _history_times[1] <= _history_time-HISTORY_TIME:
		_history_times.pop_front()
		_history_roots.pop_front()

func _past_position() -> Vector3:
	var time := _history_time-HISTORY_TIME
	if time <= _history_times[0]:
		return _history_roots[0]
	return _history_roots[0].lerp(_history_roots[1], inverse_lerp(_history_times[0],_history_times[1],time))

func _choose(c: Controller, point: Vector3, velocity: Vector3) -> bool:
	var local := Basis(Vector3.UP,c.yaw).transposed()
	var past := local*(_past_position()-point)
	var movement := local*velocity
	var target := local*(probe.edge-point)
	var heading := local*(-probe.forward).cross(Vector3.UP)
	var feet := _left-_right
	var feet_velocity := _left_velocity-_right_velocity
	var query := PackedFloat32Array([
		past.x,past.z,movement.x,movement.z,target.x,target.y,target.z,
		heading.x,heading.y,heading.z,feet.x,feet.y,feet.z,
		feet_velocity.x,feet_velocity.y,feet_velocity.z,_left_velocity.y,_right_velocity.y,
	])
	var database: Dictionary = Chooser.data[probe.kind]
	var weights: Array = database.weights
	var speed := velocity.length()
	var best := INF
	_row = {}
	for row in database.rows:
		if row.air != catching or not _within(probe.height,row.ObstacleHeight): continue
		if not _within(speed,row.Speed): continue
		if row.has("ObstacleDepth") and not _within(probe.depth,row.ObstacleDepth): continue
		if not bank.features.has(row.key): continue
		for i in row.poses.size():
			var features: Array = row.poses[i]
			var cost := 0.
			for j in query.size():
				var delta: float = query[j]-features[j]
				cost += weights[j]*delta*delta
			if cost < best:
				best = cost
				_row = row
				_first = int(row.first_pose)+i
	if _row.is_empty():
		return false
	# Retain the existing handoff across a stationary approach. The target
	# features share the same attach transform until root travel begins.
	var poses: Array = _row.poses
	var index := _first-int(_row.first_pose)
	var attach: Array = poses[index].slice(4,10)
	while index+1<poses.size() and poses[index+1].slice(4,10)==attach:
		index += 1
	_first = int(_row.first_pose)+index
	return true

func _root(i: int) -> Vector3:
	return _clip.point(i*_clip.stride)

func _root_at(frame: float) -> Vector3:
	return _root(floori(frame)).lerp(_root(ceili(frame)),fmod(frame,1.))

func _begin(w: CharacterBody3D, c: Controller) -> void:
	var key: String = _row.key
	c.player.play(key,_first,.115,false,false,bank)
	_clip = c.player.current
	_initial_yaw = c.yaw
	_yaw = atan2(-probe.forward.x,-probe.forward.z)
	w.global_rotation.y = _yaw
	_start = w.global_position
	_last_position = _start
	_reference_z = _row.anchor[2]
	_edge_y = _row.anchor[1]
	_grip = _row.FrontLedge[1]
	_last = minf(_row.exit,_clip.end)
	# CMC PerformTraversalAction uses Flying and IgnoreComponentWhenMoving.
	# Each course block owns a separate body. Keep all other contacts active.
	if not w.get_collision_exceptions().has(probe.obstacle):
		_ignored = probe.obstacle
		w.add_collision_exception_with(_ignored)
	_offset = _start-_map(_root(_first))
	_back_offset = Vector3.ZERO
	_end_offset = Vector3.ZERO
	var back := probe.edge+probe.forward*probe.depth
	if _row.has("BackLedge"):
		_back_offset = back-_map(_root_at(_row.BackLedge[1]))
	if _row.has("BackFloor") and is_finite(probe.landing):
		var floor_point: Vector3 = back+probe.forward*_row.step+Vector3.UP*probe.landing
		_end_offset = floor_point-_map(_root_at(_row.BackFloor[1]))-_back_offset
	c.state = "Catch" if catching else ("Climb" if key.begins_with("Climb") else probe.kind)
	c.group = "Traversal"
	active = true
	finished = false

func _map(root: Vector3) -> Vector3:
	return probe.edge + probe.forward*(root.z-_reference_z) + Vector3.UP*(root.y-_edge_y) - probe.forward.cross(Vector3.UP)*root.x

func _restore_contact(w: CharacterBody3D) -> void:
	if is_instance_valid(_ignored):
		w.remove_collision_exception_with(_ignored)
	_ignored = null

func move(dt: float, w, c: Controller, direction: Vector3, jump: bool, low: bool) -> bool:
	_remember_pose(c,w.global_position,dt)
	if active and w.global_position.distance_to(_last_position)>.6:
		active = false
		_restore_contact(w)
		finished = false
		c.state = ""
	if active and finished:
		active = false
		finished = false
		c.resume_motion(w.global_position,w.velocity.slide(Vector3.UP))
	if not active:
		if low or w.crouch_slide.active or not jump: return false
		catching = not w.is_on_floor()
		var forward: Vector3 = -w.global_basis.z
		var flat: Vector3 = w.get_real_velocity().slide(Vector3.UP) if w.is_on_wall() else w.velocity.slide(Vector3.UP)
		var reach := .75 if catching else lerpf(.75,3.50,clampf(flat.dot(forward)/5.,0.,1.))
		if not probe.find(w,w.capsule,forward,reach,catching): return false
		if not _choose(c,w.global_position,flat): return false
		_begin(w,c)
	# The montage notify can release as soon as movement input arrives.
	if not _row.needs_input or not direction.is_zero_approx():
		_last = maxf(_clip.frame,minf(_last,_row.release))
	else:
		_last = minf(_row.exit,_clip.end)
	var phase := minf(_last,_clip.frame+dt*Bank.FPS)
	c.player.evaluate(dt,phase)
	c.yaw = lerp_angle(_initial_yaw,_yaw,smoothstep(0.,.15,_clip.age))
	var raw := _clip.origin()
	_visual = _map(raw)
	# Scale the recorded approach into the remaining distance to the warp
	# target. A catch starts during free fall, with large vertical root deltas.
	if phase < _grip:
		var start := _root(_first)
		var stop := _root_at(_grip)
		var weight := smoothstep(_first,_grip,phase)
		var along := clampf(inverse_lerp(start.z,stop.z,raw.z),0.,1.) if absf(stop.z-start.z)>.001 else weight
		var up := clampf(inverse_lerp(start.y,stop.y,raw.y),0.,1.) if absf(stop.y-start.y)>.001 else weight
		_visual += _offset.slide(Vector3.UP)*(1.-along)+Vector3.UP*_offset.y*(1.-up)
	if not _back_offset.is_zero_approx():
		_visual += _back_offset*smoothstep(_row.BackLedge[0],_row.BackLedge[1],phase)
	if not _end_offset.is_zero_approx():
		_visual += _end_offset*smoothstep(_row.BackFloor[0],_row.BackFloor[1],phase)
	w.velocity = (_visual-w.global_position)/dt
	w.move_and_slide()
	_last_position = w.global_position
	c.origin = _last_position
	finished = phase >= _last or _last_position.distance_to(_visual)>.22
	if finished:
		_restore_contact(w)
		var last := maxi(1,mini(_clip.end,ceili(phase)))
		w.velocity = (_map(_root(last))-_map(_root(last-1)))*Bank.FPS if phase >= _last else Vector3.ZERO
		if probe.kind != "Vault":
			w.velocity.y = 0.
			w.apply_floor_snap()
	return true
