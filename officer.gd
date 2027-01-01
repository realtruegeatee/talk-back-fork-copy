extends CharacterBody3D

const HumanVisual = preload("res://human_visual.gd")
const RagdollProxy = preload("res://ragdoll_proxy.gd")
const Navigator = preload("res://navigator.gd")
const HandProp = preload("res://hand_prop.gd")

var controller: Node3D
var first_name := "Morgan"
var temper := "patient"
var female := false
var hp := 4.0
var knocked_out := false
var visual: Node3D
var character: Node3D
var character_animation: AnimationPlayer
var attack_cooldown := 0.8
var knockout_time := 0.0
var warned := false
var knockback := Vector3.ZERO
var role := "baton"
var weapon: Node3D
var attack_windup := 0.0
var attack_animation := 0.0
var hit_time := 0.0
var getting_up := false
var ragdoll: Node3D
var collider: CollisionShape3D
var navigator := Navigator.new()


func _ready() -> void:
	add_to_group("officers")
	collider = CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 1.8
	collider.shape = shape
	collider.position.y = 0.9
	add_child(collider)
	visual = Node3D.new()
	add_child(visual)
	female = role == "taser"
	character = HumanVisual.create(visual, HumanVisual.POLICE[role])
	character_animation = HumanVisual.find_animation(character)
	weapon = HandProp.attach(HumanVisual.find_skeleton(character), "baton" if role == "baton" else "taser")
	weapon.visible = false
	navigator.map = get_world_3d().navigation_map
	_play("idle")


func _is_ranged() -> bool:
	return role in ["taser", "tactical"]


func _physics_process(delta: float) -> void:
	if knocked_out:
		knockout_time -= delta
		if knockout_time <= 0.0 and not getting_up:
			_get_up()
		return
	var player: CharacterBody3D = controller.game.player
	weapon.visible = controller.heat >= 2
	var destination: Vector3 = controller.last_seen if controller.unseen > 0.1 else player.global_position
	var offset: Vector3 = destination - global_position
	offset.y = 0.0
	var distance := offset.length()
	attack_cooldown = maxf(0.0, attack_cooldown - delta)
	attack_animation = maxf(0.0, attack_animation - delta)
	hit_time = maxf(0.0, hit_time - delta)
	if attack_windup > 0.0:
		attack_windup -= delta
		_face(player.global_position - global_position, delta, 12.0)
		if attack_windup <= 0.0:
			_resolve_attack(player)
	var preferred_range := 5.5 if _is_ranged() else 1.6
	if controller.heat == 1:
		preferred_range = 2.4
	var direction := Vector3.ZERO
	if distance > preferred_range and attack_animation <= 0.0 and hit_time <= 0.0:
		direction = navigator.direction(global_position, destination, delta, preferred_range)
		for other in controller.officers:
			if other != self and is_instance_valid(other):
				var apart: Vector3 = global_position - other.global_position
				apart.y = 0.0
				if apart.length() < 1.3 and apart.length() > 0.01:
					direction += apart.normalized() * 0.6
		direction = direction.normalized()
	var speed := 1.9 if controller.heat == 1 else (4.4 if distance > preferred_range + 2.0 else 3.0)
	velocity.x = direction.x * speed + knockback.x
	velocity.z = direction.z * speed + knockback.z
	knockback = knockback.move_toward(Vector3.ZERO, delta * 16.0)
	velocity.y = maxf(velocity.y - 20.0 * delta, -20.0)
	move_and_slide()
	if attack_animation > 0.0 or hit_time > 0.0:
		pass
	elif direction.length() > 0.1:
		_face(direction, delta, 9.0)
		var gait := "walk_fast" if speed < 2.5 else "run"
		_play(gait, 0.2, speed / HumanVisual.stride(_clip(gait)))
	else:
		_face(offset, delta, 6.0)
		_play("aim" if _is_ranged() and controller.heat >= 2 else ("fight/guard" if controller.heat >= 2 else "idle"), 0.2)
	var player_distance := global_position.distance_to(player.global_position)
	if controller.heat == 1 and player_distance < 3.2 and not warned:
		warned = true
		controller.game.say("Officer " + first_name, controller.game.line("police_warn"), self)
	var range_limit := 7.0 if _is_ranged() else 2.0
	if controller.heat >= 2 and player_distance < range_limit and attack_cooldown <= 0.0 and hit_time <= 0.0 and player.downed <= 0.0 and controller._has_line_of_sight(self):
		attack_cooldown = 3.5 if _is_ranged() else 1.9
		# Slow enough to see coming: the baton is raised, the taser is levelled.
		attack_windup = 0.55 if _is_ranged() else 0.36
		attack_animation = attack_windup + 0.45
		if _is_ranged():
			_play("aim", 0.12)
		else:
			_play("fight/wild", 0.1, 0.27 / attack_windup, true)


func _resolve_attack(player: CharacterBody3D) -> void:
	if knocked_out or controller.heat < 2 or not controller._has_line_of_sight(self):
		return
	var distance := global_position.distance_to(player.global_position)
	character_animation.speed_scale = 1.0
	if _is_ranged():
		if distance > 7.0:
			return
		_play("shoot", 0.05, 1.0, true)
		controller.game.sound.play_at("taser", global_position + Vector3.UP * 1.3)
		_taser_beam(player)
		player.tasered(global_position)
	else:
		controller.game.sound.play_at("whoosh", global_position + Vector3.UP * 1.3, 0.0, 0.8)
		if distance < 2.2:
			if player.take_hit(8, global_position, "hit_left") == "parried":
				attack_windup = 0.0
				attack_animation = 0.0
				attack_cooldown = maxf(attack_cooldown, 1.4)
				hit_time = 1.0
				knockback = (global_position - player.global_position).normalized() * 3.0
				_play("fight/hit_front", 0.04, 1.0, true)


func _face(direction: Vector3, delta: float, rate: float) -> void:
	if Vector2(direction.x, direction.z).length() > 0.05:
		visual.rotation.y = lerp_angle(visual.rotation.y, atan2(direction.x, direction.z), 1.0 - exp(-rate * delta))


func _clip(name: String) -> String:
	if name.contains("/") or name in ["get_up", "knockback", "aim", "shoot"]:
		return name
	return ("f_" if female else "m_") + name


func _play(name: String, blend: float = 0.2, rate: float = 1.0, restart: bool = false) -> void:
	var clip := _clip(name)
	if restart:
		character_animation.stop(true)
	if restart or character_animation.current_animation != clip:
		character_animation.play(clip, blend)
	character_animation.speed_scale = rate


func _taser_beam(player: Node3D) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var start := global_position + Vector3.UP * 1.2
	var end := player.global_position + Vector3.UP
	var beam := MeshInstance3D.new()
	var line := CylinderMesh.new()
	line.top_radius = 0.018
	line.bottom_radius = 0.018
	line.height = start.distance_to(end)
	beam.mesh = line
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.42, 0.78, 1.0)
	material.emission_enabled = true
	material.emission = material.albedo_color
	material.emission_energy_multiplier = 2.0
	beam.material_override = material
	controller.game.add_child(beam)
	beam.global_position = (start + end) * 0.5
	beam.global_basis = Basis(Quaternion(Vector3.UP, (end - start).normalized()))
	get_tree().create_timer(0.15).timeout.connect(beam.queue_free)


func punched(damage: float = 1.0, kind: String = "hit_front") -> String:
	if knocked_out:
		return "dodged"
	controller.officer_attacked(self)
	if attack_windup <= 0.0 and hit_time <= 0.0 and damage < 1.4 and randf() < 0.22:
		attack_animation = 0.3
		_play("fight/block_hit", 0.04, 1.0, true)
		return "blocked"
	hp -= damage
	attack_windup = 0.0
	attack_animation = 0.0
	hit_time = 0.36
	_play("fight/" + kind, 0.04, 1.0, true)
	if hp <= 0.01:
		knocked_out = true
		knockout_time = 7.0
		collider.set_deferred("disabled", true)
		character_animation.pause()
		_fall.call_deferred()
		return "down"
	return "hit"


func _fall() -> void:
	if not knocked_out or is_instance_valid(ragdoll):
		return
	ragdoll = RagdollProxy.new()
	add_child(ragdoll)
	var away: Vector3 = global_position - controller.game.player.global_position
	away.y = 0.0
	ragdoll.setup(self, HumanVisual.find_skeleton(character), away.normalized() * 6.0 + Vector3.UP * 2.0)


func _get_up() -> void:
	getting_up = true
	if is_instance_valid(ragdoll):
		var feet: Vector3 = ragdoll.feet_direction()
		visual.rotation = Vector3(0, atan2(feet.x, feet.z), 0)
		var position: Vector3 = ragdoll.stop(0.5)
		ragdoll = null
		global_position = Vector3(position.x, controller.game.ground_height(position), position.z)
		reset_physics_interpolation()
	_play("get_up", 0.0, 1.4, true)
	get_tree().create_timer(1.1).timeout.connect(func() -> void:
		getting_up = false
		knocked_out = false
		hp = 4.0
		attack_cooldown = 1.0
		collider.set_deferred("disabled", false))


func insulted() -> void:
	controller.game.say("Officer " + first_name, controller.game.line("police_warn"), self)


func defused() -> void:
	controller.talk(self)
