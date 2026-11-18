extends CanvasLayer
## Persistent shortcuts, separate from temporary captions.
const REGULAR = preload("res://ui/fonts/ptsans/PT_Sans-Web-Regular.ttf")
const MOVEMENT := [
	["WASD", "Move"], ["Shift", "Sprint"], ["Ctrl / F8", "Walk / run"],
	["MMB", "Strafe"], ["C", "Crouch / slide"],
	["Space", "Jump / vault"], ["Hold Space", "Grab ledge"]
]
const WEAPONS := [
	["1 / 2", "Select weapon"], ["RMB", "Aim"], ["LMB", "Fire"], ["H", "Holster"]
]
const CAMERA := [["F5", "Camera preset"], ["V", "Switch shoulder"]]
const TOOLS := [
	["M", "Change character"], ["N", "CMC / Mover"], ["Arrows", "Move in world axes"],
	["R", "Reset to start"], ["J", "Teleport to target"]
]
const DEBUG_KEYS := [["P", "Show trajectory"], ["F7", "Animation debug"]]
const WINDOW := [["F11", "Fullscreen"], ["Esc", "Release cursor"], ["LMB", "Lock cursor"]]

const MARGIN := 26.
var lines := HBoxContainer.new()
var tools := HBoxContainer.new()

func _ready() -> void:
	layer = 2
	name = "Shortcuts"
	_setup(lines, false)
	_setup(tools, true)

func _setup(block: HBoxContainer, right: bool) -> void:
	add_child(block)
	block.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT if right else Control.PRESET_BOTTOM_LEFT)
	block.grow_vertical = Control.GROW_DIRECTION_BEGIN
	block.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right else Control.GROW_DIRECTION_END
	block.offset_left = -MARGIN if right else MARGIN
	block.offset_right = block.offset_left
	block.offset_top = -MARGIN
	block.offset_bottom = -MARGIN
	block.add_theme_constant_override("separation",16)
	block.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 2:
		var column := Label.new()
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_font_override("font",REGULAR)
		column.add_theme_font_size_override("font_size",20)
		column.add_theme_color_override("font_color", Color.WHITE)
		column.add_theme_constant_override("line_spacing",0)
		block.add_child(column)

func character(npc: bool) -> void:
	var movement := MOVEMENT.duplicate()
	if npc: movement.append(["E", "Sit / stand"])
	var scenes := [["F4", "Animation library"]]
	scenes.append(["F1 / F9", "Back to course"] if npc else ["F9", "NPC level"])
	_fill(lines, [movement, WEAPONS, CAMERA])
	_fill(tools, [TOOLS, DEBUG_KEYS, scenes, WINDOW])

func _fill(block: HBoxContainer, sections: Array) -> void:
	for i in 2:
		var column := block.get_child(i) as Label
		var text := PackedStringArray()
		for section in sections:
			if not text.is_empty(): text.append("")
			for pair in section:
				text.append(pair[i])
		column.text = "\n".join(text)
	block.reset_size()
