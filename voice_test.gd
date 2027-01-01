extends SceneTree


func _initialize() -> void:
	call_deferred("_test")


func _test() -> void:
	var game: Node3D = load("res://main.tscn").instantiate()
	root.add_child(game)
	var npc: CharacterBody3D = game.pedestrians[0]
	var categories := ["punched", "attack", "close_insult", "stare", "bump", "insult_reply", "ambient", "shove", "bump_fast", "subdued", "no_defuse", "defuse_fail", "defuse_ok", "call_friends", "police_witness", "bystander_watch", "bystander_film", "bystander_cheer"]
	for category in categories:
		for line in game.dialogue[category]:
			assert(game.sound.say_line(npc.first_name, line, npc) > 0.1, "Missing recording: " + line)
	assert(game.sound.say_line(npc.first_name, "I'm calling the police.", npc) > 0.1)
	for line in game.dialogue.police_warn:
		assert(game.sound.say_line("Officer Morgan", line, null) > 0.1)
	for line in ["That's enough. You're under arrest.", "All right. Keep the peace.", "Stop moving and cooperate.", "You're under arrest.", "Fine issued. Stay out of trouble."]:
		assert(game.sound.say_line("Officer Morgan", line, null) > 0.1)
	var text: String = game.dialogue.stare[0]
	game.say(npc.first_name, text, npc)
	assert(game.sound.speech.playing and game.speech_actor == npc)
	assert(game.sound.speech.stream.resource_path.ends_with(text.md5_text() + ".ogg"))
	assert(game.hud.subtitle_time >= game.sound.speech.stream.get_length())
	game.say("Milo", "Anyway.", game.player)
	assert(not game.sound.speech.playing)
	game.queue_free()
	await process_frame
	print("PASS: every NPC line has a matching recording and bubble playback")
	quit()
