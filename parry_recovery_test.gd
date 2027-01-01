extends SceneTree


func _initialize() -> void:
	call_deferred("_test")


func _test() -> void:
	var game: Node3D = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.city.set_process(false)
	game.player.set_physics_process(false)
	for person in game.pedestrians:
		person.set_physics_process(false)
		person.global_position = Vector3(30, 0, 30)
	var npc: CharacterBody3D = game.pedestrians[0]
	var player: CharacterBody3D = game.player
	npc.global_position = player.global_position + Vector3(0, 0, -1.2)
	npc.has_been_hit = true
	npc.fighting = true
	npc.knocked_out = true
	npc.anger = 9
	npc.proximity = 8.0
	npc.fetch_timer = 2.0
	var down_memory: Dictionary = npc.remember()
	assert(down_memory.subdued and not down_memory.hit and not down_memory.fighting and down_memory.anger == 0)
	npc._finish_getting_up()
	assert(npc.subdued and not npc.fighting and not npc.has_been_hit and npc.anger == 0)
	npc._update_proximity(15.0, 1.0)
	npc.insulted()
	npc.bump(true)
	assert(not npc.fighting and npc.anger == 0 and npc.fetch_timer == 0.0)
	var memory: Dictionary = npc.remember()
	npc.subdued = false
	npc.restore_memory(memory)
	assert(npc.subdued and not npc.fighting)
	npc.block_timer = 0.0
	npc.dodge_timer = 0.0
	npc.punched(0.1)
	assert(not npc.subdued and npc.fighting and npc.has_been_hit)

	player.health = 100
	player._update_block(true, 0.0)
	npc.attack = "cross"
	npc.attack_windup = 0.2
	npc._resolve_attack(1.2)
	assert(player.health == 100 and npc.attack_windup == 0.0 and npc.hit_reaction_time > 0.0)
	Engine.time_scale = 1.0
	player.combat.freeze_until = 0
	assert(player.take_hit(8, npc.global_position) == "blocked" and player.health == 98)
	player._update_block(false, 0.0)
	player._update_block(true, 0.1)
	assert(player.take_hit(8, npc.global_position) == "blocked")
	player._update_block(false, 0.0)
	player._update_block(false, 0.5)
	player._update_block(true, 0.0)
	var before: int = player.health
	player.tasered(npc.global_position)
	assert(player.health == before - 1, "Tasers must not be parried")
	player._update_block(false, 0.0)
	game.queue_free()
	await process_frame
	Engine.time_scale = 1.0
	print("PASS: knockout recovery, persistent calm, renewed attack, timed parry and taser")
	quit()
