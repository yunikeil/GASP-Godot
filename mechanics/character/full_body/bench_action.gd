extends RefCounted

# A slot lives on the bench, the motion and its state belong to one user.
const Bank = preload("bank.gd")
const Clips = preload("interactions.res")
enum Phase { FREE, APPROACH, SEATED, LEAVE }
var phase := Phase.FREE
var slot: Marker3D
var _from: Vector3
var _delta: Vector3
var _angle: float
var _warp: float
var _complete: float
var _body: PhysicsBody3D
var _previous: Vector3
var _exit_requested := false
var _entry := 0

func enter(actor: CharacterBody3D, controller, point: Marker3D, entries: Dictionary) -> bool:
	if phase!=Phase.FREE or point.get_meta("occupied",false): return false
	var local := point.to_local(actor.global_position)
	var bearing := rad_to_deg(atan2(local.x,-local.z))
	var side := "L" if bearing>0. else "R"
	var prefix := "F"
	if absf(bearing)>120.: prefix = "B"+side
	elif absf(bearing)>55.: prefix = side+"_090"
	var cost := INF
	var key := ""
	for name in entries:
		if not name.begins_with("bench_into_"+prefix+"_"): continue
		var candidate: Array = entries[name].path
		for i in candidate.size():
			var d := Vector2(local.x,local.z).distance_squared_to(Vector2(candidate[i][0],candidate[i][1]))
			if d < cost:
				cost = d
				_entry = i
				key = name
	if key=="": return false
	slot = point
	slot.set_meta("occupied",true)
	_body = slot.get_parent()
	actor.add_collision_exception_with(_body)
	_from = actor.global_position
	_previous = _from
	_warp = entries[key].warp
	_complete = entries[key].complete
	phase = Phase.APPROACH
	_exit_requested = false
	controller.player.play(key,_entry,.2,false,false,Clips)
	_delta = _from-_position(controller.player.current.origin())
	_angle = angle_difference(slot.global_rotation.y+controller.player.current.yaw,controller.yaw)
	return true

func leave():
	if phase!=Phase.FREE: _exit_requested = true

func cancel(actor: CharacterBody3D) -> void:
	if is_instance_valid(_body): actor.remove_collision_exception_with(_body)
	if is_instance_valid(slot): slot.set_meta("occupied",false)
	phase = Phase.FREE
	slot = null
	_body = null

func _position(root: Vector3) -> Vector3:
	return slot.to_global(Vector3(-root.x,root.y,-root.z))

func advance(dt: float, actor: CharacterBody3D, c, moving: bool, running: bool) -> bool:
	if phase == Phase.FREE: return false
	if actor.global_position.distance_to(_previous)>.6 or not is_instance_valid(slot):
		cancel(actor)
		c.state = ""
		return false
	var p = c.player
	if phase == Phase.SEATED and _exit_requested:
		phase = Phase.LEAVE
		var kind := ("run" if running else "walk") if moving else "stand"
		p.play("bench_out_to_"+kind,0.,.20,false,false,Clips)
		_complete = 100.2 if not moving else 69.
	p.evaluate(dt)
	var clip = p.current
	var amount := 1.-smoothstep(_entry,_warp,clip.frame) if phase==Phase.APPROACH else 0.
	var target: Vector3 = _position(clip.origin())+amount*_delta
	c.yaw = slot.global_rotation.y+clip.yaw+amount*_angle
	actor.global_rotation.y = c.yaw
	actor.velocity = (target-actor.global_position)/dt
	actor.move_and_slide()
	c.origin = actor.global_position
	_previous = actor.global_position
	c.state = "Bench"
	c.group = "SmartObject"
	if target.distance_to(c.origin)>.35:
		cancel(actor)
		c.resume_motion(c.origin,Vector3.ZERO)
		return false
	if phase==Phase.APPROACH and clip.frame>=_complete:
		phase = Phase.SEATED
		p.play("bench_idle_loop",0.,.25,true,false,Clips)
	elif phase==Phase.LEAVE and clip.frame>=minf(clip.end,_complete):
		cancel(actor)
		actor.velocity = actor.velocity.slide(Vector3.UP)
		actor.apply_floor_snap()
		c.resume_motion(actor.global_position,actor.velocity)
		return false
	return true
