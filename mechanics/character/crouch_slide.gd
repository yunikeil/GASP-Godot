extends RefCounted

# A press spends existing ground speed. Holding crouch can never retrigger it.
var dynamics: Resource
var active := false
var reference_speed := 7.1
var slide_min_speed := 3.8
var slide_duration := .72
var age := 0.
var remaining := 0.
var weight := 0.
var _held := false
var _drag := 0.

func reset() -> void:
	active = false
	_held = false
	weight = 0.
	age = 0.
	remaining = 0.

func update(actor, held: bool, jump: bool, dt: float) -> void:
	var pressed := held and not _held
	_held = held
	if not active and not pressed:
		return
	if jump or not actor.is_on_floor():
		active = false
		weight = 0.
		return
	var speed: float = actor.velocity.slide(Vector3.UP).length()
	if active and dynamics and dynamics.slide_should_end(speed):
		active = false
		remaining = 0.
		weight = 0.
		return
	if not active:
		var too_slow: bool = not dynamics.slide_may_start(speed) if dynamics else speed < maxf(slide_min_speed,maxf(actor.walk_speed,actor.crouch_speed)+.35)
		if actor.capsule.height < actor.standing_height or actor.crouch_drop <= 0. or actor.focus_weight>0. or too_slow:
			return
		var pace := smoothstep(slide_min_speed,maxf(slide_min_speed+.1,reference_speed),speed)
		remaining = maxf(.55,slide_duration) * lerpf(.70,1.,pace)
		_drag = (speed-actor.crouch_speed) / remaining
		age = 0.
		active = true
	# A wall can shorten the slide. Recover in place rather than pushing
	# against the obstacle or snapping directly to the standing pose.
	if dynamics: remaining = maxf(.08,(speed-2.)/5.)+dt
	if speed < .1 or actor.is_on_wall():
		remaining = minf(remaining,.17)
	age += dt
	remaining = maxf(0.,remaining-dt)
	weight = smoothstep(.015,.255,age)*smoothstep(0.,.235,remaining)
	active = remaining > 0.

func move(flat: Vector3, direction: Vector3, dt: float) -> Vector3:
	# Leave projection onto walls to move_and_slide. Never add velocity
	# when input is released, the player turns, or a collision slows us.
	if not direction.is_zero_approx() and not flat.is_zero_approx():
		var turn := flat.signed_angle_to(direction,Vector3.UP)
		flat = flat.rotated(Vector3.UP,clampf(turn,-.78*dt,.78*dt))
	return flat.move_toward(Vector3.ZERO,_drag*dt)
