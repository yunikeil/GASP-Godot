extends RefCounted

const Bank = preload("bank.gd")
const Search = preload("search.gd")
const Playback = preload("playback.gd")
const LeanProfile = preload("lean_profile.gd")
const AirLook = preload("air_look.gd")
var air_look: AirLook
const SLIDE_ENTRY_FADE := .105
const SLIDE_SEATED_FRAME := 30.
const LAND_TRANSFER_FADE := .15
const TURN_TRIGGER := 50. * PI / 180.
const STOP_SETTLE := .20
const SHORT_PUSH := .23
var bank: Bank
var motor: Resource
var search: Search
var player: Playback
var state := ""
var group := ""
var yaw := 0.
var lean := 0.
var lean_layer: LeanProfile.Driver
var _previous_velocity := Vector3.ZERO
var _last_travel := Vector3.ZERO
var origin := Vector3.ZERO
var _point := Vector3.ZERO
var _last_speed := 0.
var _last_input := Vector3.ZERO
var _sweep := 0.
var _constrained := false
var _cooldown := 0.
var _requery := 0.
var _hold := 0.
var strafe_limit := 0.
var _sector := ""
var _pan_rate := 0.
var _was_strafing := false
var _facing_offset := 0.
var _offset_speed := 0.
var _strafe_take_sector := ""
var _gait := ""
var _low := false
var _impact_speed := 0.
var _off_edge := false
var _jump_style := ""
var landing_transfer := false
var _takeoff := 0.
var _stand_jump_apex := 0.
var _target := 0.
var _turn_goal := 0.
var _steering_velocity: Dictionary[int, float] = {}

func _init(data: Bank, rig: Skeleton3D, dynamics: Resource):
	motor = dynamics
	bank = data
	search = Search.new(data,motor)
	player = Playback.new(data,rig)
	air_look = AirLook.new(rig)

func _play(mode: String, key: String, first := 0., fade := .15, loop := false) -> void:
	var transfer := landing_transfer and mode in ["Start", "Pivot", "Stop", "Loop"]
	state = mode
	# Get_MMBlendTime and the sample's FastFeet+Root weight profile.
	# Slides use the separate explicit montage timings.
	var profiled := mode not in ["Slide","SlideIn","Recover"]
	if profiled:
		if transfer:
			fade = LAND_TRANSFER_FADE
		elif mode == "Turn":
			fade = .16
		elif mode != "Idle":
			fade = .15 if mode=="Launch" else (.20 if mode=="Land" else Search.GROUND_BLEND)
	player.play(key,first,fade,loop,profiled)
	# A pivot continues an already moving stride. Accumulate its first
	# interval of root movement in the same tick as the new command.
	player.current.advance_on_entry = mode == "Pivot"

func _select(mode: String, label: String, prefix: String, first := 0, last := 2147483647, fade := .15) -> void:
	group = label
	var keys := PackedStringArray()
	for key in bank.groups[label]:
		if key.begins_with(prefix) and (mode!="Loop" or key==prefix):
			keys.append(key)
	if keys.is_empty():
		keys = bank.groups[label]
	search.choose(keys,first,last)
	if landing_transfer and mode == "Start" and "_Reface_" in search.result and search.result.ends_with("_180"):
		# Touchdown already supplied the initial weight shift. Enter when
		# root rotation starts, which differs between left and right takes.
		var rows: PackedVector3Array = bank.features[search.result]
		var end := bank.count(search.result) - 1
		var arc := absf(rows[end*Bank.WIDTH].x - rows[0].x)
		while search.frame < end and absf(rows[search.frame*Bank.WIDTH].x-rows[0].x) < .1*arc:
			search.frame += 1
	_play(mode,search.result,search.frame,fade,mode=="Loop")

func _strafe_variants(sector: String) -> Array[String]:
	match sector:
		"LL": return ["LL","LR"]
		"RL": return ["RL","RR"]
		_: return [sector]

func _strafe_choose(pace: String, action: String, sector: String, last: int) -> bool:
	var best := INF
	var stopping := action == "Stop"
	var trajectory_weight := 5. if stopping else 1.
	search.result = ""
	search.candidates = 0
	search.count += 1
	for variant in _strafe_variants(sector):
		for foot in ["Lfoot","Rfoot"]:
			var key := "%s_%s_%s_%s" % [pace,action,variant,foot]
			if not bank.features.has(key): continue
			var rows: PackedVector3Array = bank.features[key]
			for i in range(mini(last,bank.count(key)-18)+1):
				var k := i*Bank.WIDTH
				search.candidates += 1
				# PSS_Default and PSS_Stop weight the same underlying channels
				# differently. Mean deviations come from the dense source bank.
				var trajectory := 23.15*(rows[k+1]-search.query[1]).slide(Vector3.UP).length_squared()
				trajectory += 1.73*(rows[k+2]-search.query[2]).slide(Vector3.UP).length_squared()
				trajectory += .50*(rows[k+3]-search.query[3]).slide(Vector3.UP).length_squared()
				trajectory += 1677.8*(1.-cos(rows[k+2].y-search.query[2].y))
				trajectory += 628.3*(1.-cos(rows[k+3].y-search.query[3].y))
				trajectory += .19*(rows[k+16]-search.speeds[1]).slide(Vector3.UP).length_squared()
				var present := .19*(rows[k+15]-search.speeds[0]).slide(Vector3.UP).length_squared()
				if stopping:
					present += 1.31*rows[k+15].normalized().distance_squared_to(search.speeds[0].normalized())
				else:
					trajectory += 1.97*rows[k+17].normalized().distance_squared_to(search.speeds[2].normalized())
				var cost := trajectory_weight*trajectory+present*(10. if stopping else 1.)
				if not search.pose.is_empty():
					var feet := (search.pose[5]-search.pose[7])-(rows[k+5]-rows[k+7])
					cost += 3.55*feet.length_squared()
					for channel in [5,7]:
						var measured := search.pose[channel+1].y
						var sampled := search._relative_foot_speed(rows,i,channel).y
						cost += 1.29*pow(measured-sampled,2.)
				if cost < best:
					best = cost
					search.result = key
					search.frame = i
	search.best_cost = best
	if stopping and not search.result.is_empty():
		# Keep the matched support foot. Some takes contain a full stride
		# before braking. Enter where the remaining travel over the next
		# .35 s matches the capsule, rather than playing the approach.
		var rows: PackedVector3Array = bank.features[search.result]
		var distance := search.query[2].slide(Vector3.UP).length()
		var end := bank.count(search.result)-1
		while search.frame < end:
			var ahead := rows[int(search.frame)*Bank.WIDTH+2].slide(Vector3.UP).length()
			if ahead <= distance or ahead < .01: break
			search.frame += 1
	return not search.result.is_empty()

# Eight authored approach directions from the CMC strafe database. Keep
# heading independent from velocity, including when braking to a stop.
func _strafe(speed: float, goal: Vector3, low: bool) -> bool:
	if strafe_limit<=0. or state in ["Slide","SlideIn","Recover","RecoverGrounded"]:
		_sector = ""
		_strafe_take_sector = ""
		return false
	var pace := "Crouch" if low else ("Run" if strafe_limit>motor.walk else "Walk")
	var label := "Crouch_Walk" if low else "Stand_"+pace
	var clip := player.current
	if goal.is_zero_approx():
		if _sector.is_empty(): return false
		if state=="Stop" and clip.age<_hold and absf(angle_difference(yaw,_target))<TURN_TRIGGER: return true
		if state!="Stop" and maxf(speed,_last_speed)>.1 and _strafe_choose(_gait,"Stop",_sector,12):
			group = ("Crouch_Walk" if _gait=="Crouch" else "Stand_"+_gait)+"_Stops"
			_play("Stop",search.result,search.frame)
			_hold = speed/motor.braking + STOP_SETTLE
			return true
		_sector = ""
		return false
	var local := goal.rotated(Vector3.UP,-_target)
	var index := posmod(roundi(atan2(local.x,-local.z)*4./PI),8)
	var sector: String = ["F","FR","RL","BR","B","BL","LL","FL"][index]
	# W stays in the forward sector throughout a camera reversal. Match the
	# change of course in world space before considering a local strafe loop.
	if sector == "F" and not _constrained:
		var turning := absf(angle_difference(yaw,_target)) > 1.07
		if state == "Pivot" or (turning and (_sector == "F" or state in ["Idle","Turn","Stance"])):
			_sector = "F"
			return false
	var starting := state in ["","Idle","Stance","Turn"] or (state=="Stop" and speed<.65)
	var changed := _gait!=pace or _sector!=sector
	_low = low
	_gait = pace
	_sector = sector
	if starting and _strafe_choose(pace,"Start",sector,5):
		_strafe_take_sector = search.result.get_slice("_",2)
		group = label+"_Starts"
		_play("Start",search.result,search.frame)
		return true
	if not changed and (state=="Loop" or (state=="Start" and clip.frame<clip.end-5)):
		return true
	var variants: Array[String]
	if changed or _strafe_take_sector.is_empty():
		variants = _strafe_variants(sector)
	else:
		variants.append(_strafe_take_sector)
	var loops := PackedStringArray()
	for variant in variants:
		var key := pace+"_Loop_"+variant
		if bank.features.has(key): loops.append(key)
	if loops.is_empty(): return false
	group = label+"_Loops"
	search.choose(loops)
	_strafe_take_sector = search.result.get_slice("_",2)
	_play("Loop",search.result,search.frame,.15,true)
	return true

func _idle(low: bool, fade := Search.GROUND_BLEND) -> void:
	group = "Crouch_Idles" if low else "Stand_Idles"
	_play("Idle","Crouch_Idle_Loop" if low else "Stand_Idle_Loop",0.,fade,true)

func _ground(speed: float, goal: Vector3, low: bool, recovery_support := -1) -> void:
	var moving := goal.length_squared()>.01
	var error := angle_difference(yaw,_target)
	var pace := "Crouch" if low else ("Sprint" if goal.length()>motor.run+.1 else ("Run" if goal.length()>motor.walk+.1 else "Walk"))
	var label := "Crouch_Walk" if low else "Stand_"+pace
	var clip := player.current
	var age := clip.age if clip else 0.
	var changed := low != _low
	_low = low
	if not moving:
		if state=="Land" and age<.72 and _jump_style=="Stand": return
		if state=="Stop" and changed and age<.30:
			_low = not low
			return
		if state=="Stop" and age < _hold and not changed and (speed>.1 or absf(error)<TURN_TRIGGER): return
		if state=="Turn" and age < _hold and not changed:
			if strafe_limit>0.:
				# Follow the camera during the recorded step, within the clip's
				# steering range. A wider pan needs another supporting foot.
				var arc := clip.rows[clip.end*Bank.WIDTH].x - clip.rows[0].x
				var progress := clip.yaw - clip.rows[0].x
				var demand := clampf((progress + error)/arc,.5,1.5)
				_turn_goal = yaw + arc*demand - progress
			return
		if state=="Stance" and clip.frame < clip.end-6 and not changed:
			if age < Search.GROUND_BLEND or absf(error)<TURN_TRIGGER: return
		if state not in ["Stop","Turn","Stance","Idle",""] and maxf(speed,_last_speed)>.42:
			var gait := "Crouch_Walk" if low or _gait=="Crouch" else ("Stand_Sprint" if _last_speed>5.5 else ("Stand_Run" if _last_speed>3.7 else "Stand_Walk"))
			group = gait + "_Stops"
			var stop := ("Crouch" if gait == "Crouch_Walk" else gait.trim_prefix("Stand_")) + "_Stop_F_"
			var fade := LAND_TRANSFER_FADE if landing_transfer else Search.GROUND_BLEND
			if search.choose_maneuver(bank.groups[group], stop, false, player.layers, fade):
				_play("Stop", search.result, search.frame, Search.GROUND_BLEND)
			else:
				_select("Stop", group, stop)
			_low = gait=="Crouch_Walk"
			_hold = (player.current.end-6-player.current.frame)/Bank.FPS
			return
		if changed and state!="":
			_play("Stance","Transition_Stand_to_Crouch" if low else "Transition_Crouch_to_Stand")
			return
		if absf(error)>=TURN_TRIGGER and _cooldown<=0.:
			var turn := "Crouch_TurnInPlace" if low else "Stand_TurnInPlace"
			# Use the recorded side even around the +/-180 degree seam.
			var side := "_L" if error>0. else "_R"
			var expected := minf(PI,absf(error)+clampf(signf(error)*_pan_rate*.18,0.,PI*.33))
			var best := INF
			var key := ""
			for candidate in bank.groups[turn]:
				if not candidate.ends_with(side): continue
				var rows: PackedVector3Array = bank.features[candidate]
				var arc := rows[(bank.count(candidate)-1)*Bank.WIDTH].x-rows[0].x
				var gap := absf(absf(arc)-expected)
				if gap < best:
					best = gap
					key = candidate
			group = turn
			_play("Turn",key)
			_hold = clampf(expected/3.3+.21,.55,1.12)
			_turn_goal = _target
			_cooldown = _hold+.03
			return
		if state!="Idle" or changed or not clip.key.begins_with("Crouch" if low else "Stand"):
			_idle(low)
		return

	# A landing is a continuation only while the recorded stride agrees
	# with the new command. A stationary landing has no outgoing step.
	var landing_start := landing_transfer and state == "Stop" and speed <= 1.1
	if state == "Land":
		var stationary := clip.key.begins_with("Jump_F_Land_Stand_")
		var redirect := absf(error) > 1.07 or _previous_velocity.dot(goal) < 0.
		var continuing := clip.key.begins_with("Jump_F_Land_" + pace + "_")
		if continuing and not redirect and not changed and age < .52:
			return
		landing_start = speed <= 1.1 or (stationary and speed < motor.walk) or (not redirect and speed < goal.length() * .65)
	# Revisit the pivot database if an ongoing corner becomes a reversal.
	var arc := search.trajectory_turn
	var extending := state == "Pivot" and age < Search.GROUND_BLEND and "_090_" in clip.key \
			and absf(arc) > .75 * PI and absf(angle_difference(_turn_goal, _target)) >= .8
	if state=="Pivot" and age < _hold and not changed and _gait==pace and not extending:
		if absf(angle_difference(_turn_goal, _target)) < .8:
			return
		# Let the current support finish the blend while a new turn is
		# pending. Selecting a loop here inserts a third, mismatched phase.
		if _cooldown > 0. and absf(error) > 1.07:
			return
	# Don't replace the ongoing reorientation with a second turn merely
	# because the capsule has reached pivot speed during the first step.
	var refacing := landing_transfer and state == "Start" and "_Reface_" in clip.key and absf(angle_difference(_turn_goal,_target)) < .8
	if absf(error)>1.07 and not refacing and (_cooldown<=0. or extending) and speed>1.1 and _last_speed>1.1 and state not in ["Idle","Turn","Stance"]:
		# During a plant the mesh can still be turning toward the old
		# input. The change of requested course measures the interruption.
		var command_turn := angle_difference(_turn_goal, _target) if state == "Pivot" else error
		var turn_size := maxf(absf(command_turn), absf(error))
		var angle := "090"
		if extending or turn_size > 2.48 or (pace == "Walk" and turn_size > 1.96):
			angle = "180"
		elif pace in ["Run", "Crouch"] and turn_size > 1.96:
			angle = "135"
		var db := label + "_Pivots"
		var fade := LAND_TRANSFER_FADE if landing_transfer else Search.GROUND_BLEND
		var reversal := angle == "180" and absf(error) > 2.91
		var local_goal := goal.rotated(Vector3.UP, -yaw)
		var velocity_turn := search.speeds[0].signed_angle_to(local_goal, Vector3.UP)
		# When a new command interrupts a reversal, body and course can
		# be on opposite sides of the wrap at PI. Resolve small angles
		# from consistent travel. A head-on turn can use either foot.
		var chaining := state == "Pivot" and "_180_" in clip.key
		var resolved := absf(velocity_turn) < PI - deg_to_rad(1.)
		if chaining and reversal and not resolved:
			resolved = search.has_lateral_travel(local_goal.normalized())
		var travel_side := reversal and absf(velocity_turn) > 2.91 and resolved
		var signed_turn := velocity_turn if travel_side else error
		var prefix := pace + "_Turn_" + ("L_" if signed_turn > 0. else "R_") + angle
		var both := reversal and not travel_side
		if search.choose_maneuver(bank.groups[db], prefix, both, player.layers, fade, chaining, landing_transfer):
			group = db
			_play("Pivot", search.result, search.frame, fade)
			var turn := player.current
			_turn_goal = _target
			_hold = maxf(.28,(turn.end-10.-turn.frame)/Bank.FPS)
			_cooldown = .23
			_gait = pace
			return
	if landing_start or state in ["","Idle","Turn","Stance"] or (state=="Stop" and speed<.65):
		_gait = pace
		var start := pace+"_Start_F_"
		if absf(error)>.95 and pace!="Crouch":
			start = pace+"_Reface_Start_F_"+("L_" if error>0. else "R_")
			_turn_goal = _target
		if not low and start==pace+"_Start_F_" and search.pose.size()>0:
			# From an asymmetric stance, release the foot behind the pelvis.
			var separation := search.pose[7].z-search.pose[5].z
			if absf(separation)>.14:
				start += "Rfoot" if separation>0. else "Lfoot"
		# Match the beginning of the push to the speed at contact. Starting
		# halfway through a turn from rest sweeps the raised foot across the floor.
		var last := 1
		if landing_start:
			var advanced := maxf(0.,_previous_velocity.dot(goal.normalized()))
			last = clampi(ceili(advanced * Bank.FPS / motor.acceleration_limit(speed,goal.length())),1,8)
		_select("Start",label+"_Starts",start,0,last,.2)
		return
	if state in ["Loop","Start","Accelerate","Decelerate","Pivot"] and _gait!=pace and not changed and _gait not in ["","Crouch"] and not low:
		var destination := label + "_Loops"
		var transitions := PackedStringArray()
		for key in bank.groups[destination]:
			if key.begins_with("Transition_") and "_to_" + pace + "_" in key:
				transitions.append(key)
		if not transitions.is_empty():
			group = destination
			search.choose(transitions)
			_play("Accelerate" if goal.length() > speed else "Decelerate", search.result, search.frame, .2)
			_gait = pace
			return
	if state in ["Start","Accelerate","Decelerate"] and _gait==pace and clip.frame<clip.end-5:
		return
	_gait = pace
	var loop_group := label + "_Loops"
	var entering := state != "Loop" or group != loop_group
	var prefix := pace + "_Loop_"
	var straight_clip := prefix + "F"
	var course_angle := Vector3.FORWARD.signed_angle_to(search.speeds[0], Vector3.UP)
	# The nearest authored steering loops deviate by 20 degrees. Once
	# both measured and requested travel return to the straight sector,
	# a diagonal cycle is no longer valid for this query.
	var straight := absf(error) < deg_to_rad(10.) and absf(course_angle) < deg_to_rad(10.)
	var straighten := straight and clip != null and clip.key != straight_clip
	if entering or (age > .30 and _requery <= 0. and (straighten or clip.frame < clip.end - 21)):
		var loops := PackedStringArray()
		for key in bank.groups[loop_group]:
			if key.begins_with(prefix) and (not straight or key == straight_clip):
				loops.append(key)
		_requery = .10
		if entering or straighten:
			group = loop_group
			search.choose(loops,0,2147483647,17,recovery_support)
			_play("Loop", search.result, search.frame, .2, true)
		elif search.improve(clip.key, int(clip.frame), loops):
			_play("Loop", search.result, search.frame, .2, true)

func _jump_gait(speed: float) -> String:
	return "Stand" if speed<.6 else ("Sprint" if speed>5.5 else ("Run" if speed>3.7 else "Walk"))

func _air(phase: float, speed: float, near_floor: bool, descending: float) -> float:
	if state not in ["Launch","Land"] or (state=="Land" and phase<1.5):
		_impact_speed = 0.
		_off_edge = phase >= 1.5
		if _off_edge:
			_jump_style = "Run" if speed > motor.walk else "Walk"
			var prefix := "Jump_F_Off_"+_jump_style+"_"
			search.choose([prefix+"Lfoot",prefix+"Rfoot"],0,4)
			group = "Jumps"
			_play("Launch",search.result,search.frame,.15)
			var clip := player.current
			while clip.frame < clip.end-1 and clip.rows[int(clip.frame)*Bank.WIDTH].z >= -.001:
				clip.frame += 1.
			return clip.frame
		_jump_style = _jump_gait(speed)
		var base := "Jump_F_Start_"+_jump_style+"_"
		if _jump_style=="Stand" and search.pose.size()>0:
			search.choose([base+("Rfoot" if search.pose[7].z<search.pose[5].z else "Lfoot")],0,4)
		else:
			search.choose([base+"Lfoot",base+"Rfoot"],0,4)
		group = "Jumps_Far" if _jump_style=="Sprint" else "Jumps"
		_play("Launch",search.result,search.frame,.09)
		if _jump_style=="Stand":
			_stand_jump_apex = _jump_apex_frame(player.current)
		else:
			_takeoff = 1.
			while _takeoff<player.current.end-1 and player.current.rows[int(_takeoff)*Bank.WIDTH].z<.025:
				_takeoff += 1.
	_impact_speed = maxf(_impact_speed,descending)
	if state=="Launch":
		if phase<2. and (not near_floor or _impact_speed>=7.) and (phase>=1.8 or _off_edge):
			var current := player.current
			if not current.cyclic and current.frame >= current.end-1.:
				_play("Launch","Jump_Loop_Fall",0.,.15,true)
			return -1.
		var flight: float = 2.*motor.jump_speed/motor.gravity
		if _jump_style=="Stand" and phase<2. and not player.current.cyclic:
			# Align the recorded root apex to the ballistic apex. The jump
			# trajectory in Pose Search reaches its minimum play rate on descent.
			var from_apex := (phase-1.5)*flight
			var clip := player.current
			clip.rate = .85 if from_apex>0. else 1.
			return clampf(_stand_jump_apex+from_apex*clip.rate*Bank.FPS,0.,clip.end)
		if phase<1.80 and _jump_style!="Stand" and not _off_edge:
			return maxf(player.current.frame,_takeoff+maxf(0.,phase-1.)*flight*Bank.FPS)
	if state!="Land":
		var gait := _jump_gait(speed)
		var intensity := "Heavy" if _impact_speed >= 7. else "Light"
		group = "Stand_"+("Idle" if gait=="Stand" else gait)+"_Lands_"+intensity
		var prefix := "Jump_F_Land_"+gait+"_"+intensity+"_"
		var lead := roundi(maxf(2.-phase,0.)*2.*motor.jump_speed/motor.gravity*Bank.FPS)
		# Contact in the heavy takes is at frame 30, light at 15 (30 Hz).
		var contact_frame := 30 if intensity=="Heavy" else 15
		search.choose([prefix+"Lfoot",prefix+"Rfoot"],contact_frame-1-lead,contact_frame+1-lead)
		var first := float(search.frame)
		if _jump_style=="Stand" or intensity=="Heavy":
			# Start at the midpoint of the asset's final descent interval
			# when the capsule touches down.
			var rows: PackedVector3Array = bank.features[search.result]
			var contact := 1
			while contact<bank.count(search.result)-1 and rows[contact*Bank.WIDTH].z>.001:
				contact += 1
			first = contact-.5
		_play("Land",search.result,first,.2)
	return -1.

func _jump_apex_frame(clip: Playback.Sample) -> float:
	var i := 1
	while i<clip.end and clip.rows[i*Bank.WIDTH].z<.025:
		i += 1
	while i<clip.end and clip.rows[(i+1)*Bank.WIDTH].z>clip.rows[i*Bank.WIDTH].z:
		i += 1
	if i>=clip.end:
		return float(i)
	var before := clip.rows[(i-1)*Bank.WIDTH].z
	var top := clip.rows[i*Bank.WIDTH].z
	var after := clip.rows[(i+1)*Bank.WIDTH].z
	var curvature := before-2.*top+after
	return i+.5*(before-after)/curvature if curvature<-.00001 else float(i)

func _slide(dt: float, remaining: float, low: bool, moving: bool, started := false) -> void:
	group = "Slide_FootOut"
	# Both entry clips reach the seated pose for the loop at native speed.
	if not started and remaining > 0. and state == "SlideIn" and player.current.frame < SLIDE_SEATED_FRAME:
		return
	if remaining < .235:
		if state not in ["Recover", "RecoverGrounded"]:
			var exit := ("Moving_" if moving else "Idle_")+("Crouch" if low else ("Walk" if moving else "Stand"))
			_low = low
			_play("Recover",group+"_Out_"+exit,0.,.09)
		return
	if started or state not in ["SlideIn","Slide","Recover","RecoverGrounded"]:
		search.choose_slide([group+"_Into_Lfoot",group+"_Into_Rfoot"],player.layers,SLIDE_ENTRY_FADE)
		_play("SlideIn",search.result,search.frame,SLIDE_ENTRY_FADE)
		search.adjust_slide_entry_fade(player,remaining,dt)
		return
	if state != "Slide":
		_play("Slide",group+"_Loop",0.,.12,true)

func _steer(dt: float, heading: float, enabled: bool) -> float:
	if not enabled:
		_steering_velocity.clear()
		return player.rotation_delta
	var states: Dictionary[int, float] = {}
	var step := 0.
	for i in player.layers.size():
		var sample := player.layers[i]
		var weight := 1. if i == 0 else sample.weight_at(sample.age,&"root")
		var turn := sample.turn
		# Source clips steer their own root motion before their blend weights
		# are applied. Keep the angular velocity local to a live sample.
		var in_place := sample.key.begins_with("Stand_Turn_") or sample.key.begins_with("Crouch_Idle_Turn_")
		if sample.delta.length_squared() > .01 * dt * dt or in_place:
			var horizon := 3. if in_place else 2.
			var cursor := sample.frame + horizon * Bank.FPS
			var cycles := floori(cursor / sample.end) if sample.cyclic else 0
			cursor = minf(cursor - cycles * sample.end,sample.end)
			var before := floori(cursor) * Bank.WIDTH
			var after := mini(before + Bank.WIDTH,sample.end * Bank.WIDTH)
			var predicted := lerpf(sample.rows[before].x,sample.rows[after].x,fposmod(cursor,1.)) - sample.yaw
			predicted += cycles * (sample.rows[sample.end * Bank.WIDTH].x - sample.rows[0].x)
			var error := angle_difference(yaw,heading)
			if absf(predicted) > deg_to_rad(1.):
				var need := predicted + angle_difference(predicted,error)
				var scale := clampf(need / predicted,.5,1.5)
				turn *= scale
				error = angle_difference(predicted * scale,error)
			var key := sample.get_instance_id()
			var velocity: float = _steering_velocity.get(key,0.)
			var strength := 2. * log(2.) / (.20 if in_place else .40)
			var impulse := velocity - strength * error
			var decay := exp(-strength * dt)
			states[key] = (velocity - strength * impulse * dt) * decay
			turn += error + (-error + impulse * dt) * decay
		step = lerpf(step,turn,weight)
	_steering_velocity = states
	return step

# Return to Pose Search from an externally driven action. Keep its outgoing
# pose for blending, discard trajectory samples recorded before the obstacle.
func resume_motion(point: Vector3, velocity: Vector3) -> void:
	_reset_stride()
	_point = point
	origin = point
	_target = yaw
	_turn_goal = yaw
	_previous_velocity = velocity
	_last_travel = velocity
	_last_speed = velocity.length()
	_gait = ""
	_cooldown = 0.
	_requery = 0.
	_hold = 0.
	_steering_velocity.clear()
	air_look.reset()
	if lean_layer: lean_layer.reset()
	lean = 0.
	search = Search.new(bank,motor)
	search.pose = player.pose
	landing_transfer = false
	_low = false
	_jump_style = ""
	_impact_speed = 0.
	_off_edge = false
	_takeoff = 0.
	_stand_jump_apex = 0.
	state = "Traversal" if _last_speed >= motor.run-.01 else "Idle"

# Switching between camera-facing and travel-facing changes the desired
# visual heading even on a perfectly straight path. Carry only that offset
# through the pose blend, leaving the motor and camera response untouched.
func _advance_facing_offset(dt: float, velocity: Vector3, goal: Vector3) -> float:
	var strafing := strafe_limit > 0.
	var switched := strafing != _was_strafing
	_was_strafing = strafing
	if state not in ["Start","Loop","Accelerate","Decelerate"] or _constrained or goal.is_zero_approx() or "_Reface_" in player.current.key:
		_facing_offset = 0.
		_offset_speed = 0.
		return 0.
	if switched and _last_speed > .6 and velocity.dot(goal) > 0.:
		var offset := angle_difference(_target,yaw)
		if absf(offset) < PI*.5:
			_facing_offset = offset
	if _facing_offset == 0. and _offset_speed == 0.: return 0.
	var previous := _facing_offset
	# Critically damped decay. Preserve angular velocity if Shift reverses
	# the transition before the incoming gait has taken full weight.
	var duration := Playback.Sample.bone_duration(Search.GROUND_BLEND,&"foot_l")
	var rate := 5. / duration
	var slope := _offset_speed + rate*_facing_offset
	var decay := exp(-rate*dt)
	_facing_offset = (_facing_offset + slope*dt)*decay
	_offset_speed = (_offset_speed - rate*slope*dt)*decay
	if absf(_facing_offset) < .001 and absf(_offset_speed) < .02:
		_facing_offset = 0.
		_offset_speed = 0.
	return previous

func _reset_stride() -> void:
	_facing_offset = 0.
	_offset_speed = 0.
	_was_strafing = strafe_limit > 0.
	_last_input = Vector3.ZERO
	_sweep = 0.
	_constrained = false

# A wall can remove nearly all of the requested motion. A sustained tight
# circle can do the same, even without contact. In both cases forecasting
# full acceleration along the current input would select a sprint in place.
func _match_travel(dt: float, velocity: Vector3, goal: Vector3, wall: bool) -> bool:
	var turn := _last_input.signed_angle_to(goal,Vector3.UP)
	_last_input = goal
	if goal.is_zero_approx() or absf(turn)<.6*dt or absf(turn)>.5 or turn*_sweep<0.:
		_sweep = 0.
	else:
		_sweep += turn
	if goal.is_zero_approx(): return false
	var speed := velocity.length()
	if wall and speed < goal.length()*.9: return true
	# Allow a single pivot to brake and push off on its recorded timeline.
	var arc := TAU if state=="Pivot" else PI
	if absf(_sweep)>arc+.001 and speed<goal.length()*.5: return true
	# On leaving a constraint, keep following the measured acceleration
	# until the normal gait's play-rate range can represent the speed.
	return _constrained and speed<goal.length()*.85 and velocity.dot(goal)>0.

func _travel_loop(speed: float, low: bool) -> void:
	var pace := "Walk"
	if low:
		pace = "Crouch"
	elif speed > (motor.run+motor.sprint)*.5:
		pace = "Sprint"
	elif speed > (motor.walk+motor.run)*.5:
		pace = "Run"
	_low = low
	_hold = 0.
	_gait = pace
	var key := pace+"_Loop_F"
	if state=="Loop" and player.current.key==key: return
	group = "Crouch_Walk_Loops" if low else "Stand_"+pace+"_Loops"
	search.choose([key])
	_play("Loop",key,search.frame,.15,true)

func update(dt: float, point: Vector3, facing: float, velocity: Vector3, goal: Vector3,
		low: bool, jump_phase: float, slide_age: float, remaining: float, idle_turn := 0., wall := false, near_floor := true, descending := 0.) -> void:
	var speed := velocity.length()
	if state=="" or _point.distance_squared_to(point)>1.:
		_reset_stride()
		air_look.reset()
		yaw = facing
		lean = 0.
		if lean_layer:
			lean_layer.reset()
		_previous_velocity = velocity
		_last_travel = velocity
		origin = point
		_last_speed = speed
		search = Search.new(bank,motor)
		player.layers.clear()
		_steering_velocity.clear()
		player.current = null
		state = ""
		_cooldown = 0.
		_requery = 0.
		_gait = ""
		_sector = ""
		_strafe_take_sector = ""
		landing_transfer = false
		_low = low
	_point = point
	if jump_phase>=0. or remaining>0. or state in ["Slide","SlideIn","Recover","RecoverGrounded"]:
		_reset_stride()
	else:
		_constrained = _match_travel(dt,velocity,goal,wall)
		if _constrained:
			goal = velocity if speed>.16 else Vector3.ZERO
	var previous_target := _target
	_target = facing if strafe_limit>0. else (atan2(-goal.x,-goal.z) if goal.length_squared()>.01 else facing+idle_turn)
	var command_angle := angle_difference(previous_target,_target)
	var command_step := absf(command_angle)
	_pan_rate = command_angle/dt if command_step < 12.*dt and dt > 0. else 0.
	_cooldown -= dt
	_requery -= dt
	var strafe_ground := strafe_limit>0. and jump_phase<0. and remaining<=0. and state not in ["Slide","SlideIn","Recover","RecoverGrounded"]
	search.predict(dt,point,yaw,velocity,goal,_target,strafe_limit if strafe_ground else 0.)
	var position := -1.
	if jump_phase >= 0.:
		landing_transfer = jump_phase >= 2.
	elif landing_transfer and (state not in ["Land","Start","Pivot","Stop"] or player.current.age > Search.GROUND_BLEND):
		landing_transfer = false
	if remaining > 0.:
		_slide(dt, remaining, low, not goal.is_zero_approx(), slide_age <= dt)
	# The motor reports the recovery window for another .3 seconds on the
	# ground. Consume touchdown once, never restart Land after a new command.
	elif jump_phase >= 0. and jump_phase < 2.:
		position = _air(jump_phase,speed,near_floor,descending)
	elif jump_phase >= 2. and state == "Launch" and (maxf(_impact_speed,descending)>=7. or not (goal.is_zero_approx() and speed>.65)):
		position = _air(jump_phase,speed,near_floor,descending)
	elif state in ["Slide", "SlideIn"]:
		_slide(dt, 0., low, not goal.is_zero_approx())
	elif state in ["Recover", "RecoverGrounded"]:
		var support := -1 if goal.is_zero_approx() else search.recovery_transfer_side(player.current)
		if player.current.frame < minf(16., player.current.end) and support < 0:
			# Keep the recorded step until ground placement can transfer support.
			state = "RecoverGrounded"
		else:
			_ground(speed,goal,low,support)
	elif state == "Start" and goal.is_zero_approx() and player.current.age < SHORT_PUSH and _last_speed < motor.walk:
		# A released tap ends before the first full push. Blend back from
		# the actual weight shift instead of sampling a running stop.
		_sector = ""
		_hold = 0.
		_cooldown = 0.
		_low = low
		_idle(low,.16)
	elif _strafe(speed,goal,low):
		pass
	elif _constrained and not goal.is_zero_approx():
		_travel_loop(speed,low)
	else:
		_ground(speed,goal,low)
	var clip := player.current
	if _constrained and state=="Loop":
		clip.rate = clampf(speed/maxf(clip.feature(0).y,.1),.16,1.5)
	elif position<0. and state in ["Start","Loop","Stop","Accelerate","Decelerate","Pivot"]:
		clip.rate = Search.trajectory_play_rate(clip.rows, clip.frame, search.rate_speed_sum)
	# The sample graph retains world-space travel even as the mesh rotates at rest.
	if not velocity.is_zero_approx(): _last_travel = velocity
	player.evaluate(dt,position,_last_travel.rotated(Vector3.UP,-yaw))
	search.pose = player.pose
	var previous_offset := _advance_facing_offset(dt,velocity,goal)
	_last_speed = speed
	if lean_layer:
		# Apply this after Pose Search and before foot placement. The
		# additive pose moves the IK targets as well as the visible legs.
		var acceleration := (velocity-_previous_velocity) / maxf(.00001,dt)
		var limit: float = motor.acceleration_limit(_previous_velocity.length(),goal.length()) \
				if goal.dot(velocity)>0. else motor.braking
		var amount := acceleration.limit_length(limit).dot(Vector3.RIGHT.rotated(Vector3.UP,facing)) / maxf(.001,limit)
		var gain := lerpf(.5,1.,clampf((speed-1.65)/2.1,0.,1.))
		lean_layer.update(dt,amount*gain)
	else:
		var bank_angle := 0.
		if state in ["Start","Loop","Accelerate","Decelerate"]:
			var turn_rate := _previous_velocity.signed_angle_to(velocity,Vector3.UP)/maxf(dt,.00001)
			bank_angle = clampf(atan2(speed*turn_rate,motor.gravity)*.19,-.21,.21)*smoothstep(2.,5.,speed)
		lean = lerpf(lean,bank_angle,1.-exp(-dt*10.))
	_previous_velocity = velocity
	# CMC keeps the rendered root at the capsule with a zero translation
	# radius. Rotation stays in Accumulate, using the steered root attribute.
	origin = point
	var steer_heading := _turn_goal if state=="Turn" else _target
	if goal.length_squared()>.01:
		# Get_DesiredFacing samples trajectory rotation at +0.5 seconds.
		steer_heading = yaw + lerp_angle(search.query[2].y,search.query[3].y,(.50-.35)/(.70-.35))
	var authored_turn := state in ["Pivot","Turn"] or "_Reface_" in clip.key
	# Apply course steering in the unblended frame. This keeps camera pans
	# responsive without steering away the residual rotation a second time.
	var next := yaw - previous_offset + _steer(dt,steer_heading,authored_turn)
	# Discrete turns and reorienting starts already have root rotation.
	# Adding capsule alignment there doubles the turn. Continue to follow
	# a sustained camera pan when its target keeps moving with the player.
	var panning := command_step > .6 * dt and command_step < 12. * dt
	var follow_course := panning if authored_turn else state in ["Loop","Start","Accelerate","Decelerate"]
	if follow_course and speed>.6 and goal.length_squared()>.01:
		var course := atan2(-velocity.x,-velocity.z)
		var lead := clampf(angle_difference(course,_target),-.12,.12)
		if authored_turn:
			# The clip already supplies part of the lead on a continuous bend.
			lead -= clampf(next - yaw, minf(0., lead), maxf(0., lead))
		next = lerp_angle(next,course+lead,1.-exp(-24.*dt))
	elif jump_phase >= 1. and jump_phase <= 2. and state in ["Launch", "Land"] and speed > .01:
		# Air control can turn the capsule before it can reverse momentum.
		# Approach the contact along the incoming path, then pivot on support.
		next = lerp_angle(next,atan2(-velocity.x,-velocity.z),1.-exp(-10.*dt))
	elif not authored_turn and state in ["Loop","Start","Accelerate","Decelerate","Launch","Land","Slide","SlideIn","Recover","RecoverGrounded"]:
		next = lerp_angle(next,facing,1.-exp(-10.*dt))
	# Once the motor has rounded a corner the remaining sampled rotation
	# can still point down the old path. Close only the residual angle after
	# the clip's own turn. Leave the braking and planted reversal untouched.
	if state=="Pivot" and not panning and speed>motor.walk and not goal.is_zero_approx():
		var alignment := velocity.normalized().dot(goal.normalized())
		var push := smoothstep(motor.walk,motor.run,speed)*smoothstep(.1,.85,alignment)
		var heading := atan2(-velocity.x,-velocity.z)
		# Don't pull a loaded foot around a reversing root. A shallower
		# corner can follow travel sooner if the turn is falling behind.
		if "_180_" in clip.key:
			push *= smoothstep(Search.GROUND_BLEND,Search.GROUND_BLEND*1.5,clip.age)
		else:
			var lag := angle_difference(next,heading)
			var release := smoothstep(Search.GROUND_BLEND*.5,Search.GROUND_BLEND,clip.age)
			var behind := lag*angle_difference(heading,_target)>0.
			var recovery := smoothstep(.55,.84,absf(lag)) if behind else 0.
			push *= maxf(release*smoothstep(.85,.995,alignment),recovery)
		next = lerp_angle(next,heading,1.-exp(-8.*push*dt))
	if strafe_limit>0. and (jump_phase<0. or jump_phase>=2.) and state not in ["Slide","SlideIn","Turn","Pivot"]:
		if goal.is_zero_approx() and state in ["Idle","Stop","Stance"]:
			# Preserve the planted heading until the turn-in-place clip takes over.
			next = yaw
		elif _sector != "F" or state not in ["Start","Loop","Accelerate","Decelerate"]:
			next = facing
	next += _facing_offset
	yaw = wrapf(rotate_toward(yaw,next,14.*dt),-PI,PI)
