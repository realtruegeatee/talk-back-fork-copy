extends CanvasLayer

## In-game display. Information sits where the player already looks: names and
## speech at the people, prompts at the bottom, own state in the lower left.

const Look = preload("res://ui_theme.gd")
const Minimap = preload("res://minimap.gd")
const Bubble = preload("res://speech_bubble.gd")
const Menu = preload("res://menu.gd")
const Quality = preload("res://quality.gd")

const MOODS := ["Calm", "Annoyed", "Annoyed", "Angry", "Furious", "Furious"]

var game: Node3D
var root: Control
var play_layer: Control
var bubble: Control
var subtitle: Label
var subtitle_time := 0.0
var plate: Control
var plate_name: Label
var plate_mood: Label
var plate_pips: Array[Panel] = []
var prompts: HBoxContainer
var prompt_state := ""
var health_fill: ColorRect
var health_trail: ColorRect
var health_label: Label
var health_shown := 100.0
var heat_box: Control
var heat_lamps: Array[Panel] = []
var heat_text: Label
var minimap: Control
var vignette: ColorRect
var hurt_amount := 0.0
var cover: ColorRect
var cover_label: Label
var cover_tween: Tween
var toast: Label
var toast_time := 0.0
var fps_label: Label
var menu: Control
var quality: Node
var target: CharacterBody3D
var seat: Node3D
var scan := 0.0

var menu_open: bool:
	get:
		return is_instance_valid(menu) and menu.open


func setup(owner_game: Node3D) -> void:
	game = owner_game


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = Look.theme()
	add_child(root)
	quality = Quality.new()
	quality.setup(game)
	add_child(quality)
	_build_effects()
	play_layer = Control.new()
	play_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	play_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(play_layer)
	_build_plate()
	bubble = Bubble.new()
	play_layer.add_child(bubble)
	_build_status()
	_build_heat()
	_build_lines()
	menu = Menu.new()
	menu.setup(game, self)
	root.add_child(menu)
	_build_cover()
	if DisplayServer.get_name() != "headless" and not OS.get_cmdline_args().has("--script"):
		menu.show_start.call_deferred()


# ---------------------------------------------------------------- building

func _build_effects() -> void:
	vignette = ColorRect.new()
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = preload("res://vignette.gdshader")
	vignette.material = material
	root.add_child(vignette)


func _build_cover() -> void:
	cover = ColorRect.new()
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.color = Color(0.01, 0.015, 0.013)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.visible = false
	root.add_child(cover)
	cover_label = Look.label("", 54, Look.WHITE, Look.TITLE, false)
	cover_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cover_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cover.add_child(cover_label)


## Name and mood float above the person you are facing.
func _build_plate() -> void:
	plate = Control.new()
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.visible = false
	play_layer.add_child(plate)
	var column := VBoxContainer.new()
	column.name = "Column"
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 2)
	column.custom_minimum_size.x = 220
	column.position = Vector2(-110, -66)
	plate.add_child(column)
	plate_name = Look.label("", 22, Look.WHITE, Look.SIGN)
	plate_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(plate_name)
	plate_mood = Look.label("", 15)
	plate_mood.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(plate_mood)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 3)
	column.add_child(row)
	for i in 5:
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(18, 5)
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(pip)
		plate_pips.append(pip)


func _build_status() -> void:
	var corner := Control.new()
	corner.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	corner.position += Vector2(30, -238)
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_layer.add_child(corner)
	minimap = Minimap.new()
	minimap.game = game
	minimap.size = Vector2(208, 160)
	corner.add_child(minimap)
	var frame := Panel.new()
	frame.position = Vector2(-3, -3)
	frame.size = Vector2(214, 166)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var border := Look.box(Color.TRANSPARENT, 7, Vector2.ZERO, 4)
	border.draw_center = false
	frame.add_theme_stylebox_override("panel", border)
	corner.add_child(frame)
	var bar := ColorRect.new()
	bar.color = Color(0.03, 0.06, 0.05, 0.72)
	bar.position = Vector2(-3, 171)
	bar.size = Vector2(214, 16)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	corner.add_child(bar)
	health_trail = ColorRect.new()
	health_trail.color = Look.AMBER
	health_trail.position = Vector2(2, 2)
	health_trail.size = Vector2(210, 12)
	bar.add_child(health_trail)
	health_fill = ColorRect.new()
	health_fill.color = Look.WHITE
	health_fill.position = Vector2(2, 2)
	health_fill.size = Vector2(210, 12)
	bar.add_child(health_fill)
	health_label = Look.label("", 16)
	health_label.position = Vector2(-3, 190)
	corner.add_child(health_label)


func _build_heat() -> void:
	heat_box = VBoxContainer.new()
	heat_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	heat_box.position += Vector2(-230, 28)
	heat_box.custom_minimum_size.x = 200
	heat_box.visible = false
	play_layer.add_child(heat_box)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 6)
	heat_box.add_child(row)
	for i in 5:
		var lamp := Panel.new()
		lamp.custom_minimum_size = Vector2(30, 14)
		row.add_child(lamp)
		heat_lamps.append(lamp)
	heat_text = Look.label("", 19)
	heat_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	heat_box.add_child(heat_text)


func _build_lines() -> void:
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	column.grow_horizontal = Control.GROW_DIRECTION_BOTH
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	column.offset_bottom = -34
	column.add_theme_constant_override("separation", 16)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_layer.add_child(column)
	subtitle = Look.label("", 24)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.custom_minimum_size.x = 640
	column.add_child(subtitle)
	prompts = HBoxContainer.new()
	prompts.alignment = BoxContainer.ALIGNMENT_CENTER
	prompts.add_theme_constant_override("separation", 10)
	prompts.custom_minimum_size.y = 34
	column.add_child(prompts)
	toast = Look.label("", 18)
	toast.position = Vector2(30, 26)
	toast.visible = false
	root.add_child(toast)
	fps_label = Look.label("", 16)
	fps_label.position = Vector2(12, 6)
	root.add_child(fps_label)


# ---------------------------------------------------------------- updates

func _process(delta: float) -> void:
	fps_label.visible = menu.show_fps
	if fps_label.visible:
		fps_label.text = "%d FPS   %d %%" % [roundi(quality.fps), roundi(quality.scale * 100.0)]
	if toast_time > 0.0:
		toast_time -= delta
		toast.visible = toast_time > 0.0
	if not is_instance_valid(game.player):
		return
	play_layer.visible = not menu_open
	subtitle_time = maxf(0.0, subtitle_time - delta)
	if menu_open or get_tree().paused:
		return
	scan -= delta
	if scan <= 0.0 or not is_instance_valid(target):
		scan = 0.1
		target = game.target_in_front(4.0)
		seat = game.nearest_seat(game.player, 2.6)
	_update_plate()
	_update_prompts()
	_update_status(delta)
	_update_heat()
	# The bubble already shows the words, so the line at the bottom is only
	# for speakers outside the picture and for messages.
	var covered: bool = is_instance_valid(bubble.actor) and bubble.visible and bubble.on_screen and bubble.text == subtitle.get_meta("line", "")
	subtitle.visible = subtitle_time > 0.0 and not covered
	hurt_amount = maxf(0.0, hurt_amount - delta * 1.9)
	var low := clampf((38.0 - game.player.health) / 38.0, 0.0, 1.0)
	var pulse := 0.0
	if low > 0.0 and game.player.downed <= 0.0:
		var beat := fmod(Time.get_ticks_msec() * 0.001, 1.0)
		pulse = low * (0.42 + 0.22 * exp(-beat * 5.0))
		if beat < 0.1:
			game.sound.heartbeat()
	vignette.material.set_shader_parameter("amount", maxf(hurt_amount, pulse))
	vignette.visible = hurt_amount > 0.01 or pulse > 0.01


func _update_plate() -> void:
	plate.visible = is_instance_valid(target) and not (bubble.visible and bubble.actor == target)
	if not plate.visible:
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	var head: Vector3 = target.get_global_transform_interpolated().origin + Vector3.UP * (1.45 if is_instance_valid(target.get("sitting_seat")) else 1.98)
	if camera.is_position_behind(head):
		plate.visible = false
		return
	plate.position = camera.unproject_position(head).round()
	var officer := target.is_in_group("officers")
	var level: int = game.police.heat if officer else clampi(target.anger, 0, 5)
	if not officer and target.fighting:
		level = 5
	plate_name.text = ("Officer " if officer else "") + target.first_name
	plate_mood.text = "" if officer else ("Fighting" if target.fighting else (MOODS[level] if level > 0 else target.temper.capitalize()))
	var color := Look.BLUE if officer else (Look.RED if level >= 4 else Look.AMBER)
	for i in plate_pips.size():
		plate_pips[i].add_theme_stylebox_override("panel", _lamp(color if i < level else Color(1, 1, 1, 0.32)))


static var lamps := {}


static func _lamp(color: Color) -> StyleBoxFlat:
	if not lamps.has(color):
		var box := Look.box(color, 2, Vector2.ZERO)
		box.shadow_color = Color(0, 0, 0, 0.45)
		box.shadow_size = 2
		lamps[color] = box
	return lamps[color]


func _update_prompts() -> void:
	var wanted := []
	if game.player.downed > 0.0 or game.player.arrested:
		pass
	elif is_instance_valid(game.player.sitting_seat):
		wanted = [["G", "Stand up"]]
		if is_instance_valid(target):
			wanted += [["E", "Talk"], ["Q", "Insult"]]
	elif is_instance_valid(target):
		wanted = [["E", "Talk"], ["Q", "Insult"]]
		if is_instance_valid(seat):
			wanted.append(["G", "Sit down"])
	elif is_instance_valid(seat):
		wanted = [["G", "Sit down"]]
	var state := str(wanted)
	if state == prompt_state:
		return
	prompt_state = state
	for child in prompts.get_children():
		child.queue_free()
	for item in wanted:
		prompts.add_child(key_cap(item[0]))
		var text := Look.label(item[1], 19)
		prompts.add_child(text)
		var gap := Control.new()
		gap.custom_minimum_size.x = 14
		prompts.add_child(gap)


static func key_cap(text: String) -> PanelContainer:
	var cap := PanelContainer.new()
	var style := Look.box(Look.WHITE, 5, Vector2(9, 1))
	style.border_width_bottom = 3
	style.border_color = Color(0.62, 0.66, 0.63)
	cap.add_theme_stylebox_override("panel", style)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var letter := Look.label(text, 18, Look.INK, Look.STRONG, false)
	letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	letter.custom_minimum_size.x = 13
	cap.add_child(letter)
	return cap


func _update_status(delta: float) -> void:
	var health: float = game.player.health
	health_shown = maxf(health, move_toward(health_shown, health, delta * 45.0))
	health_fill.size.x = 210.0 * health / 100.0
	health_trail.size.x = 210.0 * health_shown / 100.0
	health_fill.color = Look.RED if health <= 35 else Look.WHITE
	health_label.text = "Health %d" % game.player.health


func _update_heat() -> void:
	var heat: int = game.police.heat
	heat_box.visible = heat > 0
	if heat == 0:
		return
	var flash := fmod(Time.get_ticks_msec() * 0.002, 1.0) < 0.5
	var seen: bool = game.police.unseen < 0.6
	for i in heat_lamps.size():
		var lit := Look.BLUE if (i % 2 == 0) == flash or not seen else Look.RED
		heat_lamps[i].add_theme_stylebox_override("panel", _lamp(lit if i < heat else Color(1, 1, 1, 0.28)))
	if heat == 1:
		heat_text.text = "Police warning"
	elif seen:
		heat_text.text = "Police see you"
	else:
		heat_text.text = "Out of sight, stay hidden"


# ---------------------------------------------------------------- events

func say(speaker: String, text: String, duration: float = 4.0) -> void:
	subtitle.text = "%s: %s" % [speaker, text]
	subtitle.set_meta("line", text)
	subtitle_time = duration


func hurt(damage: float) -> void:
	hurt_amount = minf(1.0, maxf(hurt_amount, 0.35 + damage * 0.025))


## Fades to black, holds, and comes back; hides teleports.
func blackout(hold: float, fade: float, text: String = "") -> void:
	cover_label.text = text
	cover.visible = true
	cover.modulate.a = 0.0
	if cover_tween:
		cover_tween.kill()
	cover_tween = create_tween()
	cover_tween.tween_interval(0.25)
	cover_tween.tween_property(cover, "modulate:a", 1.0, fade * 0.6)
	cover_tween.tween_interval(hold)
	cover_tween.tween_property(cover, "modulate:a", 0.0, fade)
	cover_tween.tween_callback(cover.hide)


func notice(text: String, seconds: float = 4.0) -> void:
	toast.text = text
	toast.visible = true
	toast_time = seconds


func open_menu(start: bool) -> void:
	if start:
		menu.show_start()
	else:
		menu.show_pause()


func close_menu() -> void:
	menu.resume()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_ESCAPE:
		menu.escape()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_F12 and not menu_open:
		_screenshot()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	# Alt-tab pauses instead of leaving Milo standing in a fight.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_instance_valid(menu) and not menu.open and menu.playing:
		menu.show_pause()


func _screenshot() -> void:
	await RenderingServer.frame_post_draw
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var path := OS.get_user_data_dir().path_join("talk-back-" + stamp + ".png")
	var error := get_viewport().get_texture().get_image().save_png(path)
	notice("Screenshot saved to " + path if error == OK else "Could not save the screenshot to " + path)
