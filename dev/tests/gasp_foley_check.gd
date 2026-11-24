extends "res://dev/tests/gasp_test.gd"

const Foley = preload("res://integrations/gasp_foley.gd")

func turn_contacts() -> void:
	var lab = preload("res://scenes/demos/default_level.tscn").instantiate()
	root.add_child(lab)
	await frames(36)
	lab.set_physics_process(false)
	var walker = lab.walker
	var body = lab.get_node("FullBody")
	body.normal_run = false
	body.strafing = false
	walker.position = Vector3(24., .01, 70.)
	walker.traveller.orbit.reset(0., -.18)
	walker.reset_momentum()
	var cmd = lab.input_sample
	cmd.active = true
	var counts := {}
	var foley: Foley = lab.foley
	foley.contact_played.connect(func(category: StringName, position: Vector3):
		counts[category] = counts.get(category, 0) + 1
		if category == &"scuff":
			var clip = body.controller.player.current
			check(clip.key == "Walk_Reface_Start_F_L_090" and absf(clip.frame - 4.14) < 1., "Scuff outside source cue")
			check(position.is_equal_approx(body.feet.legs[0].previous_ball), "Scuff on wrong shoe")
	)
	await frames(34)
	cmd.axis = Vector2.UP
	await frames(130)
	var forward: int = counts.get(&"walk", 0)
	cmd.axis = Vector2.RIGHT
	await frames(68)
	cmd.axis = Vector2.LEFT
	await frames(115)
	cmd.axis = Vector2.ZERO
	await frames(115)
	check(counts.get(&"walk", 0) >= forward + 5, "Turn strides replaced with shoe scrapes")
	check(not counts.has(&"scuff"), "Unmarked turn or stop produced a scuff")
	cmd.axis = Vector2.DOWN
	await frames(80)
	check(counts.get(&"scuff", 0) == 1, "Expected one marked left shoe drag on restart")
	check(foley._scuff_left == 0. and not foley._scuff_player.playing, "Scuff continued after the drag")
	cmd.axis = Vector2.ZERO
	await frames(86)
	cmd.sprint = true
	cmd.axis = Vector2.UP
	await frames(130)
	check(counts.get(&"run", 0) >= 5, "Sprint turn lost its running steps")
	check(not counts.has(&"scuffPivot") and not counts.has(&"scuffWall"), "State-based scuffs returned")
	print("Turn and restart events: ", counts)
	lab.queue_free()
	await frames(3)

func test() -> void:
	var bank := load(Foley.BANK_PATH)
	var sources := 0
	for category in bank.get_meta_list():
		var clips := bank.get_meta(category) as AudioStreamRandomizer
		sources += clips.streams_count
		for i in clips.streams_count:
			var source := clips.get_stream(i) as AudioStreamWAV
			check(source.get_length() > .02 and source.format == AudioStreamWAV.FORMAT_QOA, str(category) + " has an invalid stream")
	check(sources == 253 and bank.get_meta_list().size() == 12, "Unexpected GASP Foley bank contents")
	var lab = walking_level()
	root.add_child(lab)
	await frames(32)
	lab.set_physics_process(false)
	var foley: Foley = lab.foley
	check(foley.volume_db == -8., "Default Foley volume")
	lab.foley_volume_db = -12.
	check(foley.volume_db == -12., "Scene must control Foley volume")
	lab.foley_volume_db = Foley.DEFAULT_VOLUME_DB
	var levels := {}
	var counts := {}
	foley.contact_played.connect(func(category: StringName, position: Vector3):
		counts[category] = counts.get(category, 0) + 1
		var voice := foley._slide_player if category in [&"slideLong", &"slideShort"] else foley._players[foley._voice - 1]
		if category == &"scuff": voice = foley._scuff_player
		levels[category] = maxf(levels.get(category, -INF), voice.volume_db)
		if not position.is_finite() or position.distance_to(lab.walker.global_position) > 1.5:
			counts[&"invalid_position"] = counts.get(&"invalid_position", 0) + 1
	)
	var walker = lab.walker
	walker.global_position = Vector3(24., .01, 70.)
	walker.traveller.orbit.reset(0., -.18)
	walker.reset_momentum()
	var cmd = lab.input_sample
	cmd.active = true
	await frames(30)
	check(counts.is_empty(), "Idle must not produce steps or a spawn landing")
	cmd.axis = Vector2.UP
	await frames(150)
	check(counts.get(&"walk", 0) >= 3, "Walk contact curve must produce footstep sounds")
	cmd.sprint = true
	await frames(122)
	check(counts.get(&"run", 0) >= 4, "Sprint contact curve must produce running sounds")
	cmd.crouch = true
	await frames(15)
	check(foley._slide_player.global_position.distance_to(walker.global_position) < .25, "Slide must follow the actor")
	await frames(45)
	check(foley._release_left == 0. and not foley._slide_player.playing, "Slide must fade out on recovery")
	check(counts.get(&"slideLong", 0) + counts.get(&"slideShort", 0) == 1, "Slide must play one slide sound")
	cmd.crouch = false
	cmd.sprint = false
	cmd.axis = Vector2.ZERO
	await frames(65)
	var stopped := counts.duplicate()
	await frames(100)
	check(counts == stopped, "Stop animation must be silent once stationary")
	cmd.jump = true
	await frames(1)
	cmd.jump = false
	await frames(110)
	check(counts.get(&"jump", 0) == 1 and counts.get(&"land", 0) == 1, "Takeoff and landing must each play once")
	for category in [&"walk", &"run", &"jump", &"land"]:
		check(levels.get(category, 0.) <= -12., str(category) + " is too loud")
	check(levels.get(&"run", 0.) < levels.get(&"walk", 0.), "Louder sprint samples need extra attenuation")
	check(not counts.has(&"invalid_position"), "Foley emitters must stay near the animated body")
	lab.queue_free()
	await frames(3)
	await turn_contacts()
	check(Input.mouse_mode == mouse, "Mouse capture")
	print("GASP Foley event counts: ", counts, " max levels (dB): ", levels)
	quit(1 if failed else 0)
