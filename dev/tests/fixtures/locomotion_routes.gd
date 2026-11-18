extends RefCounted

# Both drivers replay these commands in the same 60 Hz simulation. UE recording
# frame numbers include the 146-tick preroll before the first sampled command.
const FIRST := 146
const MAIN := 1006
const TURNS := 816

static func apply_reference(n: int, cmd, body) -> void:
	cmd.axis = Vector2.ZERO
	if n <= 380 or (n >= 656 and n <= 755) or (n >= 947 and n <= 1085):
		cmd.axis = Vector2.UP
	elif n <= 450:
		cmd.axis = Vector2.LEFT
	elif n <= 565:
		cmd.axis = Vector2.RIGHT
	cmd.sprint = n >= 256 and n <= 620
	body.normal_run = n >= 621
	cmd.jump = n == 791
	cmd.crouch = n >= 896

# Return whether the orbit is panning continuously, excluding the snap turn.
static func steering(phase: int, cmd, walker, mirror := false) -> bool:
	var side := -1. if mirror else 1.
	cmd.sprint = phase < 648
	cmd.axis = Vector2.UP
	var rate := 0.
	if phase >= 90 and phase < 178:
		rate = 145.
	elif phase >= 178 and phase < 250:
		rate = -215.
	elif phase >= 283 and phase < 439:
		var step := phase - 283
		if step % 39 < 23:
			cmd.axis = Vector2(-side if step % 78 < 39 else side, -1.)
	elif phase >= 439 and phase < 583:
		cmd.axis = Vector2(-side if (phase - 439) % 72 < 36 else side, 0.)
	elif phase == 583:
		walker.traveller.orbit.rotate_by(Vector2(2.48 * side, 0.))
	elif phase >= 648 and phase < 744:
		rate = 155.
	elif phase >= 744:
		cmd.axis = Vector2.ZERO
	if rate:
		walker.traveller.orbit.rotate_by(Vector2(deg_to_rad(rate * side) / 60., 0.))
	return rate != 0.
