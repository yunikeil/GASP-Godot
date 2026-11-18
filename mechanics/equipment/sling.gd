extends Node3D

# World-space Jolt simulation. The bone drives the joint, never the dynamic body.
var anchor := AnimatableBody3D.new()
var body := RigidBody3D.new()
var joint := Generic6DOFJoint3D.new()
var _pin: Vector3
var _lift: Basis
var _last := Vector3.INF
var _previous := Quaternion.IDENTITY
var _current := Quaternion.IDENTITY
var _frame := -1

func _init(pin: Transform3D, spec: Resource) -> void:
	top_level = true
	_pin = pin.origin
	# Centre the normal-axis clearance outside the body. The muzzle can
	# lift off the back, but should not swing the same distance into it.
	_lift = Basis(Vector3.UP, signf(pin.basis.x.x) * deg_to_rad(spec.swing_lift * .45))
	anchor.name = "Anchor"
	body.name = "Body"
	joint.name = "Joint"
	anchor.position = _pin
	joint.position = _pin
	# Equipment must not push the controller, block aim rays or snag on ledges.
	for obj in [anchor, body]:
		obj.collision_mask = 0
		obj.collision_layer = 0
		add_child(obj)
	body.mass = spec.carry_mass
	body.can_sleep = false
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = spec.carry_size
	collider.shape = box
	body.add_child(collider)
	var inertia := body.mass * (box.size.z * box.size.z / 12. + _pin.length_squared())
	for axis in ["x", "y", "z"]:
		var angle: float = spec.swing_limit
		var moment := inertia
		if axis == "y": angle = spec.swing_lift * .5
		if axis == "z":
			angle = spec.swing_limit * .35
			moment *= .48
		joint.set("angular_limit_" + axis + "/lower_angle", -deg_to_rad(angle))
		joint.set("angular_limit_" + axis + "/upper_angle", deg_to_rad(angle))
		var spring: String = "angular_spring_" + axis + "/"
		var omega: float = TAU * spec.swing_frequency
		joint.set(spring + "enabled", true)
		joint.set(spring + "stiffness", moment * omega * omega)
		joint.set(spring + "damping", 2. * moment * omega * spec.swing_damping)
	joint.node_a = ^"../Anchor"
	joint.node_b = ^"../Body"
	add_child(joint)

func advance(world: Transform3D, dt: float, held: bool) -> void:
	if held:
		if not body.freeze:
			body.freeze = true
			_last = Vector3.INF
		return
	var target := world * Transform3D(_lift, _pin)
	var tick := Engine.get_physics_frames()
	var reset := tick != _frame + 1 or _last.distance_squared_to(target.origin) > 1. or dt > .1
	_frame = tick
	_last = target.origin
	if reset:
		# A kinematic teleport is a full step of travel to Jolt. Hold the
		# other end static for that step so it cannot inherit the jump.
		body.freeze = true
		anchor.global_transform = target
		body.global_transform = target.translated_local(-_pin)
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		_current = _lift.get_rotation_quaternion()
		_previous = _current
	else:
		if body.freeze:
			body.freeze = false
		_previous = _current
		var relative := anchor.global_basis.inverse() * body.global_basis
		_current = (_lift * relative).orthonormalized().get_rotation_quaternion()
		anchor.global_transform = target

func pose(rest: Transform3D, fraction: float, weight: float) -> Transform3D:
	# Rebuild the locked pivot on the interpolated bone. Copying the delayed
	# world position directly would detach the prop from a sprinting character.
	var rotation := _previous.slerp(_current, fraction)
	var turn := Basis(Quaternion.IDENTITY.slerp(rotation, weight))
	return rest * Transform3D(turn, _pin - turn * _pin)
