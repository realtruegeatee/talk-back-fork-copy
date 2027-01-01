extends CharacterBody3D

const HumanVisual = preload("res://human_visual.gd")
const CombatScript = preload("res://combat.gd")
const Animator = preload("res://player_animator.gd")
const WALK_SPEED := 3.0
const SPRINT_SPEED := WALK_SPEED * 2.5
const GUARD_SPEED := 2.4
const BLOCK_SPEED := 1.5
const HEAD_HEIGHT := Vector3(0, 1.62, 0)
const HOLD_TO_CHARGE := 0.24
const PARRY_WINDOW := 0.28
const PARRY_COOLDOWN := 0.5
const OUTFITS := [Color(1, 1, 1, 0), Color(0.14, 0.27, 0.45, 1), Color(0.24, 0.36, 0.25, 1), Color(0.72, 0.7, 0.64, 1), Color(0.1, 0.1, 0.12, 1)]

var game: Node3D
var camera: Camera3D
var pivot: Node3D
var spring_arm: SpringArm3D
var visual: Node3D
var character: Node3D
var character_animation: AnimationPlayer
var animator: Node
var combat: Node
var female := false
var punch_held := false
var punch_time := 0.0
var sitting_seat: Node3D
var sitting_slot := -1
var arrested := false
var downed := 0.0
var outfit := 0
var stun_timer := 0.0
var health := 100
var regen_delay := 0.0
var regen := 0.0
var blocking := false
var block_age := 999.0
var parry_cooldown := 0.0
var sprinting := false
var action_cooldown := 0.0
var dodge_timer := 0.0
var dodge_direction := Vector3.ZERO
var bump_cooldown := 0.0
var jump_requested := false
var landing := 0.0
var has_been_grounded := false
var move := Vector3.ZERO # horizontal ground velocity
var lunge := Vector3.ZERO
var shoved := Vector3.ZERO
var facing := PI
var engaged := 0.0
var turn_rate := 0.0
var last_step := 0
var gesture := 0.0
var base_fov := 62.0


func _ready() -> void:
	var collider := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 1.8
	collider.shape = shape
	collider.position.y = 0.9
	add_child(collider)
	visual = Node3D.new()
	add_child(visual)
	character = HumanVisual.create(visual, HumanVisual.PLAYER)
	character_animation = HumanVisual.find_animation(character)
	animator = Animator.new()
	add_child(animator)
	animator.setup(character)
	combat = CombatScript.new()
	add_child(combat)
	combat.setup(self)
	visual.rotation.y = facing
	pivot = Node3D.new()
	pivot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(pivot)
	pivot.top_level = true
	pivot.global_position = global_position + HEAD_HEIGHT
	spring_arm = SpringArm3D.new()
	spring_arm.position = Vector3(0.45, 0.08, 0)
	spring_arm.rotation.x = -0.12
	spring_arm.spring_length = 3.4
	spring_arm.margin = 0.05
	spring_arm.collision_mask = 2 # walls and vehicles; people fade out instead
	var camera_shape := SphereShape3D.new()
	camera_shape.radius = 0.2
	spring_arm.shape = camera_shape
	pivot.add_child(spring_arm)
	spring_arm.add_excluded_object(get_rid())
	camera = Camera3D.new()
	camera.near = 0.08
	camera.far = 260.0
	base_fov = game.hud.menu.values.field_of_view
	camera.fov = base_fov
	spring_arm.add_child(camera)
	camera.current = true
	if not game.hud.menu_open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if arrested or downed > 0.0:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		pivot.rotate_y(-event.relative.x * game.mouse_sensitivity)
		spring_arm.rotation.x = clampf(spring_arm.rotation.x - event.relative.y * game.mouse_sensitivity, -1.05, 0.48)
	if stun_timer > 0.0:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Q:
			_interact("insult")
		elif event.keycode == KEY_E:
			_interact("defuse")
		elif event.keycode == KEY_SPACE:
			if is_instance_valid(sitting_seat):
				_stand_up()
			else:
				jump_requested = true
		elif event.keycode == KEY_G:
			_toggle_seat()
		elif event.keycode == KEY_F and is_instance_valid(sitting_seat):
			_stand_up()
		elif event.keycode == KEY_H:
			_change_clothes()
		elif event.keycode == KEY_CTRL:
			_dodge()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif event.pressed:
			_press_punch()
		else:
			_release_punch()


## The tap lands immediately; keep holding to wind up the big one.
func _press_punch() -> void:
	if is_instance_valid(sitting_seat) or dodge_timer > 0.0 or blocking:
		return
	punch_held = true
	punch_time = 0.0
	engaged = maxf(engaged, 2.5)
	combat.request(false)


func _release_punch() -> void:
	if combat.charging:
		combat.release_charge()
	punch_held = false


func _dodge() -> void:
	if dodge_timer > 0.0 or action_cooldown > 0.0 or is_instance_valid(sitting_seat) or not is_on_floor():
		return
	combat.cancel()
	dodge_timer = 0.42
	action_cooldown = 0.75
	var wish := _wish_direction()
	var forward := -pivot.global_basis.z
	var side := wish.dot(pivot.global_basis.x)
	game.sound.play_at("cloth", global_position + Vector3.UP, 0.0)
	if wish.length() > 0.1 and (engaged <= 0.0 or sprinting or wish.dot(forward) > 0.5):
		dodge_direction = wish
		facing = atan2(wish.x, wish.z)
		animator.play("roll", 0.05, 0.16, 2.7)
	else:
		dodge_direction = wish if wish.length() > 0.1 else pivot.global_basis.z
		var clip := "dodge_back" if absf(side) < 0.5 else ("dodge_right" if side > 0.0 else "dodge_left")
		animator.play("fight/" + clip, 0.04, 0.16, 1.0)
	dodge_direction.y = 0.0
	dodge_direction = dodge_direction.normalized()


func _wish_direction() -> Vector3:
	var input := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	).normalized()
	var direction := pivot.global_basis.x * input.x + pivot.global_basis.z * input.y
	direction.y = 0.0
	return direction.normalized()


func face(yaw: float, snap: bool = false) -> void:
	facing = yaw
	if snap:
		visual.rotation.y = lerp_angle(visual.rotation.y, yaw, 0.75)


func _physics_process(delta: float) -> void:
	combat.step(delta)
	if downed > 0.0:
		_update_downed(delta)
		return
	if arrested:
		velocity = Vector3.ZERO
		animator.speed = 0.0
		return
	action_cooldown = maxf(0.0, action_cooldown - delta)
	stun_timer = maxf(0.0, stun_timer - delta)
	dodge_timer = maxf(0.0, dodge_timer - delta)
	bump_cooldown = maxf(0.0, bump_cooldown - delta)
	landing = maxf(0.0, landing - delta)
	engaged = maxf(0.0, engaged - delta)
	if gesture > 0.0:
		gesture -= delta
		if gesture <= 0.0 and animator.current.begins_with("m_talk"):
			animator.release(0.35)
	_regenerate(delta)
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	_update_block(captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and combat.is_free() and dodge_timer <= 0.0 and stun_timer <= 0.0 and not is_instance_valid(sitting_seat), delta)
	if punch_held and combat.is_free():
		punch_time += delta
		if punch_time > HOLD_TO_CHARGE:
			combat.begin_charge()
	elif punch_held and not combat.charging:
		punch_time += delta
	if is_instance_valid(sitting_seat):
		velocity = Vector3.ZERO
		move = Vector3.ZERO
		animator.speed = 0.0
		global_position = sitting_seat.slot_position(sitting_slot)
		return
	var direction := _wish_direction()
	sprinting = Input.is_physical_key_pressed(KEY_SHIFT) and not blocking and direction.length() > 0.1 and not combat.charging
	if stun_timer > 0.0:
		direction = Vector3.ZERO
		blocking = false
		sprinting = false
	_move(direction, delta)
	_orient(direction, delta)
	_jump_and_fall(delta)
	animator.guard_target = 1.0 if engaged > 0.0 and not sprinting else 0.0
	animator.block_target = 1.0 if blocking else 0.0
	_footsteps()
	_check_bumps()


func _update_block(held: bool, delta: float) -> void:
	parry_cooldown = maxf(0.0, parry_cooldown - delta)
	if held and not blocking:
		block_age = 0.0 if parry_cooldown <= 0.0 else 999.0
		parry_cooldown = PARRY_COOLDOWN
	elif held:
		block_age += delta
	else:
		block_age = 999.0
	blocking = held


func _move(direction: Vector3, delta: float) -> void:
	var top := SPRINT_SPEED if sprinting else (GUARD_SPEED if engaged > 0.0 else WALK_SPEED)
	if blocking or combat.charging:
		top = BLOCK_SPEED
	if landing > 0.0:
		top *= 0.6
	if not combat.attack.is_empty():
		top = minf(top, 1.6)
	if dodge_timer > 0.0:
		var burst := smoothstep(0.0, 0.3, dodge_timer)
		move = dodge_direction * lerpf(1.5, 7.4, burst)
	else:
		# Quick to answer, slower to reach full sprint, firm when stopping or reversing.
		var goal := direction * top
		var rate := 17.0 if move.length() < WALK_SPEED else 9.0
		if goal.length() < move.length() or goal.dot(move) < 0.0:
			rate = 21.0
		if not is_on_floor():
			rate *= 0.35
		move = move.move_toward(goal, rate * delta)
	shoved = shoved.move_toward(Vector3.ZERO, delta * 14.0)
	velocity.x = move.x + lunge.x + shoved.x
	velocity.z = move.z + lunge.z + shoved.z


## Legs follow the movement, the chest keeps facing the opponent when engaged.
func _orient(direction: Vector3, delta: float) -> void:
	var pace := Vector2(move.x, move.z).length()
	var twist := 0.0
	animator.backwards = false
	var hips := facing
	if engaged > 0.0 and not sprinting and dodge_timer <= 0.0:
		if combat.is_free():
			var aim: Vector3 = -pivot.global_basis.z
			var target: Node3D = game.target_in_front(5.0)
			if target:
				aim = target.global_position - global_position
			facing = atan2(aim.x, aim.z)
		hips = facing
		if pace > 0.4:
			var relative := wrapf(atan2(move.x, move.z) - facing, -PI, PI)
			animator.backwards = absf(relative) > 1.75
			if animator.backwards:
				relative = wrapf(relative + PI, -PI, PI)
			relative = clampf(relative, -1.3, 1.3)
			hips = facing + relative
			twist = -relative
	elif direction.length() > 0.1 and combat.is_free():
		facing = atan2(direction.x, direction.z)
		hips = facing
	var before := visual.rotation.y
	visual.rotation.y = lerp_angle(visual.rotation.y, hips, 1.0 - exp(-(9.0 if sprinting else 13.0) * delta))
	turn_rate = lerpf(turn_rate, wrapf(visual.rotation.y - before, -PI, PI) / delta, 1.0 - exp(-10.0 * delta))
	animator.speed = pace
	animator.body.twist = lerpf(animator.body.twist, twist, 1.0 - exp(-14.0 * delta))
	# Lean into curves and into a hard start.
	var bank := clampf(-turn_rate * pace * 0.012, -0.24, 0.24) if engaged <= 0.0 else 0.0
	visual.rotation.z = lerpf(visual.rotation.z, bank, 1.0 - exp(-9.0 * delta))
	var push := clampf((direction.length() * (SPRINT_SPEED if sprinting else WALK_SPEED) - pace) * 0.035, -0.1, 0.16)
	animator.body.lean = lerpf(animator.body.lean, push if combat.is_free() else 0.0, 1.0 - exp(-8.0 * delta))


func _jump_and_fall(delta: float) -> void:
	var was_on_floor := is_on_floor()
	if jump_requested and was_on_floor and dodge_timer <= 0.0 and combat.is_free() and not blocking:
		velocity.y = 6.6
		animator.play("jump_loop", 0.1, 0.12, 1.0)
		game.sound.play_at("cloth", global_position + Vector3.UP, -2.0)
	jump_requested = false
	velocity.y -= (17.0 if velocity.y > 0.0 else 22.0) * delta
	var falling := velocity.y
	move_and_slide()
	if is_on_floor():
		if not was_on_floor and has_been_grounded and falling < -3.0:
			landing = 0.22
			if Vector2(move.x, move.z).length() > 1.0:
				animator.release(0.16)
			else:
				animator.play("jump_land", 0.05, 0.25, 2.4)
			game.sound.footstep(self, 1.6)
		has_been_grounded = true
	elif was_on_floor and velocity.y < -2.0 and animator.current != "jump_loop" and combat.is_free():
		animator.play("jump_loop", 0.2, 0.12)


func _footsteps() -> void:
	var step := int(animator.phase * 2.0)
	if step != last_step:
		last_step = step
		var pace := Vector2(move.x, move.z).length()
		if is_on_floor() and pace > 0.6 and dodge_timer <= 0.0:
			game.sound.footstep(self, clampf(pace / 4.0, 0.4, 1.5))


func _check_bumps() -> void:
	if bump_cooldown > 0.0 or Vector2(move.x, move.z).length() < 1.0:
		return
	for i in get_slide_collision_count():
		var other := get_slide_collision(i).get_collider()
		if other != null and other.is_in_group("pedestrians"):
			other.bump(sprinting)
			bump_cooldown = 1.0
			move *= 0.45
			combat.shake = maxf(combat.shake, 0.25)
			break


func _regenerate(delta: float) -> void:
	regen_delay = maxf(0.0, regen_delay - delta)
	if regen_delay > 0.0 or health >= 100:
		return
	regen += delta * 7.0
	if regen >= 1.0:
		health = mini(100, health + int(regen))
		regen = fmod(regen, 1.0)


func _process(delta: float) -> void:
	if not is_instance_valid(camera):
		return
	var real := delta / maxf(Engine.time_scale, 0.01)
	var goal := get_global_transform_interpolated().origin + HEAD_HEIGHT
	if is_instance_valid(sitting_seat):
		goal.y -= 0.35
	pivot.global_position = pivot.global_position.lerp(goal, 1.0 - exp(-16.0 * delta))
	var pace := Vector2(move.x, move.z).length()
	var length := 3.0 if engaged > 0.0 else lerpf(3.4, 3.9, clampf((pace - 3.0) / 4.5, 0.0, 1.0))
	spring_arm.spring_length = lerpf(spring_arm.spring_length, length, 1.0 - exp(-4.0 * delta))
	var view := base_fov + clampf((pace - 3.2) / 4.3, 0.0, 1.0) * 9.0
	if combat.charging:
		view -= 5.0
	camera.fov = lerpf(camera.fov, view, 1.0 - exp(-7.0 * delta))
	# Smooth noise instead of white noise: strong hits rattle, they do not flicker.
	var time := Time.get_ticks_msec() * 0.001
	var amount: float = combat.shake * combat.shake
	camera.rotation = Vector3(combat.kick + sin(time * 61.0) * 0.016 * amount, sin(time * 47.0 + 1.3) * 0.014 * amount, sin(time * 53.0 + 0.6) * 0.022 * amount)
	camera.h_offset = sin(time * 39.0) * 0.05 * amount
	if real > 0.0 and is_instance_valid(animator.body):
		var target: Node3D = game.target_in_front(5.0) if engaged <= 0.0 else null
		animator.body.look_weight = lerpf(animator.body.look_weight, 0.8 if target and combat.is_free() else 0.0, 1.0 - exp(-5.0 * delta))
		if target:
			animator.body.look_at_point = target.global_position + Vector3.UP * 1.6


func _interact(action: String) -> void:
	if action_cooldown > 0.0:
		return
	var target: CharacterBody3D = game.target_in_front()
	if target == null:
		game.say("You", "Nobody in reach. Face someone and step closer.")
		return
	action_cooldown = 0.55
	match action:
		"insult":
			if combat.is_free():
				animator.play("m_talk_angry", 0.2, 0.35, 1.25, true)
				gesture = 1.6
			game.say("Milo", game.line(_dialogue_category(action, target)), self)
			target.insulted()
		"defuse":
			engaged = 0.0
			if combat.is_free():
				animator.play("m_talk_b", 0.2, 0.35, 1.1, true)
				gesture = 1.8
			game.say("Milo", game.line(_dialogue_category(action, target)), self)
			target.defused()


func _dialogue_category(action: String, target: CharacterBody3D) -> String:
	var category := "player_" + action
	if not target.is_in_group("pedestrians"):
		return category
	if target.has_been_hit:
		return category + "_hit"
	if action == "insult":
		if target.insult_count > 0:
			return "player_insult_repeat"
		if target.temper == "hot-headed":
			return "player_insult_hot"
	elif action == "defuse":
		if target.bump_count > 0:
			return "player_defuse_bump"
		if target.proximity_stage > 0:
			return "player_defuse_space"
	return category


func _toggle_seat() -> void:
	if is_instance_valid(sitting_seat):
		_stand_up()
		return
	var seat: Node3D = game.nearest_seat(self)
	if seat == null:
		game.say("You", "No open seat nearby.")
		return
	var slot: int = seat.available_slot()
	if not seat.occupy(self, slot):
		return
	combat.cancel()
	sitting_seat = seat
	sitting_slot = slot
	collision_layer = 1
	collision_mask = 0
	global_position = seat.slot_position(slot)
	facing = seat.global_rotation.y
	visual.rotation = Vector3(0, facing, 0)
	animator.body.twist = 0.0
	animator.body.lean = 0.0
	animator.play("m_sit", 0.3, 0.3)
	game.sound.play_at("cloth", global_position, -4.0)


func _stand_up() -> void:
	if not is_instance_valid(sitting_seat):
		return
	var seat := sitting_seat
	sitting_seat = null
	sitting_slot = -1
	seat.release(self)
	global_position = seat.exit_position()
	collision_layer = 1
	collision_mask = 1
	animator.release(0.35)


func _change_clothes() -> void:
	if game.police.heat > 0 and game.police.unseen < 2.0:
		game.say("Milo", "Not while they're watching.")
		return
	outfit = (outfit + 1) % OUTFITS.size()
	HumanVisual.change_shirt(character, OUTFITS[outfit])
	game.sound.play_at("cloth", global_position + Vector3.UP, 2.0)
	game.police.disguise()


## `kind` names the side that was struck, see fight/hit_* clips.
func take_hit(damage: int, from_position: Vector3, kind: String = "hit_front", can_parry: bool = true) -> String:
	if arrested or downed > 0.0:
		return "ignored"
	if dodge_timer > 0.0:
		combat.defense(true)
		game.say("Milo", "Missed me.", self)
		return "dodged"
	var push := global_position - from_position
	push.y = 0.0
	push = push.normalized()
	engaged = maxf(engaged, 4.0)
	regen_delay = 6.0
	if blocking and can_parry and block_age <= PARRY_WINDOW:
		block_age = 999.0
		combat.parry()
		animator.play("fight/block_hit", 0.04, 0.15)
		return "parried"
	var outcome := "hit"
	if blocking:
		combat.defense(false)
		damage = maxi(1, damage / 4)
		shoved = push * 1.4
		animator.play("fight/block_hit", 0.04, 0.15)
		outcome = "blocked"
	else:
		shoved = push * 3.0
		if combat.attack.is_empty() or damage >= 14:
			combat.cancel()
			var forward := Vector3(sin(visual.rotation.y), 0, cos(visual.rotation.y))
			animator.play("fight/" + ("hit_back" if forward.dot(push) > 0.3 else kind), 0.04, 0.16, 1.0, move.length() > 1.0)
		combat.shake = maxf(combat.shake, 0.35 + damage * 0.02)
		game.sound.play_at("punch", global_position + Vector3.UP * 1.4)
		game.sound.play_at("hurt_m", global_position + Vector3.UP * 1.5, -5.0)
		if is_instance_valid(game.hud):
			game.hud.hurt(damage)
	health = maxi(0, health - damage)
	if health <= 0:
		if game.police.heat >= 2:
			health = 1
			game.police.arrest()
			return "down"
		_go_down()
		return "down"
	return outcome


func _go_down() -> void:
	downed = 3.4
	combat.cancel()
	animator.play("knockback", 0.05, 0.3, 0.9)
	game.sound.play_at("body_fall", global_position, 2.0)
	if is_instance_valid(game.hud):
		game.hud.blackout(1.2, 0.9, "Knocked out")


func _update_downed(delta: float) -> void:
	velocity = Vector3.ZERO
	move = Vector3.ZERO
	animator.speed = 0.0
	var before := downed
	downed = maxf(0.0, downed - delta)
	if before > 1.4 and downed <= 1.4:
		health = 100
		engaged = 0.0
		global_position = game.spawn_point()
		reset_physics_interpolation()
		pivot.global_position = global_position + HEAD_HEIGHT
		for npc in game.pedestrians:
			npc.reset_after_player_ko()
		animator.play("get_up", 0.0, 0.25, 1.15)
	if downed <= 0.0:
		game.say("Milo", "Time out. Let's try that again.", self)


func tasered(from_position: Vector3) -> void:
	if arrested or downed > 0.0:
		return
	if dodge_timer > 0.0:
		combat.defense(true)
		return
	take_hit(5, from_position, "hit_front", false)
	if not blocking and not arrested and downed <= 0.0:
		stun_timer = 1.2
		combat.cancel()
		animator.play("fight/hit_body", 0.05, 0.25, 0.45)
