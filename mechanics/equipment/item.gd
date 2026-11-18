extends Resource

# The model supplies Grip (right wrist), optional Support (left wrist)
# and Muzzle markers. Marker -Z is forward, +Y is up. Units are metres.
@export var id: StringName
@export var model: PackedScene
@export var mount: StringName
@export_range(.25,2.,.01) var draw_time := .72
@export_range(.25,2.,.01) var stow_time := .63
@export var via := Vector3(.28,-.12,-.1) # From the dominant shoulder.
@export var low := Vector3(.025,-.235,-.29)
@export var raised := Vector3(-.06,-.07,-.29)
@export_range(-75.,0.) var low_pitch := -34.

# Optional Sling marker in the item scene. A zero limit keeps a rigid mount.
@export_group("Sling")
@export_range(.1, 15., .1, "suffix:kg") var carry_mass := 1.
@export var carry_size := Vector3(.05,.12,.25)
@export_range(0., 45., .5, "degrees") var swing_limit := 0.
@export_range(0., 30., .5, "degrees") var swing_lift := 10.
@export_range(.5, 6., .1, "suffix:Hz") var swing_frequency := 1.8
@export_range(.1, 1., .05) var swing_damping := .45
