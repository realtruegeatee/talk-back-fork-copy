extends SceneTree


func _initialize() -> void:
	call_deferred("_test")


func _test() -> void:
	var game: Node3D = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.city.set_process(false)
	for person in game.pedestrians:
		person.set_physics_process(false)
		person.global_position = Vector3(20, 0, 20)
	var npc: CharacterBody3D = game.pedestrians[5]
	npc.global_position = Vector3(2, 0.1, -3)
	npc.guard_skill = 0.0
	npc.hp = 1.0
	npc.punched(2.0)
	await process_frame
	await physics_frame
	assert(npc.knocked_out and is_instance_valid(npc.ragdoll))
	var ragdoll: Node3D = npc.ragdoll
	for bone in ragdoll.simulator.get_children():
		assert(bone.get_bone_id() >= 0 and bone.is_simulating_physics())
	var torso: PhysicalBone3D = ragdoll.simulator.get_node("Physical_Torso")
	var initial := torso.global_position
	await create_timer(2.0).timeout
	assert(torso.global_position.y < initial.y - 0.5)
	assert(torso.global_position.y > -0.02 and torso.global_position.y < 0.8)
	assert(ragdoll.ready_to_apply and ragdoll.has_landed())
	var head_index: int = ragdoll.proxy.find_bone("Head")
	var leg_index: int = ragdoll.proxy.find_bone("LowerLeg.L")
	assert(ragdoll.poses[head_index].origin.distance_to(ragdoll.poses[leg_index].origin) > 0.15)
	game.player.global_position = Vector3(300, 0.1, 260)
	var before := torso.global_position
	game.city._recenter()
	var shifted := torso.global_position
	assert(shifted.distance_to(before - Vector3(320, 0, 256)) < 0.01)
	await physics_frame
	assert(torso.global_position.distance_to(shifted) < 1.0)
	npc._get_up()
	await create_timer(1.0).timeout
	assert(not npc.knocked_out and not npc.collider.disabled and not npc.fighting and npc.subdued)
	game.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	print("PASS: physical knockout, ground contact, origin shift and recovery")
	quit()
