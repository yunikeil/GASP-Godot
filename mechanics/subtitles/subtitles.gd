extends CanvasLayer

## Call say() from any scene to queue a line. Use interrupt for immediate feedback.
var _queue: Array[Dictionary] = []
var _remaining := 0.0
var _label := Label.new()

func _ready() -> void:
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.anchor_left = 0.10
	_label.anchor_right = 0.90
	_label.anchor_top = 0.855
	_label.anchor_bottom = 0.985
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_font_size_override("font_size", 46)
	_label.add_theme_constant_override("outline_size", 12)
	_label.add_theme_color_override("font_outline_color", Color("101520ee"))
	add_child(_label)

func say(line: String, seconds := 3.5, interrupt := false) -> void:
	if interrupt:
		clear()
	_queue.push_back({"text": line, "seconds": seconds})
	if _remaining <= 0.0:
		_next()

func clear() -> void:
	_queue.clear()
	_remaining = 0.0
	_label.text = ""

func _next() -> void:
	if _queue.is_empty():
		clear()
		return
	var line: Dictionary = _queue.pop_front()
	_label.text = line.text
	_remaining = maxf(0.2, line.seconds)

func _process(delta: float) -> void:
	if _remaining > 0.0:
		_remaining -= delta
		_label.modulate.a = smoothstep(0.0, 0.24, _remaining)
		if _remaining <= 0.0:
			_next()
