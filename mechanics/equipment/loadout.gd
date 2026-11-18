extends RefCounted

const Item = preload("res://mechanics/equipment/item.gd")
signal selected(id: StringName)
signal in_hand(id: StringName, held: bool)

const GRAB := .32
var slots: Dictionary[StringName,Item] = {}
var current: Item
var requested: Item
var last: Item
var progress := 0.
var aim := 0.
var aiming := false
var held: bool:
	get: return progress >= GRAB
var ready: bool:
	get: return current != null and current == requested and progress == 1.

func equip(item: Item) -> bool:
	if not item or not item.model or item.id == &"" or item.mount == &"" or slots.has(item.id):
		return false
	for other in slots.values():
		if other.mount == item.mount:
			return false
	slots[item.id] = item
	if not last:
		last = item
	return true

func unequip(id: StringName) -> void:
	var item: Item = slots.get(id)
	if not item:
		return
	slots.erase(id)
	if current == item:
		if held:
			in_hand.emit(id,false)
		progress = 0.
		current = null
	if requested == item:
		requested = null
		aiming = false
		aim = 0.
		selected.emit(&"")
	if last == item:
		last = slots.values().front() if not slots.is_empty() else null

# Selecting during a transition reverses the current reach first.
func select(id: StringName) -> bool:
	if id != &"" and not slots.has(id):
		return false
	requested = slots.get(id)
	if requested:
		last = requested
	selected.emit(id)
	return true

func set_aim(value: bool) -> void:
	if value and not aiming and not requested and last:
		select(last.id)
	aiming = value

func reset() -> void:
	if held:
		in_hand.emit(current.id,false)
	current = null
	requested = null
	progress = 0.
	aim = 0.
	aiming = false

func advance(dt: float, can_focus: bool) -> void:
	if not current:
		current = requested
	var focus := aiming and can_focus and requested != null
	aim = move_toward(aim,1. if focus else 0.,dt / .19)
	if not current:
		return
	var before := held
	if current == requested:
		progress = minf(1.,progress+dt/current.draw_time)
	else:
		progress = maxf(0.,progress-dt/current.stow_time)
	if before != held:
		in_hand.emit(current.id,held)
	if progress == 0.:
		current = null
