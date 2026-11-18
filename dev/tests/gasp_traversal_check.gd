extends "res://dev/tests/gasp_test.gd"

func test():
	var lab = preload("res://scenes/demos/default_level.tscn").instantiate()
	root.add_child(lab)
	await frames(32)
	lab.set_physics_process(false)
	var cmd = lab.input_sample
	cmd.active = true
	var body = lab.get_node("FullBody")
	var w = lab.walker
	for row in [
		["Hurdle",-24.,0.,-32.,0],["Mantle",-22.,0.,-32.,0],["Climb",-16.,0.,-32.,0],
		["Vault",-16.,2.5,-47.8,0],["Vault",-16.,2.5,-47.8,1],["Hurdle",-24.,0.,-32.,1],["Climb",-16.,0.,-32.,1],
		["Hurdle",-24.,0.,-32.,2],["Mantle",-22.,0.,-32.,2],["Climb",-16.,0.,-32.,2],
		["Mantle",-22.,0.,-32.,1],["Hurdle",-8.,0.,-32.,2],
		["Catch",7.,3.2,-40.2,3],["Catch",9.,3.2,-40.2,3],
	]:
		cmd.axis = Vector2.ZERO
		cmd.sprint = false
		cmd.jump = false
		var distance: float = [.68,2.1,7.5,7.][row[4]]
		w.position = Vector3(row[1],row[2]+.01,row[3]+distance)
		w.rotation.y = 0.
		w.velocity = Vector3.ZERO
		w.reset_momentum()
		w.traveller.orbit.reset(0.,-.18)
		await frames(15)
		if row[4]!=0: cmd.axis = Vector2.UP
		cmd.sprint = row[4]==2
		body.normal_run = row[4]==3
		var near: float = [.78,.86,1.67,4.52][row[4]]
		for t in 100:
			if w.position.z-row[3] < near: break
			await physics_frame
		var action = body.traversal
		var started := false
		var end: Vector3
		var highest := 0.
		var speed := 0.
		var prev: Vector3 = w.position
		var visible: Vector3 = body.controller.origin
		var visual_step := 0.
		var hands := INF
		var key := ""
		for i in 220:
			cmd.jump = i == 0
			cmd.jump_held = row[4]==3 and not started
			await physics_frame
			if action.active:
				highest = maxf(highest,w.position.y)
				speed = maxf(speed,prev.distance_to(w.position))
				visual_step = maxf(visual_step,visible.distance_to(body.controller.origin))
				if not started:
					started = true
					key = body.controller.player.current.key
				var rig: Skeleton3D = body.rig
				for hand in ["hand_l","hand_r"]:
					var point := rig.global_transform*rig.get_bone_global_pose(rig.find_bone(hand)).origin
					hands = minf(hands,Vector2(point.z-row[3],point.y-action.probe.edge.y).length())
				end = w.position
			elif started:
				break
			prev = w.position
			visible = body.controller.origin
		print(row[0]," ",row[4]," ",key," exit ",end," step ",snappedf(speed,.01)," root ",snappedf(visual_step,.01)," wrist ",snappedf(hands,.01)," peak ",highest)
		check(started and key.begins_with(row[0]),"Wrong action "+str(row))
		check(not action.active,"Stuck")
		# UE releases the running climb 9.8 cm beyond the lip. Verify that
		# it clears the rest under player control, including the vault descent.
		check(end.z < row[3], "Released before crossing the lip")
		if row[0]=="Vault":
			check(not w.is_on_floor() and w.velocity.y<0., "Missing vault fall")
			for tick in 90:
				if w.is_on_floor(): break
				await physics_frame
			end = w.position
		else:
			await frames(12)
		check(w.position.z < row[3]-.31, "Did not clear lip")
		check(visual_step<.28 and speed<.31,"Discontinuous motion")
		check(hands < .20, "Lost contact with lip")
		var floor_y: float = {"Hurdle":0., "Mantle":1., "Climb":2.5, "Vault":0., "Catch":5.}[row[0]]
		check(absf(end.y-floor_y)<.035,"Wrong landing elevation")
		await frames(12)
	cmd.sprint = false
	cmd.axis = Vector2.ZERO
	cmd.jump = false
	var course = lab.get_node("Course")
	check(course.pads.size()==15 and get_nodes_in_group("traversable").size()==28,"Incomplete course")
	for i in course.pads.size():
		w.velocity = Vector3.ZERO
		w.reset_momentum()
		w.position = course.pads[i] + Vector3.UP*.01
		await frames(36)
		check(w.position.distance_to(course.destinations[i])<.05,"Bad teleporter "+str(i))
	var obstacle := StaticBody3D.new()
	var ceiling := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.,.15,1.)
	ceiling.shape = box
	obstacle.add_child(ceiling)
	lab.add_child(obstacle)
	obstacle.position = Vector3(-22.,2.31,-32.6)
	w.position = Vector3(-22.,.01,-31.25)
	w.velocity = Vector3.ZERO
	w.reset_momentum()
	await frames(14)
	check(not body.traversal.probe.find(w,w.capsule,Vector3.FORWARD,1.1,false),"Climbed into low ceiling")
	w.position = Vector3(-16.,.01,-31.35)
	await frames(12)
	cmd.jump = true
	await frames(2)
	cmd.jump = false
	check(body.traversal.active,"Missing reset case")
	w.position = Vector3(0.,.01,0.)
	w.velocity = Vector3.ZERO
	w.reset_momentum()
	await frames(5)
	check(not body.traversal.active and w.position.length()<.05,"Traversal continued after reset")
	lab.set_physics_process(true)
	w.position = Vector3(-16.,.01,-31.33)
	w.velocity = Vector3.ZERO
	w.reset_momentum()
	lab.gear.loadout.select(&"carbine")
	await frames(75)
	check(lab.gear.loadout.held, "Unable to equip carbine")
	await tap(KEY_SPACE)
	await frames(15)
	check(body.traversal.active,"Space did not start climb")
	var gun: Node3D = lab.gear.visuals[&"carbine"][0]
	var mount: Node3D = lab.gear.mounts[&"Back"]
	check(gun.transform.is_equal_approx(mount.transform),"Carbine remained in climbing hand")
	await frames(155)
	check(not body.traversal.active and lab.gear.loadout.held and not gun.transform.is_equal_approx(mount.transform),"Did not re-equip after climb")
	check(mouse == Input.mouse_mode,"Mouse capture")
	print("Checked 15 pads, blocked clearance and reset. Passed ",not failed)
	lab.queue_free()
	await frames(3)
	quit(1 if failed else 0)
