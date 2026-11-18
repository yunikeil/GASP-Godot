extends Node3D
const Source = preload("npc_level.json")
const Seat = preload("res://mechanics/character/full_body/bench_action.gd")
const Controller = preload("res://mechanics/character/full_body/controller.gd")
const Bench = preload("bench.res")
var slots: Array[Marker3D] = []
var people: Array[CharacterBody3D] = []
var actors := []
var lab
var player_action := Seat.new()
var rng := RandomNumberGenerator.new()

func setup(scene):
	lab = scene
	rng.seed = 57
	lab.get_node("FullBody").seat = player_action
	for row in Source.data.benches:
		var b := StaticBody3D.new()
		b.position = Vector3(row[0],0.,row[1])
		b.rotation.y = deg_to_rad(row[2])
		add_child(b)
		var surface := MeshInstance3D.new()
		surface.mesh = Bench
		surface.basis = Basis(Vector3.UP,PI*.5)*Basis(Vector3.RIGHT,-PI*.5)
		b.add_child(surface)
		var shape := CollisionShape3D.new()
		shape.shape = surface.mesh.create_trimesh_shape()
		shape.transform = surface.transform
		b.add_child(shape)
		for offset in [-.45,.45]:
			var point := Marker3D.new()
			point.position.x = offset
			b.add_child(point)
			slots.append(point)
	_spawn.call_deferred()

func _spawn():
	var source = lab.get_node("FullBody")
	for row in Source.data.agents:
		var agent := CharacterBody3D.new()
		agent.position = Vector3(row[0],.02,row[1])
		agent.rotation.y = deg_to_rad(row[2])
		add_child(agent)
		var shape := CollisionShape3D.new()
		shape.shape = source.lab.walker.capsule.duplicate()
		shape.position.y = .87
		agent.add_child(shape)
		var model := Node3D.new()
		add_child(model)
		var mesh = source.skin.instantiate()
		mesh.rotation.y = PI
		model.add_child(mesh)
		var rig = mesh.find_child("Skeleton3D",true,false)
		var c := Controller.new(source.bank,rig,source.motor)
		people.append(agent)
		actors.append({"model":model,"motion":c,"seat":Seat.new(),"target":agent.position,"wait":rng.randf_range(.2,3.),"time":0.,"point":null,"cooldown":0.})

func _nearest(pos: Vector3, limit: float) -> Marker3D:
	var choice: Marker3D
	for slot in slots:
		if slot.get_meta("occupied",false): continue
		var distance := pos.distance_to(slot.global_position)
		if distance < limit:
			limit = distance
			choice = slot
	return choice

func interact():
	if player_action.phase!=Seat.Phase.FREE:
		player_action.leave()
		return
	var w = lab.walker
	var body = lab.get_node("FullBody")
	if not w.is_on_floor() or body.traversal.active or w.crouch_slide.active: return
	var target := _nearest(w.global_position,3.)
	if target==null:
		lab.get_node("Caption").say("E  ·  Move closer to an empty seat",1.5)
		return
	lab._crouch_toggled = false
	lab.gear.loadout.select(&"")
	player_action.enter(w,body.controller,target,Source.data.entries)

func _physics_process(dt: float):
	if not lab: return
	var motor = lab.get_node("FullBody").motor
	for i in people.size():
		var a := people[i]
		var item: Dictionary = actors[i]
		var c: Controller = item.motion
		var seat: Seat = item.seat
		item.cooldown -= dt
		if seat.phase!=Seat.Phase.FREE:
			if seat.phase==Seat.Phase.SEATED:
				item.wait -= dt
				if item.wait<=0.: seat.leave()
			seat.advance(dt,a,c,false,false)
			if seat.phase==Seat.Phase.FREE:
				item.cooldown = 5.
				item.wait = 0.
				item.time = 0.
		else:
			item.time -= dt
			item.wait -= dt
			if item.wait<=0. and item.time<=0.:
				var point := _nearest(a.position,10.) if item.cooldown<=0. else null
				item.point = point
				if point:
					item.target = point.to_global(Vector3(0.,0.,-1.6))
				else:
					item.target = Vector3(0.,0.,-8.)+Vector3.FORWARD.rotated(Vector3.UP,rng.randf()*TAU)*rng.randf_range(1.,10.)
				item.time = 10.
			var dir := Vector3.ZERO
			if item.wait<=0.:
				var distance: Vector3 = (item.target-a.position).slide(Vector3.UP)
				if distance.length()>.32:
					dir = distance.normalized()
					if a.is_on_wall():
						dir = dir.slide(a.get_wall_normal()).normalized()
				else:
					item.time = 0.
					item.wait = 3.
					if item.point and seat.enter(a,c,item.point,Source.data.entries):
						item.wait = 5.
						continue
			a.velocity = motor.advance(a.velocity.slide(Vector3.UP),dir,motor.walk,dt)+Vector3.DOWN*.3
			a.move_and_slide()
			if not dir.is_zero_approx(): a.rotation.y = atan2(-dir.x,-dir.z)
			c.update(dt,a.position,a.rotation.y,a.velocity.slide(Vector3.UP),dir*motor.walk,false,-1.,0.,0.)
		item.model.global_transform = Transform3D(Basis(Vector3.UP,c.yaw),c.origin)
