extends "res://dev/tests/gasp_test.gd"

const NATIVE := "res://scenes/demos/default_level.tscn"
var shots := 0
var worst := 0.
var error := 0.

func button(index: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func measure(lab, id: StringName) -> void:
	var gear = lab.gear
	var item: Node3D = gear.visuals[id][0]
	check(gear.loadout.ready and gear.loadout.current.id == id,"Wrong item")
	check(gear._slings[id].body.freeze, "Held weapon still simulating")
	check(lab.get_node("FullBody").active and lab.model.find_children("*","Skeleton3D",true,false).size()==1,"Unexpected rig change")
	for i in 20:
		await physics_frame
		for arm in [gear.left,gear.right]:
			var mark := item.get_node("Grip" if arm == gear.right else "Support")
			var point: Vector3 = arm.rig.global_transform*arm.rig.get_bone_global_pose(arm.wrist).origin
			worst = maxf(worst,point.distance_to(mark.global_position))
		var muzzle := item.get_node("Muzzle")
		error = maxf(error,rad_to_deg((-muzzle.global_basis.z).angle_to(gear.target-muzzle.global_position)))
	check(not gear.blocked and lab.reticle.visible,"Missing aim or false obstruction")

# A wrist can coincide exactly with the grip while the hand folds back
# through the forearm. Check the swept pose and fingers independently.
func rifle_cycle(lab) -> void:
	var gear = lab.gear
	var state = gear.loadout
	var gun: Node3D = gear.visuals[&"carbine"][0]
	var bend := Vector2.ZERO
	var elbow := 180.
	var clearance := INF
	# In spine space X is up, Y is back and Z is right.
	var spine: Transform3D = gear.right.pose(gear.right.rig.find_bone("spine_03"))
	var carry: Basis = spine.basis.inverse() * gun.basis
	check(carry.z.x > .7 and carry.z.z > .38 and absf(carry.x.y) > .95,
		"Stowed rifle should lie flat across the back with the stock towards the right shoulder")
	state.select(&"carbine")
	for i in 156:
		if i == 55: state.set_aim(true)
		if i == 90: state.set_aim(false)
		if i == 104: state.select(&"")
		await physics_frame
		for arm in [gear.right,gear.left]:
			var shoulder: Vector3 = arm.pose(arm.upper).origin
			var joint: Vector3 = arm.pose(arm.lower).origin
			var hand: Transform3D = arm.pose(arm.wrist)
			var forward := -hand.basis.x if arm == gear.right else hand.basis.x
			var angle := rad_to_deg(forward.angle_to(hand.origin-joint))
			elbow = minf(elbow,rad_to_deg((hand.origin-joint).angle_to(shoulder-joint)))
			if arm == gear.right:
				bend.x = maxf(bend.x,angle)
				var butt := gun.transform*Vector3(0,.044,.32)
				var closest := Geometry3D.get_closest_point_to_segment(butt,shoulder,joint)
				clearance = minf(clearance,butt.distance_to(closest))
			else:
				bend.y = maxf(bend.y,angle)
		if i in [54,84]:
			check(state.ready,"Rifle not ready")
			var arm = gear.left
			var local := gun.transform.affine_inverse()
			var thumb: Vector3 = local*arm.pose(arm.rig.find_bone("thumb_03_l")).origin
			var index: Vector3 = local*arm.pose(arm.rig.find_bone("index_03_l")).origin
			var palm: Vector3 = local*arm.pose(arm.rig.find_bone("middle_01_l")).origin
			check(thumb.x < -.028 and index.x > .028 and palm.y < .024 and palm.z < -.18,
					"Support hand does not wrap under the fore-end")
	check(not state.current,"Incomplete stow")
	check(bend.x < 45. and bend.y < 48. and elbow > 62.,"Folded arm during rifle transfer")
	check(clearance > .045,"Stock crossed upper arm")
	print("Rifle peak wrist bend R/L ",bend," minimum elbow angle ",elbow," stock clearance ",clearance)

func stock_contact(lab) -> void:
	var gear = lab.gear
	var arm = gear.right
	var gun: Node3D = gear.visuals[&"carbine"][0]
	var pad := gun.get_node("Butt")
	var support := gun.get_node("Support")
	var orbit = lab.walker.traveller.orbit
	var worst_contact := 0.
	var worst_support := 0.
	gear.loadout.select(&"carbine")
	await frames(56)
	for i in 145:
		match i:
			4: gear.loadout.set_aim(true)
			27: gear.trigger()
			42: orbit.reset(0.,.5)
			68: orbit.reset(0.,-.6)
			91: orbit.reset(-1.3,-.08)
			116: gear.loadout.set_aim(false)
		await physics_frame
		var shoulder: Vector3 = arm.pose(arm.upper).origin
		var relative := gun.transform.affine_inverse()*shoulder
		# The UEFN shoulder cap has a radius of 63 mm. Check that the
		# pad stays on the front of it even when the grip is constrained.
		var delta: Vector3 = pad.position-relative
		worst_contact = maxf(worst_contact,absf(delta.length()-.063))
		var wrist: Vector3 = gear.left.pose(gear.left.wrist).origin
		worst_support = maxf(worst_support,wrist.distance_to(gun.transform*support.position))
		if delta.z > -.05:
			check(false,"Stock slipped around the side of the shoulder")
			break
	check(worst_contact < .003 and worst_support < .006,"Lost stock contact or fore-end grip")
	print("Stock radial error (mm) ",worst_contact*1000.," support error (mm) ",worst_support*1000.)
	gear.loadout.select(&"")
	orbit.reset(0.,-.18)
	await frames(60)

func carried_motion(lab) -> void:
	lab.set_physics_process(false)
	var gear = lab.gear
	var cmd = lab.input_sample
	var walker = lab.walker
	cmd.active = true
	cmd.axis = Vector2.ZERO
	walker.position = Vector3(24.,.01,70.)
	walker.traveller.orbit.reset(0.,-.18)
	walker.reset_momentum()
	await frames(32)
	var ids := [&"carbine", &"sidearm"]
	var bones := [gear._spine, gear._hips]
	var anchors: Array[Vector3] = []
	var initial: Array[Basis] = []
	var joint_drift := 0.
	var lift := Vector2.ZERO
	for k in 2:
		var gun: Node3D = gear.visuals[ids[k]][0]
		var bone: Transform3D = gear.global_transform * gear.right.pose(bones[k])
		anchors.append(bone.affine_inverse() * gun.get_node("Sling").global_position)
		initial.append(bone.basis.inverse() * gun.global_basis)
		var sim = gear._slings[ids[k]]
		check(sim.body is RigidBody3D and not sim.body.freeze and sim.joint is Generic6DOFJoint3D, "Missing suspension physics")
	var peak := Vector2.ZERO
	var drift := 0.
	for i in 370:
		match i:
			0: cmd.axis = Vector2.UP
			96: cmd.sprint = true
			206: cmd.jump = true
			207: cmd.jump = false
			279: cmd.axis = Vector2(1.,-.6).normalized()
			308: cmd.axis = Vector2.ZERO
		await physics_frame
		for k in 2:
			var id: StringName = ids[k]
			var gun: Node3D = gear.visuals[id][0]
			var bone: Transform3D = gear.global_transform * gear.right.pose(bones[k])
			var pin: Vector3 = gun.get_node("Sling").global_position
			var sim = gear._slings[id]
			var grip: Vector3 = sim.body.global_transform * gun.get_node("Sling").position
			joint_drift = maxf(joint_drift, grip.distance_to(sim.anchor.global_position))
			var relative: Basis = initial[k].inverse() * bone.basis.inverse() * gun.global_basis
			var angles := relative.get_euler(EULER_ORDER_XYZ) * 180. / PI
			lift[k] = maxf(lift[k], absf(angles.y))
			drift = maxf(drift, pin.distance_to(bone * anchors[k]))
			peak[k] = maxf(peak[k], absf(angles.x))
	check(drift < .0001, "Stowed item separated from its bone")
	check(joint_drift < .025, "Physics joint separated under load")
	check(peak.x > 10. and peak.y > 5. and peak.x < 45. and peak.y < 35., "Missing or unstable swing")
	check(lift.x > 3. and lift.y > 2., "Suspension only moves on one axis")
	walker.position = Vector3.ZERO
	await physics_frame
	for id in ids:
		var sim = gear._slings[id]
		check(sim.body.angular_velocity.length() < .01, "Teleport kicked the sling")
	await frames(5)
	for id in ids:
		var sim = gear._slings[id]
		check(not sim.body.freeze and sim.body.linear_velocity.length() < 2. and sim.body.angular_velocity.length() < 5., "Suspension failed to resume after teleport")
		var spec = gear.loadout.slots[id]
		gear.unequip(id)
		check(not is_instance_valid(sim) and not gear._slings.has(id), "Stale physics body")
		check(gear.equip(spec), "Failed to reattach item")
	print("Swing/lift (degrees) ", peak, lift, " pin and solver drift (mm) ", drift * 1000., " / ", joint_drift * 1000.)

func test():
	var lab = load(NATIVE).instantiate()
	root.add_child(lab)
	current_scene = lab
	await frames(110)
	# The parallax probe belongs only to this test.
	var obstacle := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var disk := CylinderShape3D.new()
	disk.height = .063
	disk.radius = .57
	shape.shape = disk
	shape.rotation.x = PI*.5
	obstacle.position = Vector3(2.24,1.22,-8.7)
	obstacle.add_child(shape)
	lab.add_child(obstacle)
	await rifle_cycle(lab)
	await stock_contact(lab)
	lab.gear.fired.connect(func(_origin,impact):
		shots += 1
		check(absf(impact.z+8.67)<.03,"Missed range target"))
	lab.walker.traveller.orbit.reset(-.20,-.03)
	button(MOUSE_BUTTON_RIGHT,true)
	await frames(68)
	await measure(lab,&"carbine")
	check(absf(lab.gear.target.z+8.67)<.03,"Wrong aim point")
	button(MOUSE_BUTTON_LEFT,true)
	button(MOUSE_BUTTON_LEFT,false)
	await frames(20)
	check(shots==1,"Expected a single shot")
	await tap(KEY_2)
	await frames(95)
	await measure(lab,&"sidearm")
	await tap(KEY_V)
	await frames(45)
	# The camera clears the board on the left while the barrel still
	# points through it. Neither cursor nor shot may ignore that edge.
	check(lab.gear.target.z < -20. and lab.gear.blocked and lab.reticle.blocked,"Missed parallax obstruction")
	button(MOUSE_BUTTON_LEFT,true)
	button(MOUSE_BUTTON_LEFT,false)
	await frames(5)
	check(shots == 1,"Shot through a blocked muzzle")
	lab.walker.traveller.orbit.reset(.48,-.05)
	await frames(45)
	await measure(lab,&"sidearm")
	button(MOUSE_BUTTON_RIGHT,false)
	await tap(KEY_H)
	await frames(60)
	check(not lab.gear.loadout.current and not lab.reticle.visible,"Failed to stow")
	for item in lab.gear.loadout.slots.values():
		var marker: Marker3D = lab.gear.mounts[item.mount]
		check(marker.transform.is_equal_approx(lab.gear.visuals[item.id][0].transform),"Detached weapon")
	check(worst<.006 and error<.12,"Grip or aim drift")
	await carried_motion(lab)
	check(mouse == Input.mouse_mode,"Mouse capture")
	print("Grip error (m) ",worst," bore error (deg) ",error," shots ",shots," passed ",not failed)
	if current_scene: current_scene.queue_free()
	await frames(2)
	quit(1 if failed else 0)
