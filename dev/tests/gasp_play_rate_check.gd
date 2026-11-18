extends "res://dev/tests/gasp_test.gd"

const Bank = preload("res://mechanics/character/full_body/bank.gd")
const Motor = preload("res://mechanics/character/full_body/motor.gd")
const Search = preload("res://mechanics/character/full_body/search.gd")

func test() -> void:
	var speed := Vector3.FORWARD * 2.
	var search := Search.new(Bank.new(), Motor.new())
	search.predict(1. / 60., Vector3.ZERO, 0., speed, speed, 0.)
	check(is_equal_approx(search.rate_speed_sum, 4.), "Normalized trajectory channel changed input speed")
	var rows := PackedVector3Array()
	rows.resize(Bank.WIDTH * 2)
	rows[15] = speed + Vector3.UP
	rows[16] = speed
	rows[17] = Vector3.RIGHT * 10.
	for i in range(15, 18):
		rows[Bank.WIDTH + i] = rows[i]
	check(is_equal_approx(Search.trajectory_play_rate(rows, .5, search.rate_speed_sum), 1.),
			"Normalized direction or vertical motion changed the animation rate")
	check(is_equal_approx(Search.trajectory_play_rate(rows, .5, 2.), .85), "Play rate lacks lower bound")
	check(is_equal_approx(Search.trajectory_play_rate(rows, .5, 8.), 1.15), "Play rate lacks upper bound")
	check(mouse == Input.mouse_mode, "Mouse capture")
	print("GASP trajectory play rate passed ", not failed)
	quit(1 if failed else 0)
