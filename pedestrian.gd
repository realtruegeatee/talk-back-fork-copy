extends CharacterBody3D

## One passer-by. Everyday life runs on rails along the sidewalk and is cheap;
## physics, path finding and full-rate animation only start when something happens.

const HumanVisual = preload("res://human_visual.gd")
const TUNING = preload("res://npc_tuning.tres")
const RagdollProxy = preload("res://ragdoll_proxy.gd")
const Navigator = preload("res://navigator.gd")
const HandProp = preload("res://hand_prop.gd")
const BodyModifier = preload("res://body_modifier.gd")
const MEN := ["Marcus", "Theo", "Diego", "Owen", "Felix", "Andre", "Victor", "Sam", "Leon", "Hugo", "Isaac", "Nico", "Caleb", "Dennis", "Ravi"]
const WOMEN := ["Nora", "Priya", "Elena", "Jade", "Maya", "Ines", "Tessa", "Rosa", "Claire", "Zoe", "Hanna", "Lena", "Amira", "Joan", "Vera"]

enum State { IDLE, WALK, SIT, CHAT, NOTICE, ANNOYED, CONFRONT, SHOVE, FIGHT, KNOCKED_OUT, GET_UP, FETCH_FRIENDS, CALL_POLICE, RETURN_ROUTINE, FLEE, WAIT }

## Ticks between two updates for each level of detail.
const THINK := [1, 2, 6]
const NEAR := 15.0
const FAR := 38.0
const GAITS := ["walk", "walk", "walk_b", "walk_b", "walk_cool", "stroll", "walk_fast", "walk_slow"]
## Standing activities: clip, prop, weight.
const ACTIVITIES := [
	["phone", "phone", 3], ["text", "phone", 4], ["photo", "phone", 2], ["drink", "cup", 2], ["drink_idle", "cup", 2],
	["paper", "paper", 1], ["headphones", "", 1], ["idle_look", "", 2], ["idle_wait", "", 2], ["idle_stretch", "", 1],
	["idle_leg", "", 1], ["idle_scratch", "", 1], ["idle_cough", "", 1], ["idle_yawn", "", 1], ["idle_nervous", "", 1],
	["think", "", 1], ["dance", "", 1], ["dance_cool", "", 1], ["dance_silly", "", 1], ["wave", "", 1]
]
## What an attack looks like: clip contact time, wind-up, damage, reach, push direction for the victim.
const ATTACKS := {
	"jab": {"contact": 0.095, "windup": 0.18, "damage": 8, "reach": 1.9, "hit": "hit_front"},
	"cross": {"contact": 0.105, "windup": 0.22, "damage": 12, "reach": 1.9, "hit": "hit_front"},
	"hook": {"contact": 0.12, "windup": 0.24, "damage": 13, "reach": 1.8, "hit": "hit_right"},
	"body": {"contact": 0.115, "windup": 0.24, "damage": 11, "reach": 1.9, "hit": "hit_body"},
	"wild": {"contact": 0.27, "windup": 0.42, "damage": 18, "reach": 2.0, "hit": "hit_left"},
	"kick": {"contact": 0.15, "windup": 0.32, "damage": 15, "reach": 2.2, "hit": "hit_body"},
	"shove": {"contact": 0.21, "windup": 0.24, "damage": 5, "reach": 1.9, "hit": "hit_front"}
}
const STYLES := {
	"grumpy": ["shove", "cross", "wild"], "cocky": ["jab", "jab", "cross", "hook"],
	"dramatic": ["wild", "shove", "kick"], "hot-headed": ["cross", "hook", "body", "kick", "wild"]
}

var game: Node3D
var person_id := 0
var first_name := ""
var female := false
var state: State = State.IDLE
var temper := ""
var patience := 1.0
var courage := 1.0
var walk_speed := 1.4
var anger := 0
var bump_count := 0
var insult_count := 0
var has_been_hit := false
var fighting := false
var knocked_out := false
var subdued := false
var hp := 3.0
var proximity := 0.0
var proximity_stage := 0
var calm_time := 0.0
var follow_time := 0.0
var greeted := false
var rng := RandomNumberGenerator.new()

var visual: Node3D
var character: Node3D
var character_animation: AnimationPlayer
var body_modifier: SkeletonModifier3D
var collider: CollisionShape3D
var debug_label: Label3D
var prop: Node3D
var prop_kind := ""

# Level of detail
var tier := 0
var tick := 0
var held := 0.0
var on_screen := true
var drift := Vector3.ZERO

# Routine
var home := Vector3.ZERO
var home_key := Vector2i.ZERO
var corner := Vector2(1, 1) # which corner of the crossing this person is on
var lane := 6.0
var goal := Vector3.ZERO
var goal_kind := "corner"
var routine_kind := "walk"
var gait := "walk"
var pause_timer := 0.0
var pause_clip := "idle"
var partner: CharacterBody3D
var talk_timer := 0.0
var talking := false
var waiting_axis := -1
var ambient_timer := 0.0
var response_timer := 0.0
var navigator := Navigator.new()

# Trouble
var attack := ""
var attack_timer := 0.0
var attack_windup := 0.0
var attack_animation_time := 0.0
var hit_reaction_time := 0.0
var stumble_timer := 0.0
var block_timer := 0.0
var dodge_timer := 0.0
var floored := 0.0
var fleeing := 0.0
var cowering := 0.0
var retreat := 0.0
var moves: Array = []
var guard_skill := 0.2
var knockback := Vector3.ZERO
var witness_cooldown := 0.0
var call_timer := 0.0
var calling_incident := 0
var fetch_timer := 0.0
var knockout_timer := 0.0
var getting_up := false
var ragdoll: Node3D
var ragdoll_landed := false
var last_hit := "hit_front"
var hit_strength := 1.0

# Seat
var sitting_seat: Node3D
var sitting_slot := -1
var sitting_pressure := 0.0
var sitting_stage := 0
var sit_clip := "sit"


func _ready() -> void:
	add_to_group("pedestrians")
	rng.randomize()
	var casting: Dictionary = HumanVisual.casting(person_id)
	female = casting.female
	var names := WOMEN if female else MEN
	first_name = names[person_id % names.size()]
	temper = ["grumpy", "cocky", "dramatic", "hot-headed"][rng.randi_range(0, 3)]
	moves = STYLES[temper]
	patience = rng.randf_range(0.85, 1.2) * (0.65 if temper == "hot-headed" else 1.0)
	courage = rng.randf_range(0.65, 1.35)
	guard_skill = clampf((courage - 0.6) * 0.5, 0.05, 0.4)
	gait = GAITS[rng.randi() % GAITS.size()]
	var jogger := person_id % 13 == 5
	if jogger:
		gait = "jog"
		casting.kind = HumanVisual.JOGGERS["f" if female else "m"]
		casting.dye.a = 0.0
	walk_speed = _natural_speed(gait) * rng.randf_range(0.93, 1.1)
	ambient_timer = rng.randf_range(7.0, 18.0)
	pause_timer = rng.randf_range(0.0, 3.0) if not jogger else 0.0
	lane = rng.randf_range(5.35, 6.8)
	tick = rng.randi() % 60
	collider = CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.8
	collider.shape = shape
	collider.position.y = 0.9
	add_child(collider)
	visual = Node3D.new()
	add_child(visual)
	character = HumanVisual.create(visual, casting.kind)
	if casting.dye.a > 0.0:
		HumanVisual.change_shirt(character, casting.dye)
	character_animation = HumanVisual.find_animation(character)
	body_modifier = BodyModifier.new()
	body_modifier.active = false
	HumanVisual.find_skeleton(character).add_child(body_modifier)
	navigator.map = get_world_3d().navigation_map
	_play("idle")
	character_animation.advance(rng.randf() * 2.0)
	if rng.randf() < 0.12 and not jogger:
		_hold("bag")


func _natural_speed(name: String) -> float:
	var clip := HumanVisual.MOTION.get_animation(_clip(name))
	return float(clip.get_meta("stride", 1.5)) / float(clip.get_meta("natural", 1.0))


# ---------------------------------------------------------------- level of detail

func is_engaged() -> bool:
	return fighting or knocked_out or fleeing > 0.0 or call_timer > 0.0 or stumble_timer > 0.0 or hit_reaction_time > 0.0 or floored > 0.0 or fetch_timer > 0.0 or knockback.length_squared() > 0.01


func _update_tier() -> void:
	var camera: Camera3D = game.player.camera
	var offset: Vector3 = global_position - camera.global_position
	var distance := offset.length()
	on_screen = distance < 7.0 or camera.is_position_in_frustum(global_position + Vector3.UP * 0.9) or camera.is_position_in_frustum(global_position)
	var next := 0
	if distance > FAR and not knocked_out:
		next = 2
	elif distance > NEAR and not is_engaged():
		next = 1
	if next != tier:
		tier = next
		character_animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE if tier == 0 else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		HumanVisual.body_of(character).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if tier < 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body_modifier.active = tier == 0 and distance < 9.0
	if tier == 0:
		character_animation.active = on_screen or knocked_out
	if prop_kind in ["", "bag"]:
		return
	if tier == 2:
		_hold("")


func _physics_process(delta: float) -> void:
	tick += 1
	if tick % 12 == 0 or (tier > 0 and fighting):
		_update_tier()
	if tier > 0:
		# Glide every tick, think and animate only now and then.
		if drift != Vector3.ZERO:
			global_position += drift * delta
		held += delta
		if tick % THINK[tier] != 0:
			return
		delta = held
		held = 0.0
		if on_screen:
			character_animation.advance(delta)
	_think(delta)


func _think(delta: float) -> void:
	witness_cooldown = maxf(0.0, witness_cooldown - delta)
	if debug_label != null or game.debug_npcs:
		_update_debug()
	if knocked_out:
		_update_knockout(delta)
		return
	if fetch_timer > 0.0:
		fetch_timer -= delta
		if fetch_timer <= 0.0:
			game.recruit_friend(self)
		else:
			state = State.FETCH_FRIENDS
	if call_timer > 0.0:
		_update_call(delta)
		if fleeing <= 0.0:
			return
	if is_instance_valid(sitting_seat):
		_update_seated(delta)
		return
	var distance: float = global_position.distance_to(game.player.global_position)
	attack_timer = maxf(0.0, attack_timer - delta)
	attack_animation_time = maxf(0.0, attack_animation_time - delta)
	hit_reaction_time = maxf(0.0, hit_reaction_time - delta)
	response_timer = maxf(0.0, response_timer - delta)
	stumble_timer = maxf(0.0, stumble_timer - delta)
	block_timer = maxf(0.0, block_timer - delta)
	dodge_timer = maxf(0.0, dodge_timer - delta)
	retreat = maxf(0.0, retreat - delta)
	ambient_timer -= delta
	_update_proximity(delta, distance)
	if ambient_timer <= 0.0:
		ambient_timer = rng.randf_range(16.0, 30.0)
		if distance < 7.0 and not subdued and not fighting and fleeing <= 0.0 and partner == null and _can_see_player():
			speak("ambient")
			_look_at_player(2.5)
	if floored > 0.0:
		_update_floored(delta)
	elif fleeing > 0.0 or cowering > 0.0:
		_update_flee(delta, distance)
	elif fighting:
		_update_fight(delta, distance)
	elif is_engaged() or stumble_timer > 0.0:
		_physical_move(Vector3.ZERO, 0.0, delta)
	else:
		_update_routine(delta, distance)
		_stay_on_sidewalk()
	if body_modifier.active:
		_update_gaze(delta, distance)


# ---------------------------------------------------------------- movement helpers

## Walks with real collisions; only used while something is going on.
func _physical_move(direction: Vector3, speed: float, delta: float) -> void:
	drift = Vector3.ZERO
	velocity.x = direction.x * speed + knockback.x
	velocity.z = direction.z * speed + knockback.z
	knockback = knockback.move_toward(Vector3.ZERO, delta * 16.0)
	velocity.y = maxf(velocity.y - 20.0 * delta, -20.0)
	move_and_slide()


func _face(direction: Vector3, delta: float, rate: float = 9.0) -> void:
	if direction.length_squared() > 0.001:
		visual.rotation.y = lerp_angle(visual.rotation.y, atan2(direction.x, direction.z), 1.0 - exp(-rate * delta))


func _to_player() -> Vector3:
	var offset: Vector3 = game.player.global_position - global_position
	offset.y = 0.0
	return offset


func _clip(name: String) -> String:
	if name.contains("/") or name in ["get_up", "knockback", "roll"]:
		return name
	return ("f_" if female else "m_") + name


func _play(name: String, blend: float = 0.25, rate: float = 1.0, restart: bool = false) -> void:
	var clip := _clip(name)
	if restart:
		character_animation.stop(true)
	elif character_animation.current_animation == clip:
		character_animation.speed_scale = rate
		return
	character_animation.play(clip, blend)
	character_animation.speed_scale = rate


## Gait playback follows ground speed, so the feet never slide.
func _walk_animation(name: String, speed: float) -> void:
	var fresh := character_animation.current_animation != _clip(name)
	_play(name, 0.22, speed / HumanVisual.stride(_clip(name)))
	if fresh and tier > 0:
		character_animation.advance(0.0)


func _hold(kind: String) -> void:
	if prop_kind == kind:
		return
	if is_instance_valid(prop):
		prop.queue_free()
	prop = null
	prop_kind = kind
	if not kind.is_empty():
		prop = HandProp.attach(HumanVisual.find_skeleton(character), kind)


# ---------------------------------------------------------------- everyday life

func set_route_origin(pos: Vector3, block: Vector3 = Vector3.ZERO) -> void:
	home = block
	var local := pos - home
	corner = Vector2(1.0 if local.x >= 0.0 else -1.0, 1.0 if local.z >= 0.0 else -1.0)
	goal = pos
	goal_kind = "out"
	if pause_timer <= 0.0:
		_choose_goal()


## Sidewalks form a cross with four corners. From a corner people turn, go on or
## use the zebra crossing; at the far end they turn round.
func _choose_goal() -> void:
	partner = null
	waiting_axis = -1
	var at_corner := home + Vector3(corner.x * lane, 0, corner.y * lane)
	if goal_kind == "out":
		goal = at_corner
		goal_kind = "corner"
	else:
		var roll := rng.randf()
		if roll < 0.36:
			goal = at_corner + Vector3(corner.x * rng.randf_range(8.0, 31.0 - lane), 0, 0)
			goal_kind = "out"
		elif roll < 0.72:
			goal = at_corner + Vector3(0, 0, corner.y * rng.randf_range(8.0, 31.0 - lane))
			goal_kind = "out"
		else:
			waiting_axis = rng.randi() % 2
			if waiting_axis == 0:
				corner.x = -corner.x
			else:
				corner.y = -corner.y
			goal = home + Vector3(corner.x * lane, 0, corner.y * lane)
			goal_kind = "corner"
	state = State.WALK


func _begin_activity() -> void:
	if gait == "jog":
		pause_clip = ["idle_stretch", "idle_leg", "idle_wait"][rng.randi() % 3]
		pause_timer = rng.randf_range(3.0, 6.0)
		state = State.IDLE
		return
	if rng.randf() < 0.45 and _find_partner():
		return
	var total := 0
	for entry in ACTIVITIES:
		total += entry[2]
	var pick := rng.randi() % total
	for entry in ACTIVITIES:
		pick -= entry[2]
		if pick < 0:
			pause_clip = entry[0]
			_hold(entry[1])
			break
	routine_kind = "phone" if pause_clip in ["phone", "text", "photo"] else "walk"
	pause_timer = rng.randf_range(5.0, 14.0)
	state = State.IDLE
	# Turn towards the street, a shop window or whatever is interesting.
	var turn := rng.randf_range(-1.2, 1.2)
	create_tween().tween_property(visual, "rotation:y", visual.rotation.y + turn, 0.5).set_trans(Tween.TRANS_SINE)


func _find_partner() -> bool:
	for other in game.pedestrians:
		if other == self or not is_instance_valid(other) or not other.is_available():
			continue
		var offset: Vector3 = other.global_position - global_position
		if offset.length_squared() > 30.0 or offset.length_squared() < 0.5:
			continue
		# Only people on the same stretch of sidewalk, never through a house.
		var middle: Vector3 = (other.global_position + global_position) * 0.5 - home
		if other.home != home or other.corner != corner or minf(absf(middle.x), absf(middle.z)) > 7.3:
			continue
		partner = other
		pause_timer = rng.randf_range(10.0, 22.0)
		other.join_chat(self, pause_timer)
		routine_kind = "chat"
		state = State.CHAT
		talking = true
		_hold("")
		return true
	return false


func is_available() -> bool:
	return state in [State.WALK, State.IDLE] and gait != "jog" and partner == null and waiting_axis < 0 and not is_engaged() and not is_instance_valid(sitting_seat)


func join_chat(other: CharacterBody3D, duration: float) -> void:
	partner = other
	pause_timer = duration
	routine_kind = "chat"
	state = State.CHAT
	talking = false
	drift = Vector3.ZERO
	_hold("")


func _update_routine(delta: float, distance: float) -> void:
	drift = Vector3.ZERO
	if state == State.CHAT and is_instance_valid(partner):
		_update_chat(delta)
		return
	if pause_timer > 0.0:
		pause_timer -= delta
		if proximity_stage > 0:
			_face(_to_player(), delta, 5.0)
			_play("idle_angry" if proximity_stage > 1 else "idle", 0.3)
		else:
			_play(pause_clip, 0.35)
		if pause_timer <= 0.0:
			pause_clip = "idle"
			routine_kind = "walk"
			if prop_kind != "bag" and not (prop_kind == "phone" or prop_kind == "cup") or rng.randf() < 0.6:
				_hold("")
			_choose_goal()
		return
	var offset := goal - global_position
	offset.y = 0.0
	var remaining := offset.length()
	if remaining < maxf(0.35, walk_speed * delta * 1.5):
		waiting_axis = -1
		if goal_kind == "out" or rng.randf() < 0.22:
			_begin_activity()
		else:
			_choose_goal()
		return
	var direction := offset / remaining
	if waiting_axis >= 0 and _must_wait(direction):
		state = State.WAIT
		_face(direction, delta)
		_play("idle_look" if person_id % 2 == 0 else "idle", 0.3)
		return
	state = State.WALK
	# Off the usual lane (after a scuffle): find a way back around buildings.
	var local := global_position - home
	var on_lane := minf(absf(absf(local.x) - lane), absf(absf(local.z) - lane)) < 1.8
	if not on_lane and tier == 0:
		direction = navigator.direction(global_position, goal, delta)
	var speed := walk_speed
	if tier == 0:
		var steer := _separation(direction)
		speed *= steer.w
		direction = (direction + Vector3(steer.x, 0, steer.z)).normalized()
	if speed < 0.15:
		_play("idle", 0.25)
		return
	drift = direction * speed
	if tier == 0:
		global_position += drift * delta
	global_position.y = lerpf(global_position.y, game.ground_height(global_position), minf(1.0, delta * 14.0))
	_face(direction, delta, 6.0)
	_walk_animation(gait, speed)


## Sidestepping others must not end inside a shop window.
func _stay_on_sidewalk() -> void:
	var local := global_position - home
	var inside := minf(absf(local.x), absf(local.z))
	if inside <= 7.45 or inside > 8.8: # deeper means a park or plaza
		return
	if absf(local.x) < absf(local.z):
		global_position.x = home.x + signf(local.x) * 7.45
	else:
		global_position.z = home.z + signf(local.z) * 7.45


## True while standing at the kerb with a red light.
func _must_wait(direction: Vector3) -> bool:
	var local := global_position - home
	var across := local.x if waiting_axis == 0 else local.z
	var heading := direction.x if waiting_axis == 0 else direction.z
	if absf(across) < 3.9 or across * heading > 0.0 or absf(across) > 5.2:
		return false
	return not game.can_cross(waiting_axis)


## Sidestep others and the player. Returns push (x, z) and a speed factor in w.
func _separation(direction: Vector3) -> Vector4:
	var push := Vector3.ZERO
	var factor := 1.0
	var here := global_position
	for other in game.near_people(here):
		if other == self:
			continue
		var offset: Vector3 = other.global_position - here
		offset.y = 0.0
		var distance := offset.length()
		if distance > 1.7 or distance < 0.01:
			continue
		var ahead := direction.dot(offset / distance)
		if ahead > 0.2:
			var side := Vector3(-direction.z, 0, direction.x)
			var sign := -1.0 if side.dot(offset) > 0.0 else 1.0
			push += side * sign * (1.7 - distance) * 0.7
			if distance < 0.75 and ahead > 0.6:
				factor = minf(factor, 0.0 if other == game.player else 0.45)
		elif distance < 0.6:
			push -= offset / distance * 0.4
	return Vector4(push.x, 0, push.z, factor)


func _update_chat(delta: float) -> void:
	pause_timer -= delta
	if pause_timer <= 0.0 or partner.state != State.CHAT:
		partner = null
		routine_kind = "walk"
		pause_timer = 0.0
		_choose_goal()
		return
	var offset: Vector3 = partner.global_position - global_position
	offset.y = 0.0
	if offset.length() > 1.25 and (person_id > partner.person_id or offset.length() > 1.6):
		var direction := offset.normalized()
		drift = direction * minf(walk_speed, 1.3)
		if tier == 0:
			global_position += drift * delta
		global_position.y = game.ground_height(global_position)
		_face(direction, delta)
		_walk_animation("walk", minf(walk_speed, 1.3))
		return
	_face(offset, delta, 5.0)
	talk_timer -= delta
	if talk_timer <= 0.0:
		talk_timer = rng.randf_range(2.5, 6.0)
		if talking:
			pause_clip = ["talk", "talk_b", "talk_excited", "laugh", "shrug"][rng.randi() % 5]
		else:
			pause_clip = ["listen", "listen_yes", "listen_no", "laugh", "idle_c", "think"][rng.randi() % 6]
		# Take turns: whoever starts talking makes the other listen.
		if talking:
			partner.talking = false
			partner.talk_timer = 0.0 if partner.talk_timer > 1.0 else partner.talk_timer
		talking = not talking if rng.randf() < 0.7 else talking
	_play(pause_clip, 0.4)


func _look_at_player(seconds: float) -> void:
	talk_timer = maxf(talk_timer, seconds)


func _update_gaze(delta: float, distance: float) -> void:
	var wants := 0.0
	if fighting or proximity_stage > 0 or distance < 3.0 or witness_cooldown > 0.0 or state == State.CONFRONT:
		wants = 0.9
		body_modifier.look_at_point = game.player.global_position + Vector3.UP * 1.62
	elif is_instance_valid(partner):
		wants = 0.6
		body_modifier.look_at_point = partner.global_position + Vector3.UP * 1.6
	if hit_reaction_time > 0.0 or floored > 0.0 or knocked_out or pause_clip in ["text", "photo", "paper"]:
		wants = 0.0
	body_modifier.look_weight = move_toward(body_modifier.look_weight, wants, delta * 2.5)


func _update_debug() -> void:
	if debug_label == null:
		debug_label = Label3D.new()
		debug_label.position.y = 2.2
		debug_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		debug_label.font_size = 28
		debug_label.modulate = Color.YELLOW
		add_child(debug_label)
	debug_label.visible = game.debug_npcs
	debug_label.text = "%s | %s | anger %d | lod %d" % [first_name, State.keys()[state], anger, tier]


# ---------------------------------------------------------------- patience

func _update_proximity(delta: float, distance: float) -> void:
	if subdued or fighting or fleeing > 0.0:
		return
	if distance > 8.0 and proximity == 0.0 and anger == 0 and follow_time == 0.0:
		proximity_stage = 0
		return
	var player_forward: Vector3 = -game.player.pivot.global_basis.z
	var to_npc: Vector3 = global_position - game.player.global_position
	to_npc.y = 0.0
	var following: bool = distance < 4.0 and game.player.velocity.length() > 0.8 and player_forward.dot(to_npc.normalized()) > 0.65
	follow_time = minf(6.0, follow_time + delta) if following else maxf(0.0, follow_time - delta * 2.0)
	if distance > TUNING.close_distance and follow_time < 2.0:
		proximity = maxf(0.0, proximity - delta * 2.0)
		calm_time += delta
		if calm_time >= 4.0:
			anger = maxi(0, anger - floori(calm_time / 4.0))
			calm_time = fmod(calm_time, 4.0)
		if proximity < TUNING.notice_seconds * patience:
			proximity_stage = 0
		elif proximity < TUNING.annoyed_seconds * patience:
			proximity_stage = mini(proximity_stage, 1)
		elif proximity < TUNING.shove_seconds * patience:
			proximity_stage = mini(proximity_stage, 2)
		return
	calm_time = 0.0
	proximity += delta
	if proximity >= TUNING.shove_seconds * patience and proximity_stage < 3:
		proximity_stage = 3
		state = State.SHOVE
		anger += 2
		speak("shove")
		_break_chat()
		_play("fight/shove", 0.06, 1.0, true)
		attack_animation_time = 0.5
		fighting = true
		if game.player.take_hit(5, global_position) == "parried":
			parried()
	elif proximity >= TUNING.annoyed_seconds * patience and proximity_stage < 2:
		proximity_stage = 2
		state = State.ANNOYED
		_break_chat()
		pause_timer = maxf(pause_timer, 2.5)
		anger += 1
		speak("close_insult")
	elif proximity >= TUNING.notice_seconds * patience and proximity_stage < 1:
		proximity_stage = 1
		state = State.NOTICE
		_break_chat()
		pause_timer = maxf(pause_timer, 1.5)
		speak("stare")


func _break_chat() -> void:
	partner = null


func speak(category: String) -> void:
	var text: String = game.line(category)
	if global_position.distance_to(game.player.global_position) > 10.0:
		return
	game.say(first_name, text, self)


func _can_see_player() -> bool:
	var offset: Vector3 = game.player.global_position - global_position
	if offset.length() > TUNING.sight_distance:
		return false
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.3, game.player.global_position + Vector3.UP * 1.3)
	query.exclude = [get_rid()]
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	return result.is_empty() or result.collider == game.player or result.collider.is_in_group("pedestrians")


# ---------------------------------------------------------------- fighting

func _update_fight(delta: float, distance: float) -> void:
	state = State.FIGHT
	_hold("")
	partner = null
	if attack_windup > 0.0:
		attack_windup -= delta
		_face(_to_player(), delta, 12.0)
		if attack_windup <= 0.0:
			_resolve_attack(distance)
	if not has_been_hit and distance > 9.0:
		fighting = false
		anger = maxi(0, anger - 1)
		_resume_routine()
		return
	if game.player.downed > 0.0:
		_play(["laugh", "cheer", "clap", "idle_angry"][person_id % 4], 0.3)
		_physical_move(Vector3.ZERO, 0.0, delta)
		return
	var busy := attack_animation_time > 0.0 or hit_reaction_time > 0.0 or stumble_timer > 0.0 or block_timer > 0.0 or dodge_timer > 0.0
	if busy:
		_physical_move(Vector3.ZERO, 0.0, delta)
		return
	if distance > 1.6:
		var chase := 3.6 if distance > 3.5 else walk_speed * 1.55
		if hp < 1.6:
			chase *= 0.75
		var direction := navigator.direction(global_position, game.player.global_position, delta, 1.4)
		var steer := _separation(direction)
		direction = (direction + Vector3(steer.x, 0, steer.z) * 0.6).normalized()
		_physical_move(direction, chase, delta)
		_face(direction, delta, 10.0)
		_walk_animation("run" if chase > 2.6 else "walk_fast", chase)
		return
	_face(_to_player(), delta, 10.0)
	if retreat > 0.0:
		_physical_move(-_to_player().normalized(), 1.1, delta)
		_play("walk", 0.15, -1.1 / HumanVisual.stride(_clip("walk")))
		return
	_play("fight/guard", 0.16)
	if attack_timer <= 0.0 and game.request_attack(self):
		_start_attack()
	_physical_move(Vector3.ZERO, 0.0, delta)


func _start_attack() -> void:
	attack = moves[rng.randi() % moves.size()]
	var data: Dictionary = ATTACKS[attack]
	attack_timer = TUNING.attack_cooldown * rng.randf_range(0.7, 1.25)
	attack_windup = data.windup
	attack_animation_time = data.windup + 0.42
	# A slowed wind-up is the tell; the strike itself lands at full speed.
	_play("fight/" + attack, 0.08, data.contact / data.windup, true)
	if rng.randf() < 0.4:
		speak("attack")


func _resolve_attack(distance: float) -> void:
	var data: Dictionary = ATTACKS[attack]
	character_animation.speed_scale = 1.0
	game.sound.play_at("whoosh", global_position + Vector3.UP * 1.3, -4.0)
	if not fighting or distance > data.reach:
		return
	var result: String = game.player.take_hit(data.damage, global_position, data.hit)
	if result == "parried":
		parried()
	elif result == "blocked":
		attack_animation_time += 0.25
	elif rng.randf() < 0.35:
		retreat = rng.randf_range(0.4, 0.8)
	elif rng.randf() < 0.4 and result == "hit":
		attack_timer = 0.35 # follows up


func parried() -> void:
	attack_windup = 0.0
	attack_animation_time = 0.0
	attack_timer = maxf(attack_timer, 1.4)
	hit_reaction_time = 1.0
	knockback = -_to_player().normalized() * 3.0
	_play("fight/hit_front", 0.04, 1.0, true)


## Called when the player starts a punch at this person.
func sense_attack(kind: String, time_left: float) -> void:
	if not fighting or knocked_out or hit_reaction_time > 0.05 or floored > 0.0 or attack_windup > 0.0 or attack_animation_time > 0.0:
		return
	if rng.randf() > guard_skill:
		return
	if rng.randf() < 0.55 and kind != "charged":
		block_timer = time_left + 0.28
		_play("fight/block", 0.06)
	else:
		dodge_timer = time_left + 0.2
		_play("fight/" + ["dodge_left", "dodge_right", "dodge_back"][rng.randi() % 3], 0.04, 1.0, true)
		knockback = -_to_player().normalized() * 3.4


func punched(damage: float = 1.0, kind: String = "hit_front") -> String:
	if dodge_timer > 0.0:
		attack_timer = 0.1
		return "dodged"
	if block_timer > 0.0 and damage < 1.4:
		hp = maxf(0.25, hp - damage * 0.2)
		block_timer = 0.3
		attack_timer = 0.12
		_play("fight/block_hit", 0.04, 1.0, true)
		return "blocked"
	leave_seat()
	_break_chat()
	_hold("")
	subdued = false
	fetch_timer = 0.0
	call_timer = 0.0
	cowering = 0.0
	has_been_hit = true
	fighting = true
	anger += 3
	hp -= damage
	attack_windup = 0.0
	attack_animation_time = 0.0
	block_timer = 0.0
	stumble_timer = 0.2
	last_hit = kind
	hit_strength = damage
	if tier > 0:
		tier = 0
		character_animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	character_animation.active = true
	if rng.randf() < 0.55:
		speak("punched")
	game.notify_violence(self)
	if hp <= 0.01:
		knocked_out = true
		fighting = false
		state = State.KNOCKED_OUT
		knockout_timer = TUNING.knockout_seconds
		collider.set_deferred("disabled", true)
		character_animation.pause()
		body_modifier.active = false
		call_deferred("_start_ragdoll")
		return "down"
	var away := -_to_player().normalized()
	var facing := Vector3(sin(visual.rotation.y), 0, cos(visual.rotation.y))
	if damage >= 1.4:
		floored = 2.7
		_play("knockback", 0.05, 1.05, true)
	else:
		hit_reaction_time = 0.34 if kind != "hit_body" else 0.42
		_play("fight/" + ("hit_back" if facing.dot(away) > 0.4 else kind), 0.04, 1.0, true)
	# Those with little nerve have had enough once it hurts.
	if hp <= 1.5 and courage < 0.85 and fleeing <= 0.0:
		fleeing = rng.randf_range(5.0, 8.0)
	return "hit"


func _update_floored(delta: float) -> void:
	var before := floored
	floored -= delta
	if before > 1.55 and floored <= 1.55:
		_play("get_up", 0.25, 1.05)
	_physical_move(Vector3.ZERO, 0.0, delta)


# ---------------------------------------------------------------- knock-out

func _start_ragdoll() -> void:
	if not knocked_out or is_instance_valid(ragdoll):
		return
	var skeleton := HumanVisual.find_skeleton(character)
	ragdoll = RagdollProxy.new()
	add_child(ragdoll)
	ragdoll_landed = false
	var direction := -_to_player().normalized()
	var push := direction * (3.0 + hit_strength * 3.5) + Vector3.UP * (2.2 if hit_strength >= 1.0 else 1.0)
	if last_hit == "hit_right":
		push += direction.cross(Vector3.UP) * 2.0
	ragdoll.setup(self, skeleton, push)


func _update_knockout(delta: float) -> void:
	if getting_up:
		return
	if is_instance_valid(ragdoll) and not ragdoll_landed and ragdoll.has_landed():
		ragdoll_landed = true
		game.player.combat.knockout_landing(global_position)
	knockout_timer -= delta
	if knockout_timer <= 0.0:
		_get_up()


func _get_up() -> void:
	getting_up = true
	state = State.GET_UP
	knockback = Vector3.ZERO
	if is_instance_valid(ragdoll):
		var feet: Vector3 = ragdoll.feet_direction()
		visual.rotation = Vector3(0, atan2(feet.x, feet.z), 0)
		var position: Vector3 = ragdoll.stop(0.5)
		ragdoll = null
		global_position.x = position.x
		global_position.z = position.z
		global_position.y = game.ground_height(global_position)
		reset_physics_interpolation()
	_play("get_up", 0.0, 1.7, true)
	get_tree().create_timer(0.9).timeout.connect(_finish_getting_up)


func _finish_getting_up() -> void:
	collider.set_deferred("disabled", false)
	hp = TUNING.maximum_hp
	getting_up = false
	knocked_out = false
	subdued = true
	fighting = false
	has_been_hit = false
	anger = 0
	bump_count = 0
	insult_count = 0
	proximity = 0.0
	proximity_stage = 0
	calm_time = 0.0
	follow_time = 0.0
	fleeing = 0.0
	cowering = 0.0
	floored = 0.0
	attack_windup = 0.0
	attack_animation_time = 0.0
	call_timer = 0.0
	fetch_timer = 0.0
	_resume_routine()


# ---------------------------------------------------------------- witnesses

func _update_call(delta: float) -> void:
	call_timer -= delta
	if call_timer <= 0.0:
		game.police.report(self, calling_incident)
		_hold("")
		_resume_routine()
		if global_position.distance_to(game.player.global_position) < 9.0:
			fleeing = rng.randf_range(2.0, 4.0)
		return
	state = State.CALL_POLICE
	if fleeing <= 0.0:
		_hold("phone")
		_face(_to_player(), delta, 4.0)
		_play("phone", 0.3)


func _update_flee(delta: float, distance: float) -> void:
	state = State.FLEE
	if cowering > 0.0:
		cowering -= delta
		_play("cower", 0.25)
		_physical_move(Vector3.ZERO, 0.0, delta)
		if cowering <= 0.0:
			fleeing = rng.randf_range(3.0, 5.0)
		return
	fleeing -= delta
	if fleeing <= 0.0 or distance > 26.0:
		fleeing = 0.0
		if distance > 7.0:
			fighting = false
		_resume_routine()
		return
	if hit_reaction_time > 0.0 or stumble_timer > 0.0:
		_physical_move(Vector3.ZERO, 0.0, delta)
		return
	_hold("")
	var away := -_to_player().normalized()
	var target := global_position + away * 9.0
	# Prefer running along the sidewalk instead of into a wall.
	var local := target - home
	if absf(local.x) > 8.0 and absf(local.z) > 8.0:
		if absf(away.x) > absf(away.z):
			target.z = home.z + signf(local.z) * lane
		else:
			target.x = home.x + signf(local.x) * lane
	var direction := navigator.direction(global_position, target, delta)
	var speed := 4.0 if hp > 1.0 else 3.2
	_physical_move(direction, speed, delta)
	_face(direction, delta, 9.0)
	_walk_animation("run", speed)


func _resume_routine() -> void:
	state = State.RETURN_ROUTINE
	pause_timer = 0.0
	pause_clip = "idle"
	partner = null
	waiting_axis = -1
	var local := global_position - home
	corner = Vector2(1.0 if local.x >= 0.0 else -1.0, 1.0 if local.z >= 0.0 else -1.0)
	goal = home + Vector3(corner.x * lane, 0, corner.y * lane)
	goal_kind = "corner"
	navigator.clear()


func witness_fight(source: CharacterBody3D) -> void:
	if source == self or subdued or knocked_out or fighting or fleeing > 0.0 or witness_cooldown > 0.0:
		return
	var distance := global_position.distance_to(source.global_position)
	if distance > TUNING.hearing_distance or not _can_see_player():
		return
	_break_chat()
	pause_timer = rng.randf_range(3.0, 6.0)
	if courage > 1.2:
		fighting = true
		state = State.FIGHT
		speak("attack")
	elif courage < 0.8 or person_id % 4 == 0:
		if call_timer <= 0.0:
			call_timer = 4.0
			calling_incident = game.incident_id
			state = State.CALL_POLICE
			if distance < 6.0:
				fleeing = 1.8 # gets some distance first
			speak("police_witness")
	else:
		witness_cooldown = 7.0
		if courage < 0.95 and distance < 4.0:
			if rng.randf() < 0.4:
				cowering = rng.randf_range(1.5, 3.0)
			else:
				fleeing = rng.randf_range(3.0, 5.0)
			return
		var reaction := person_id % 3
		routine_kind = "phone" if reaction == 1 else ("chat" if reaction == 2 else "walk")
		state = State.IDLE
		_hold("phone" if reaction == 1 else "")
		pause_clip = [["idle_nervous", "idle_look", "shrug"], ["photo", "photo", "photo"], ["cheer", "clap", "cheer_b"]][reaction][rng.randi() % 3]
		var facing := _to_player()
		visual.rotation.y = atan2(facing.x, facing.z)
		speak(["bystander_watch", "bystander_film", "bystander_cheer"][reaction])


# ---------------------------------------------------------------- seats

func sit_at(seat: Node3D, slot: int) -> bool:
	if not seat.occupy(self, slot):
		return false
	sitting_seat = seat
	sitting_slot = slot
	sitting_pressure = 0.0
	sitting_stage = 0
	state = State.SIT
	drift = Vector3.ZERO
	partner = null
	_hold("")
	global_position = seat.slot_position(slot)
	visual.global_rotation.y = seat.global_rotation.y
	collision_layer = 1
	collision_mask = 0
	sit_clip = ["sit", "sit_breathe", "sit_think", "sit_wait"][person_id % 4]
	_play(sit_clip, 0.2)
	return true


func leave_seat() -> void:
	if not is_instance_valid(sitting_seat):
		return
	var seat := sitting_seat
	sitting_seat = null
	sitting_slot = -1
	seat.release(self)
	global_position = seat.exit_position()
	reset_physics_interpolation()
	collision_layer = 1
	collision_mask = 1
	_resume_routine()


func _update_seated(delta: float) -> void:
	var neighbor: Node3D = sitting_seat.neighbor(self)
	talk_timer -= delta
	if talk_timer <= 0.0:
		talk_timer = rng.randf_range(6.0, 14.0)
		sit_clip = ["sit", "sit_breathe", "sit_think", "sit_wait", "sit_look"][rng.randi() % 5]
	if neighbor != game.player:
		_play(sit_clip, 0.5)
		sitting_pressure = maxf(0.0, sitting_pressure - delta * 1.5)
		if sitting_pressure == 0.0:
			sitting_stage = 0
		return
	if subdued:
		_play(sit_clip, 0.5)
		return
	_play("sit_look" if sitting_stage < 4 else "sit_shrug", 0.4)
	if body_modifier.active:
		body_modifier.look_at_point = game.player.global_position + Vector3.UP * 1.25
		body_modifier.look_weight = move_toward(body_modifier.look_weight, 0.9 if sitting_stage > 0 else 0.0, delta * 2.0)
	var camera_forward: Vector3 = -game.player.camera.global_basis.z
	var toward: Vector3 = (global_position - game.player.camera.global_position).normalized()
	var staring := camera_forward.dot(toward) > 0.9
	var other_seat: bool = game.nearest_seat(game.player, 12.0) != null
	var rate := (1.3 if staring else 1.0) * (1.25 if other_seat else 1.0) * (0.65 if greeted else 1.0) / patience
	sitting_pressure += delta * rate
	var new_stage := 0
	for threshold in [0.8, 1.7, 2.8, 4.0, 6.0, 9.0]:
		if sitting_pressure >= threshold:
			new_stage += 1
	if new_stage <= sitting_stage:
		return
	sitting_stage = new_stage
	match sitting_stage:
		3:
			global_position += sitting_seat.global_basis.x * (-0.12 if sitting_slot == 0 else 0.12)
		4:
			speak("stare")
		5:
			anger += 1
			speak("close_insult")
		6:
			leave_seat()
			if courage >= 0.8:
				fighting = true
				state = State.CONFRONT


# ---------------------------------------------------------------- talk

func insulted() -> void:
	if subdued:
		speak("subdued")
		return
	insult_count += 1
	anger += 1
	proximity += 1.5
	sitting_pressure += 2.0
	_break_chat()
	state = State.CONFRONT
	speak("insult_reply")
	if anger >= 3 or (temper == "hot-headed" and insult_count >= 2):
		leave_seat()
		fighting = true
	elif not is_instance_valid(sitting_seat) and not fighting:
		pause_timer = 2.8
		pause_clip = ["talk_angry", "shrug", "laugh", "idle_angry"][rng.randi() % 4]
		proximity_stage = maxi(proximity_stage, 0)
		var facing := _to_player()
		create_tween().tween_property(visual, "rotation:y", visual.rotation.y + wrapf(atan2(facing.x, facing.z) - visual.rotation.y, -PI, PI), 0.25)
	if not fighting and temper == "cocky" and insult_count >= 2:
		fetch_timer = 1.5
		state = State.FETCH_FRIENDS
		speak("call_friends")


func defused() -> void:
	if has_been_hit:
		speak("no_defuse")
		return
	if anger >= 4 or (temper == "hot-headed" and anger >= 2):
		if temper == "hot-headed":
			anger += 1
		speak("defuse_fail")
		return
	greeted = true
	call_timer = 0.0
	fetch_timer = 0.0
	fleeing = 0.0
	sitting_pressure = maxf(0.0, sitting_pressure - 4.0)
	sitting_stage = maxi(0, sitting_stage - 2)
	anger = maxi(0, anger - 2)
	fighting = false
	proximity = 0.0
	proximity_stage = 0
	_hold("")
	if is_instance_valid(sitting_seat):
		state = State.SIT
	else:
		_resume_routine()
		pause_timer = 2.2
		pause_clip = ["listen_yes", "wave", "laugh"][rng.randi() % 3]
	speak("defuse_ok")


func bump(was_sprinting: bool) -> void:
	if knocked_out or response_timer > 0.0:
		return
	leave_seat()
	_break_chat()
	response_timer = TUNING.bump_cooldown
	stumble_timer = 0.5
	hit_reaction_time = 0.45
	var away := -_to_player().normalized()
	var side := Vector3(cos(visual.rotation.y), 0, -sin(visual.rotation.y)).dot(away)
	knockback = away * (4.5 if was_sprinting else 1.8)
	if was_sprinting and rng.randf() < 0.35:
		floored = 2.7
		_play("knockback", 0.06, 1.05, true)
	else:
		_play("fight/" + ("hit_right" if side > 0.0 else "hit_left"), 0.06, 0.9, true)
	if subdued:
		speak("subdued")
		return
	bump_count += 1
	anger += 2 if was_sprinting else 1
	speak("bump_fast" if was_sprinting else "bump")
	if anger >= 3 or (was_sprinting and temper == "hot-headed"):
		fighting = true
	else:
		pause_timer = maxf(pause_timer, 1.4)
		pause_clip = "idle_angry" if temper != "dramatic" else "shrug"


func reset_after_player_ko() -> void:
	if not knocked_out:
		if fighting:
			fighting = false
			_resume_routine()
		anger = 0
		proximity = 0.0
		proximity_stage = 0


# ---------------------------------------------------------------- streaming

func shift_origin(amount: Vector3) -> void:
	home -= amount
	goal -= amount
	navigator.clear()
	if is_instance_valid(ragdoll):
		ragdoll.shift_origin(amount)
	reset_physics_interpolation()


func remember() -> Dictionary:
	var calm := subdued or knocked_out
	return {"anger": 0 if calm else anger, "bumps": 0 if calm else bump_count, "insults": 0 if calm else insult_count, "hit": false if calm else has_been_hit, "fighting": false if calm else fighting, "hp": TUNING.maximum_hp if calm else hp, "temper": temper, "patience": patience, "courage": courage, "speed": walk_speed, "gait": gait, "subdued": calm}


func restore_memory(memory: Dictionary) -> void:
	subdued = memory.get("subdued", false)
	anger = memory.anger
	bump_count = memory.bumps
	insult_count = memory.insults
	has_been_hit = memory.hit
	fighting = memory.fighting or has_been_hit
	hp = maxf(1.0, memory.hp)
	temper = memory.temper
	moves = STYLES[temper]
	patience = memory.patience
	courage = memory.courage
	walk_speed = memory.speed
	gait = memory.gait
