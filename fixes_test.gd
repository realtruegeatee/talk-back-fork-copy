extends SceneTree


func _initialize() -> void:
	call_deferred("_test")


func _test() -> void:
	var game: Node3D = load("res://main.tscn").instantiate()
	root.add_child(game)
	await physics_frame
	await physics_frame
	var props := get_nodes_in_group("world_props") + get_nodes_in_group("street_props")
	assert(props.size() >= 13)
	for body in props:
		var shape: CollisionShape3D
		for child in body.get_children():
			if child is CollisionShape3D:
				shape = child
		assert(shape != null and shape.shape is BoxShape3D)
		assert(shape.shape.size.length() > 0.2)
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape.shape
		query.transform = body.global_transform * shape.transform
		var hits := game.get_world_3d().direct_space_state.intersect_shape(query, 64)
		assert(hits.any(func(hit: Dictionary) -> bool: return hit.collider == body))
	var player: CharacterBody3D = game.player
	var query := PhysicsRayQueryParameters3D.create(Vector3(-20, 1, -5), Vector3(-20, 1, -12))
	var excluded: Array[RID] = [player.get_rid()]
	for npc in game.pedestrians:
		excluded.append(npc.get_rid())
		assert(npc.collision_layer != 0 and npc.collider is CollisionShape3D)
	query.exclude = excluded
	var wall_hit := game.get_world_3d().direct_space_state.intersect_ray(query)
	assert(not wall_hit.is_empty() and wall_hit.collider.is_in_group("world_props"))
	assert(player.spring_arm is SpringArm3D)
	var obstacle := StaticBody3D.new()
	obstacle.collision_layer = 1 # like a passer-by: the camera ignores it
	game.add_child(obstacle)
	obstacle.global_position = player.spring_arm.global_position + player.spring_arm.global_basis.z * 1.4
	var obstacle_shape := CollisionShape3D.new()
	var obstacle_box := BoxShape3D.new()
	obstacle_box.size = Vector3(3.0, 3.0, 0.3)
	obstacle_shape.shape = obstacle_box
	obstacle.add_child(obstacle_shape)
	for i in range(3):
		await physics_frame
	assert(player.spring_arm.get_hit_length() > player.spring_arm.spring_length - 0.2)
	obstacle.collision_layer = 3
	for i in range(3):
		await physics_frame
	assert(player.spring_arm.get_hit_length() < player.spring_arm.spring_length - 0.2)
	obstacle.queue_free()
	await physics_frame
	assert(player.SPRINT_SPEED == player.WALK_SPEED * 2.5)
	for name in ["m_walk", "m_run", "m_sprint", "jump_start", "jump_loop", "jump_land"]:
		assert(player.character_animation.has_animation(name), "Missing clip " + name)
		assert(player.character_animation.get_animation(name).get_track_count() >= 10)
	for i in range(60):
		if player.is_on_floor():
			break
		await physics_frame
	assert(player.is_on_floor())
	var initial_y := player.global_position.y
	player.jump_requested = true
	var max_y := initial_y
	for i in range(60):
		await physics_frame
		max_y = maxf(max_y, player.global_position.y)
	assert(max_y > initial_y + 0.6)
	var npc: CharacterBody3D = game.pedestrians[0]
	npc.guard_skill = 0.0
	npc.hp = 1.0
	npc.punched(2.0)
	assert(npc.knocked_out)
	await create_timer(0.6).timeout
	assert(is_instance_valid(npc.ragdoll))
	assert(npc.ragdoll.simulator.get_node("Physical_Torso").is_simulating_physics())
	npc._get_up()
	await create_timer(1.0).timeout
	assert(not npc.knocked_out and not npc.fighting and npc.subdued and npc.hp == 3)
	print("PASS: solid props, NPC collision, spring arm, sprint clips, jump and knockout recovery")
	game.queue_free()
	await process_frame
	quit()
