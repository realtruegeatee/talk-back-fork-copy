extends Node

## Player melee. Timing lives here in game time; the animation only follows,
## so a contact never depends on frame rate or blending.

const HumanVisual = preload("res://human_visual.gd")
## contact: seconds until the hit, cancel: next punch may start, end: control returns.
const MOVES := {
	"jab": {"contact": 0.095, "cancel": 0.20, "end": 0.28, "reach": 1.75, "damage": 0.5, "push": 1.8, "hit": "hit_front", "weight": 0.35},
	"cross": {"contact": 0.105, "cancel": 0.24, "end": 0.34, "reach": 1.8, "damage": 0.5, "push": 2.4, "hit": "hit_front", "weight": 0.5},
	"body": {"contact": 0.115, "cancel": 0.26, "end": 0.38, "reach": 1.75, "damage": 0.5, "push": 2.0, "hit": "hit_body", "weight": 0.55},
	"hook": {"contact": 0.12, "cancel": 0.28, "end": 0.40, "reach": 1.6, "damage": 1.0, "push": 3.2, "hit": "hit_right", "weight": 0.75},
	"uppercut": {"contact": 0.13, "cancel": 0.32, "end": 0.44, "reach": 1.6, "damage": 1.0, "push": 3.6, "hit": "hit_front", "weight": 0.85},
	"kick": {"contact": 0.15, "cancel": 0.36, "end": 0.50, "reach": 2.1, "damage": 1.0, "push": 6.0, "hit": "hit_body", "weight": 0.9},
	"charged": {"contact": 0.10, "cancel": 0.40, "end": 0.56, "reach": 2.0, "damage": 1.5, "push": 6.5, "hit": "hit_left", "weight": 1.0}
}
const COMBOS := [["jab", "cross", "hook", "uppercut"], ["jab", "body", "hook", "cross"], ["cross", "hook", "cross", "uppercut"]]
const CHARGE_POSE := 0.10

var player: CharacterBody3D
var attack := "" # running move, empty when free
var time := 0.0
var combo := 0
var chain := 0
var combo_window := 0.0
var queued := false
var queued_charge := false
var charging := false
var charge_time := 0.0
var impact_done := false
var landed := false
var freeze_until := 0
var slow_until := 0
var slow_after := false
var flash_target: Node3D
var flash_until := 0
var shake := 0.0
var kick := 0.0
var victim: CharacterBody3D


func setup(owner_player: CharacterBody3D) -> void:
	player = owner_player
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if freeze_until > 0 and now >= freeze_until:
		freeze_until = 0
		if slow_after:
			Engine.time_scale = 0.3
			slow_until = now + 260
			slow_after = false
		else:
			Engine.time_scale = 1.0
	if slow_until > 0 and now >= slow_until:
		slow_until = 0
		Engine.time_scale = 1.0
	if flash_until > 0:
		if is_instance_valid(flash_target):
			HumanVisual.set_flash(flash_target, clampf((flash_until - now) / 90.0, 0.0, 1.0))
		if now >= flash_until:
			flash_until = 0
			flash_target = null


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func step(delta: float) -> void:
	combo_window = maxf(0.0, combo_window - delta)
	shake = maxf(0.0, shake - delta * 4.0)
	kick = lerpf(kick, 0.0, minf(delta * 14.0, 1.0))
	if charging:
		charge_time += delta
		if charge_time >= CHARGE_POSE:
			player.animator.set_rate(0.0)
	if attack.is_empty():
		return
	time += delta
	var move: Dictionary = MOVES[attack]
	if not impact_done and time >= move.contact:
		impact_done = true
		_resolve_impact(move)
	if queued and time >= move.cancel:
		var charged := queued_charge
		queued = false
		start(charged)
	elif time >= move.end:
		attack = ""


func is_free() -> bool:
	return attack.is_empty() and not charging


## A tap punches at once; presses during a punch are buffered.
func request(charged: bool = false) -> void:
	if not attack.is_empty() and time < MOVES[attack].cancel:
		queued = true
		queued_charge = charged
	else:
		start(charged)


func begin_charge() -> void:
	if not is_free():
		return
	charging = true
	charge_time = 0.0
	_face_target(3.0)
	player.animator.play("fight/charged", 0.08, 0.2)


func release_charge() -> void:
	if charging:
		charging = false
		start(true)


func cancel() -> void:
	attack = ""
	queued = false
	charging = false


func start(charged: bool) -> void:
	charging = false
	var resumed: bool = charged and player.animator.current == "fight/charged" and charge_time > 0.0
	if charged:
		attack = "charged"
		combo = 0
	elif player.sprinting and Vector2(player.velocity.x, player.velocity.z).length() > 4.0:
		attack = "kick"
		combo = 0
	else:
		if combo_window <= 0.0 or combo >= 4:
			combo = 0
			chain = randi() % COMBOS.size()
		attack = COMBOS[chain][combo]
		combo += 1
	combo_window = 0.9
	time = 0.0
	impact_done = false
	landed = false
	_face_target(3.2 if attack == "kick" else 2.6)
	var on_the_move: bool = attack != "kick" and Vector2(player.velocity.x, player.velocity.z).length() > 0.8
	if resumed:
		player.animator.set_rate(1.0)
		charge_time = 0.0
	else:
		player.animator.play("fight/" + attack, 0.045, 0.14, 1.0, on_the_move)
		if charged:
			time = -CHARGE_POSE
	if is_instance_valid(victim) and victim.has_method("sense_attack"):
		victim.sense_attack(attack, MOVES[attack].contact - time)
	player.game.sound.play_at("whoosh", player.global_position + Vector3.UP * 1.3, 0.0, 0.8 if MOVES[attack].weight > 0.7 else 1.1)


## Soft lock: turn to whoever is in front and close the last bit of distance.
func _face_target(distance: float) -> void:
	victim = player.game.target_in_front(distance)
	var direction: Vector3 = -player.pivot.global_basis.z
	player.lunge = Vector3.ZERO
	if victim:
		var offset := victim.global_position - player.global_position
		offset.y = 0.0
		direction = offset
		player.lunge = offset.normalized() * clampf((offset.length() - 1.05) / 0.12, 0.0, 6.5)
	player.face(atan2(direction.x, direction.z), true)


func _resolve_impact(move: Dictionary) -> void:
	player.lunge = Vector3.ZERO
	var target: CharacterBody3D = player.game.target_in_front(move.reach)
	if target == null:
		return
	landed = true
	victim = target
	var heavy: bool = move.weight > 0.7
	var spot := target.global_position + Vector3.UP * (1.05 if move.hit == "hit_body" else 1.5)
	var away: Vector3 = target.global_position - player.global_position
	away.y = 0.0
	away = away.normalized()
	var outcome: String = target.punched(move.damage, move.hit)
	if outcome == "dodged":
		landed = false
		return
	if outcome == "blocked":
		player.game.sound.play_at("block", spot)
		target.knockback = away * move.push * 0.5
		_freeze(25)
		shake = maxf(shake, 0.2)
		return
	target.knockback = away * move.push
	var finishing := outcome == "down"
	if is_instance_valid(flash_target):
		HumanVisual.set_flash(flash_target, 0.0)
	flash_target = target.character
	flash_until = Time.get_ticks_msec() + 90
	player.game.sound.play_at("punch_heavy" if heavy else "punch", spot, move.weight * 3.0)
	player.game.sound.play_at("hurt_f" if target.female else "hurt_m", spot, -3.0)
	player.game.effects.impact(spot - away * 0.15, -away, heavy)
	shake = maxf(shake, 0.25 + move.weight * 0.6)
	kick = -0.018 - move.weight * 0.03
	player.camera.fov += 1.0 + move.weight * 3.0
	_freeze(roundi(35 + move.weight * 45))
	slow_after = finishing


func _freeze(milliseconds: int) -> void:
	freeze_until = Time.get_ticks_msec() + milliseconds
	slow_until = 0
	Engine.time_scale = 0.03


func defense(perfect: bool) -> void:
	player.game.sound.play_at("whoosh" if perfect else "block", player.global_position + Vector3.UP)
	if not perfect:
		player.game.effects.impact(player.global_position + Vector3(0, 1.2, 0), Vector3.UP, false)


func parry() -> void:
	defense(false)
	player.game.sound.play_at("whoosh", player.global_position + Vector3.UP, 0.0, 1.3)
	shake = maxf(shake, 0.3)
	_freeze(45)


func knockout_landing(location: Vector3) -> void:
	player.game.sound.play_at("body_fall", location, 2.0)
	player.game.effects.dust(location)
