extends Control

var blocked := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func show_aim(amount: float, obstruction: bool) -> void:
	visible = amount > .001
	modulate.a = amount
	if blocked != obstruction:
		blocked = obstruction
		queue_redraw()

func _draw() -> void:
	var center := (size*.5).round()
	draw_circle(center,3.2,Color(0,0,0,.7),true,-1.,true)
	draw_circle(center,1.8,Color.WHITE,true,-1.,true)
	for i in 4:
		var axis := Vector2.RIGHT.rotated(PI*.5*i + (PI*.25 if blocked else 0.))
		draw_line(center+axis*5.,center+axis*12.,Color(0,0,0,.64),3.4,true)
		draw_line(center+axis*5.,center+axis*12.,Color("ff8355") if blocked else Color.WHITE,1.55,true)
