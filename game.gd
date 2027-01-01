extends Node3D

const PlayerScript = preload("res://player.gd")
const PedestrianScene = preload("res://pedestrian.tscn")
const CityStream = preload("res://city_stream.gd")
const SeatScript = preload("res://seat.gd")
const PoliceScript = preload("res://police.gd")
const HudScript = preload("res://hud.gd")
const Daylight = preload("res://daylight.gd")
const EffectsScript = preload("res://effects.gd")
const SoundScript = preload("res://sound.gd")
const TrafficScript = preload("res://traffic.gd")
const CityBuilder = preload("res://city_builder.gd")

const RESIDENTS := 60
const START := Vector3(-6.1, 0.15, 9.2)
const CELL := 8.0

var player: CharacterBody3D
var pedestrians: Array[CharacterBody3D] = []
var dialogue: Dictionary
var hud: CanvasLayer
var world_environment: WorldEnvironment
var mouse_sensitivity := 0.003
var rng := RandomNumberGenerator.new()
var last_lines := {}
var debug_npcs := false
var next_attack_at := 0
var city: Node
var base_block: Node3D
var police: Node3D
var sun: DirectionalLight3D
var sound: Node3D
var effects: Node3D
var traffic: Node3D
var cells := {}
var cell_age := 99
var incident_id := 0
var speech_bubble: Control
var speech_actor: Node3D
var speech_time := 0.0
var pending_reply: Dictionary = {}


func _ready() -> void:
	DisplayServer.window_set_title("Talk Back - elevenlabs.io")
	rng.randomize()
	var file := FileAccess.open("res://dialogue.json", FileAccess.READ)
	if file == null:
		push_error("Cannot open dialogue.json")
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		push_error("Invalid dialogue.json")
		return
	dialogue = parsed
	world_environment = WorldEnvironment.new()
	world_environment.environment = Daylight.environment()
	add_child(world_environment)
	sun = Daylight.sun()
	add_child(sun)
	sound = SoundScript.new()
	sound.setup(self)
	add_child(sound)
	effects = EffectsScript.new()
	add_child(effects)
	hud = HudScript.new()
	hud.setup(self)
	add_child(hud)
	city = CityStream.new()
	city.setup(self)
	base_block = city.build_base()
	player = PlayerScript.new()
	player.game = self
	add_child(player)
	player.global_position = START
	player.pivot.global_position = START + player.HEAD_HEIGHT
	player.reset_physics_interpolation()
	police = PoliceScript.new()
	police.setup(self)
	add_child(police)
	speech_bubble = hud.bubble
	_spawn_residents()
	traffic = TrafficScript.new()
	traffic.setup(self)
	add_child(traffic)
	add_child(city)
	effects.warm_up()


## People of the home block, spread over its four corners; some sit down.
func _spawn_residents() -> void:
	var spots := RandomNumberGenerator.new()
	spots.seed = 7
	for i in RESIDENTS:
		var along := spots.randf_range(8.0, 30.5) * (-1.0 if i % 2 == 0 else 1.0)
		var across := spots.randf_range(5.3, 6.8) * (-1.0 if i % 4 < 2 else 1.0)
		var spot := Vector3(along, CityBuilder.CURB, across) if i % 5 < 3 else Vector3(across, CityBuilder.CURB, along)
		if spot.distance_to(START) < 3.5:
			spot.x = -spot.x
		spawn_pedestrian(spot, i + 1)
	var seats := get_tree().get_nodes_in_group("seats")
	for i in mini(seats.size(), 4):
		pedestrians[i].sit_at(seats[i], 0)


func spawn_pedestrian(position: Vector3, id: int, block: Vector3 = Vector3.ZERO) -> CharacterBody3D:
	var npc: CharacterBody3D = PedestrianScene.instantiate()
	npc.game = self
	npc.person_id = id
	add_child(npc)
	npc.global_position = position
	npc.set_route_origin(position, block)
	npc.reset_physics_interpolation()
	pedestrians.append(npc)
	return npc


func add_seat(parent: Node3D, pos: Vector3, seat_kind: String, yaw: float = 0.0) -> Node3D:
	var seat := SeatScript.new()
	seat.kind = seat_kind
	seat.position = pos
	seat.rotation.y = yaw
	parent.add_child(seat)
	return seat


func nearest_seat(actor: Node3D, maximum: float = 3.0) -> Node3D:
	var best: Node3D
	var distance := maximum
	for seat in get_tree().get_nodes_in_group("seats"):
		if seat.available_slot() < 0:
			continue
		var current: float = actor.global_position.distance_to(seat.global_position)
		if current < distance:
			best = seat
			distance = current
	return best


## Walkable height; the origin only ever moves by whole blocks.
func ground_height(position: Vector3) -> float:
	return CityBuilder.ground_height(position)


func can_cross(axis: int) -> bool:
	return traffic.can_cross(axis) if is_instance_valid(traffic) else true


## The player always wakes up on the corner of the block they are in.
func spawn_point() -> Vector3:
	var block := Vector3(roundf(player.global_position.x / CityBuilder.SIZE), 0, roundf(player.global_position.z / CityBuilder.SIZE)) * CityBuilder.SIZE
	return block + START


func _physics_process(_delta: float) -> void:
	cell_age += 1
	if cell_age >= 6:
		_sort_people()


## Everybody is filed under the 8 m cells they are close to.
func _sort_people() -> void:
	cell_age = 0
	cells.clear()
	_file(player)
	for npc in pedestrians:
		if is_instance_valid(npc) and npc.visible:
			_file(npc)


func _file(person: Node3D) -> void:
	var x := person.global_position.x / CELL
	var z := person.global_position.z / CELL
	for i in range(floori(x - 0.25), floori(x + 0.25) + 1):
		for j in range(floori(z - 0.25), floori(z + 0.25) + 1):
			var key := Vector2i(i, j)
			if cells.has(key):
				cells[key].append(person)
			else:
				cells[key] = [person]


## People within about two metres of a position, the player included.
func near_people(position: Vector3) -> Array:
	return cells.get(Vector2i(floori(position.x / CELL), floori(position.z / CELL)), [])


func people_within(position: Vector3, radius: float) -> Array:
	var result := []
	var limit := radius * radius
	for x in range(floori((position.x - radius) / CELL), floori((position.x + radius) / CELL) + 1):
		for z in range(floori((position.z - radius) / CELL), floori((position.z + radius) / CELL) + 1):
			for person in cells.get(Vector2i(x, z), []):
				if is_instance_valid(person) and not result.has(person) and person.global_position.distance_squared_to(position) < limit:
					result.append(person)
	return result


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		debug_npcs = not debug_npcs


func _process(delta: float) -> void:
	if not is_instance_valid(speech_bubble):
		return
	speech_time = maxf(0.0, speech_time - delta)
	if not pending_reply.is_empty() and speech_time <= 1.9:
		var reply := pending_reply
		pending_reply = {}
		if is_instance_valid(reply.actor):
			_show_line(reply.speaker, reply.text, reply.actor)
	speech_bubble.visible = speech_time > 0.0 and is_instance_valid(speech_actor)
	if speech_bubble.visible:
		var camera := get_viewport().get_camera_3d()
		if camera:
			speech_bubble.follow(camera, speech_actor.get_global_transform_interpolated().origin + Vector3.UP * _head_height(speech_actor), delta)


func _head_height(actor: Node3D) -> float:
	if is_instance_valid(actor.get("sitting_seat")):
		return 1.5
	return 0.9 if actor.get("knocked_out") == true else 2.02


func request_attack(_npc: CharacterBody3D) -> bool:
	var now := Time.get_ticks_msec()
	if now < next_attack_at:
		return false
	next_attack_at = now + 650
	return true


func notify_violence(source: CharacterBody3D) -> void:
	incident_id += 1
	for npc in pedestrians:
		if is_instance_valid(npc):
			npc.witness_fight(source)


func recruit_friend(source: CharacterBody3D) -> void:
	var closest: CharacterBody3D
	var best := 12.0
	for npc in pedestrians:
		if npc == source or npc.knocked_out or npc.subdued or npc.fighting:
			continue
		var distance: float = npc.global_position.distance_to(source.global_position)
		if distance < best:
			closest = npc
			best = distance
	if closest:
		closest.leave_seat()
		closest.fighting = true
	source.fighting = true


func say(speaker: String, line: String, actor: Node3D = null) -> void:
	if is_instance_valid(actor) and actor != player and speech_actor == player and speech_time > 1.9:
		pending_reply = {"speaker": speaker, "text": line, "actor": actor}
		return
	pending_reply = {}
	_show_line(speaker, line, actor)


func _show_line(speaker: String, line: String, actor: Node3D) -> void:
	speech_actor = actor
	var voice_duration: float = sound.say_line(speaker, line, actor)
	speech_time = maxf(3.5, voice_duration + 0.4) if is_instance_valid(actor) else 0.0
	if is_instance_valid(actor) and is_instance_valid(speech_bubble):
		speech_bubble.show_line(speaker, line, actor)
	if is_instance_valid(hud):
		hud.say(speaker, line, maxf(4.0, voice_duration + 0.4))


func line(category: String) -> String:
	var choices: Array = dialogue.get(category, [])
	if choices.is_empty():
		push_error("Missing dialogue category: " + category)
		return "..."
	var selected := rng.randi_range(0, choices.size() - 1)
	if choices.size() > 1 and selected == last_lines.get(category, -1):
		selected = (selected + rng.randi_range(1, choices.size() - 1)) % choices.size()
	last_lines[category] = selected
	return str(choices[selected])


func target_in_front(max_distance: float = 2.8) -> CharacterBody3D:
	var best: CharacterBody3D
	var best_score := -2.0
	var forward: Vector3 = -player.camera.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var candidates: Array = pedestrians.duplicate()
	if is_instance_valid(police):
		candidates.append_array(police.officers)
	for npc in candidates:
		if not is_instance_valid(npc) or npc.knocked_out:
			continue
		var offset: Vector3 = npc.global_position - player.global_position
		offset.y = 0.0
		var distance := offset.length()
		if distance > max_distance or distance < 0.01:
			continue
		var facing := forward.dot(offset.normalized())
		var score := facing - distance * 0.08
		if facing > 0.35 and score > best_score:
			best = npc
			best_score = score
	return best
