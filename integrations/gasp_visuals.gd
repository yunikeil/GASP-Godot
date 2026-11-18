extends Node

const MODELS := preload("res://mechanics/character/full_body/visuals.scn")
const LABELS := ["UEFN Mannequin","Manny","Quinn"]

var _skins: Array[MeshInstance3D] = []
var _selected := 0

func attach(body: Node) -> void:
	var rig := body.get("rig") as Skeleton3D
	if not is_instance_valid(rig) or not _skins.is_empty():
		return
	var primary := rig.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D
	_skins.append(primary)
	var collection := MODELS.instantiate()
	for label in LABELS.slice(1):
		var skin := collection.get_node(label) as MeshInstance3D
		skin.hide()
		skin.owner = null
		skin.reparent(rig,false)
		skin.skeleton = NodePath("..")
		_skins.append(skin)
	collection.free()

func cycle() -> String:
	if not _skins.is_empty():
		_skins[_selected].hide()
		_selected = (_selected+1)%_skins.size()
		_skins[_selected].show()
	return LABELS[_selected]
