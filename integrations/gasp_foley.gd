extends Node

signal contact_played(category: StringName, position: Vector3)

const BANK_PATH := "res://assets/audio/gasp_foley.res"
const Bank = preload("res://mechanics/character/full_body/bank.gd")
const SCUFFS = preload("res://assets/audio/gasp_scuffs.json")
const SCUFF_LENGTH := .22
const SCUFF_FADE := .07
const CONTACT_FEATURE := 11
const VOICES := 6
const MIN_STEP_INTERVAL := .12
const SLIDE_RELEASE := .12
const DEFAULT_VOLUME_DB := -8.
# Relative to walk, based on the median loudest 50 ms of each recording.
const TRIM_DB := {
	&"run": -4., &"strafe": -1.5,
	&"jump": -6.5, &"land": -5.,
}

var volume_db := DEFAULT_VOLUME_DB
var _scuff_player: AudioStreamPlayer3D
var _scuff_left := 0.
var _scuff_level := 0.
var _sample_id := 0
var _sample_time := 0.
var _slide_player: AudioStreamPlayer3D
var _release_left := 0.
var _slide_level := 0.

var _body: Node
var _actor: CharacterBody3D
var _bank: Resource
var _players: Array[AudioStreamPlayer3D] = []
var _voice := 0
var _armed := [false, false]
var _last_position := Vector3.INF
var _last_grounded := false
var _last_slide := false
var _air_time := 0.
var _step_cooldown := 0.

func _ready() -> void:
	process_physics_priority = 30
	set_physics_process(false)

func attach(body: Node) -> void:
	_body = body
	_actor = body.get_parent().get_node("Walker") as CharacterBody3D
	if not ResourceLoader.exists(BANK_PATH):
		push_warning("GASP Foley sample bank unavailable")
		return
	_bank = load(BANK_PATH)
	for i in VOICES:
		_players.append(_new_voice())
	_slide_player = _new_voice()
	_scuff_player = _new_voice()
	set_physics_process(true)

func _new_voice() -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.max_distance = 26.
	player.unit_size = 3.
	player.max_db = 0.
	add_child(player)
	player.top_level = true
	return player

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_body) or not _body.active or not _body.controller:
		_update_slide(false, _last_position, delta)
		_last_slide = false
		_reset_scuff()
		_last_position = Vector3.INF
		return
	var controller = _body.controller
	var pose: PackedVector3Array = controller.player.pose
	if pose.size() <= CONTACT_FEATURE:
		return
	var position := _actor.global_position
	var grounded := _actor.is_on_floor()
	var sliding: bool = _actor.crouch_slide.active
	var traversing: bool = _body.traversal and _body.traversal.active
	var contacts := Vector2(pose[CONTACT_FEATURE].x, pose[CONTACT_FEATURE].y)
	var cut := _last_position.distance_squared_to(position) > 1.
	_last_position = position
	_step_cooldown = maxf(0., _step_cooldown - delta)
	if cut:
		for voice in _players:
			voice.stop()
		_slide_player.stop()
		_release_left = 0.
		_step_cooldown = 0.
	if cut or traversing:
		_reset_scuff()
		_update_slide(false, position, delta)
		_last_grounded = grounded
		_last_slide = false
		_air_time = 0.
		_armed = [contacts.x < .28, contacts.y < .28]
		return
	if not grounded:
		if _last_grounded and _actor.velocity.y > 1.:
			_play(&"jump", position, -3.)
		_air_time += delta
	elif not _last_grounded and _air_time >= .075:
		_play(&"land", position, -3.)
		_step_cooldown = .13
		_armed = [false, false]
	if grounded:
		_air_time = 0.
	_update_slide(grounded and sliding, position, delta)
	_last_grounded = grounded
	_last_slide = grounded and sliding
	_update_scuff(controller.player.current, grounded and not sliding, delta)
	if grounded and not sliding:
		_steps(contacts, controller.state, controller.group)

func _update_slide(active: bool, position: Vector3, delta: float) -> void:
	# The long recordings last several seconds. Only play the moving contact.
	if active:
		if not _last_slide:
			var clip := &"slideLong" if _actor.crouch_slide.remaining >= .65 else &"slideShort"
			_play(clip, position, -5., _slide_player)
			_slide_level = _slide_player.volume_db
			_armed = [false, false]
		_slide_player.global_position = position
		_release_left = SLIDE_RELEASE
	elif _release_left > 0.:
		_release_left = maxf(0., _release_left - delta)
		if _release_left > 0.:
			_slide_player.volume_db = _slide_level + linear_to_db(_release_left / SLIDE_RELEASE)
		else:
			_slide_player.stop()

func _reset_scuff() -> void:
	if _scuff_left > 0.:
		_scuff_player.stop()
		_scuff_left = 0.
	_sample_id = 0

func _update_scuff(clip, supported: bool, delta: float) -> void:
	# The source recordings can last almost a second. Only keep the shoe drag.
	if _scuff_left > 0.:
		_scuff_left = maxf(0., _scuff_left - delta)
		if not supported:
			_scuff_left = minf(_scuff_left, SCUFF_FADE)
		if _scuff_left == 0.:
			_scuff_player.stop()
		elif _scuff_left < SCUFF_FADE:
			_scuff_player.volume_db = _scuff_level + linear_to_db(_scuff_left / SCUFF_FADE)
	if not supported or not clip:
		_sample_id = 0
		return
	# Motion matching can enter the middle of a sequence. Only cross cues
	# during continuous playback, never replay the skipped part on entry.
	var time: float = clip.frame / Bank.FPS
	var previous := _sample_time
	var continuing: bool = _sample_id == clip.get_instance_id()
	_sample_id = clip.get_instance_id()
	_sample_time = time
	if not continuing or time <= previous or _scuff_left > 0. or not SCUFFS.data.has(clip.key):
		return
	for cue in SCUFFS.data[clip.key]:
		if cue[0] <= previous or cue[0] > time:
			continue
		var foot = _body.feet.legs[int(cue[1])]
		var ball: Vector3 = foot.previous_ball
		if not foot.on_surface or not ball.is_finite() or absf(foot.surface.distance_to(ball)) > .09:
			continue
		_play(&"scuff", ball, -8. if _body.low else -4., _scuff_player)
		_scuff_level = _scuff_player.volume_db
		_scuff_left = SCUFF_LENGTH
		break

func _steps(contacts: Vector2, state: String, group: String) -> void:
	var travel := _actor.velocity.slide(Vector3.UP)
	var speed := travel.length()
	for side in 2:
		if contacts[side] < .28:
			_armed[side] = true
		elif contacts[side] >= .50 and _armed[side]:
			_armed[side] = false
			if _step_cooldown > 0. or (speed < .30 and state != "Turn"):
				continue
			var category := _category(state, group, travel)
			var ball: Vector3 = _body.feet.legs[side].previous_ball
			var quiet: bool = _body.low or state == "Turn" or (state == "Stop" and speed < 1.5)
			_play(category, ball if ball.is_finite() else _actor.global_position, -8. if quiet else -4.)
			_step_cooldown = MIN_STEP_INTERVAL

func _category(state: String, group: String, travel: Vector3) -> StringName:
	# A turn sequence includes ordinary strides before and after the pivot.
	var running := "Run" in group or "Sprint" in group
	if state in ["Pivot", "Turn", "Stop"]:
		return &"run" if running else &"walk"
	var forward: Vector3 = -_body.lab.model.global_basis.z
	var relative := travel.normalized().dot(forward)
	if relative < -.60:
		return &"runBackwds" if running else &"walkBackwds"
	if absf(relative) < .56 and travel.length_squared() > .2:
		return &"strafe"
	return &"run" if running else &"walk"

func _play(category: StringName, position: Vector3, level: float, player: AudioStreamPlayer3D = null) -> void:
	var sample := _bank.get_meta(category, null) as AudioStreamRandomizer
	if not sample:
		return
	if not player:
		player = _players[_voice]
		_voice = (_voice + 1) % _players.size()
	player.stop()
	player.global_position = position
	player.volume_db = volume_db + level + float(TRIM_DB.get(category, 0.))
	player.stream = sample
	player.play()
	contact_played.emit(category, position)
