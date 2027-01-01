extends Node3D

## All sound: pooled one-shots with variations, loops on moving things, street
## ambience and interface sounds. Volumes live on four audio buses.

signal played(name: String)

const FOLDER := "res://assets/audio/"
const CLIPS := {
	"punch": 6, "punch_heavy": 4, "block": 3, "body_fall": 3, "whoosh": 3, "hurt_m": 7, "hurt_f": 7, "cloth": 3, "taser": 1, "horn": 2, "heart": 1,
	"step_stone": 6, "step_grass": 6, "step_road": 6
}
const LOOPS := ["engine", "siren", "rotor", "street"]
const BUSES := ["Effects", "Street", "Interface"]
const VOICES := 24
const HEARING := 45.0

var game: Node3D
var streams := {}
var last := {}
var pool: Array[AudioStreamPlayer3D] = []
var next := 0
var interface_player: AudioStreamPlayer
var heart: AudioStreamPlayer
var ambience: AudioStreamPlayer
var speech: AudioStreamPlayer3D
var speech_actor: Node3D


func setup(owner_game: Node3D) -> void:
	game = owner_game


static func make_buses() -> void:
	for name in BUSES:
		if AudioServer.get_bus_index(name) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, name)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")


func _init() -> void:
	make_buses()


func _ready() -> void:
	for name in CLIPS:
		streams[name] = []
		for i in CLIPS[name]:
			streams[name].append(load("%s%s_%d.ogg" % [FOLDER, name, i]))
	for name in LOOPS:
		var stream: AudioStreamOggVorbis = load(FOLDER + name + ".ogg")
		stream.loop = true
		streams[name] = [stream]
	for i in VOICES:
		var player := AudioStreamPlayer3D.new()
		player.bus = "Effects"
		player.unit_size = 5.0
		player.max_distance = HEARING
		player.attenuation_filter_cutoff_hz = 9000.0
		add_child(player)
		pool.append(player)
	interface_player = _flat("Interface", null, -4.0)
	interface_player.process_mode = Node.PROCESS_MODE_ALWAYS
	heart = _flat("Effects", streams.heart[0], -2.0)
	ambience = _flat("Street", streams.street[0], -9.0)
	ambience.process_mode = Node.PROCESS_MODE_ALWAYS
	ambience.play(randf() * 40.0)
	speech = AudioStreamPlayer3D.new()
	speech.bus = "Effects"
	speech.unit_size = 8.0
	speech.max_distance = 30.0
	add_child(speech)


func _process(_delta: float) -> void:
	if speech.playing and is_instance_valid(speech_actor):
		speech.global_position = speech_actor.global_position + Vector3.UP * 1.5


func say_line(speaker: String, text: String, actor: Node3D) -> float:
	speech.stop()
	speech_actor = null
	var voice := ""
	if is_instance_valid(actor) and actor.is_in_group("pedestrians"):
		voice = "m1"
	elif (is_instance_valid(actor) and actor.is_in_group("officers")) or speaker.begins_with("Officer "):
		voice = "officer_m"
	else:
		return 0.0
	var path := "res://assets/audio/voice/%s/%s.ogg" % [voice, text.md5_text()]
	if not ResourceLoader.exists(path):
		push_warning("Missing voice recording for: " + text)
		return 0.0
	speech.stream = load(path)
	speech_actor = actor
	speech.pitch_scale = 1.0
	if is_instance_valid(actor):
		speech.global_position = actor.global_position + Vector3.UP * 1.5
	else:
		speech.global_position = game.player.global_position + Vector3.UP
	speech.play()
	return speech.stream.get_length()


func _flat(bus: String, stream: AudioStream, db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus
	player.stream = stream
	player.volume_db = db
	add_child(player)
	return player


## Picks a variation that differs from the last one.
func _variation(name: String) -> AudioStream:
	var choices: Array = streams[name]
	var index := randi() % choices.size()
	if choices.size() > 1 and index == last.get(name, -1):
		index = (index + 1) % choices.size()
	last[name] = index
	return choices[index]


func play_at(name: String, location: Vector3, db: float = 0.0, pitch: float = 1.0) -> void:
	if not streams.has(name):
		push_error("Unknown sound: " + name)
		return
	played.emit(name)
	if is_instance_valid(game) and is_instance_valid(game.player) and location.distance_squared_to(game.player.global_position) > HEARING * HEARING:
		return
	var player := pool[next]
	next = (next + 1) % pool.size()
	player.stream = _variation(name)
	player.volume_db = db
	player.pitch_scale = pitch * randf_range(0.94, 1.06)
	player.global_position = location
	player.play()


func footstep(actor: Node3D, loudness: float) -> void:
	var surface := "stone"
	if is_instance_valid(game) and is_instance_valid(game.city):
		surface = game.city.surface_at(actor.global_position)
	play_at("step_" + surface, actor.global_position, linear_to_db(maxf(loudness, 0.05)) - 9.0)


func ui(name: String) -> void:
	played.emit("ui_" + name)
	interface_player.stream = load("%sui_%s.ogg" % [FOLDER, name])
	interface_player.play()


func heartbeat() -> void:
	if not heart.playing:
		heart.play()


## Endless sound that travels with a node and dies with it.
func loop_on(parent: Node3D, name: String, db: float, distance: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = streams[name][0]
	player.bus = "Street" if name == "engine" else "Effects"
	player.volume_db = db
	player.unit_size = 6.0
	player.max_distance = distance
	parent.add_child(player)
	player.play(randf() * player.stream.get_length())
	return player
