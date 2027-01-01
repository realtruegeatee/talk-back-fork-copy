extends Control

## Start menu, pause menu, settings and controls.
## The start menu hangs over the living street; the pause menu freezes it.

const Look = preload("res://ui_theme.gd")
const Quality = preload("res://quality.gd")
const SAVE := "user://settings.cfg"

const CONTROLS := [
	["W A S D", "Walk"], ["Shift", "Sprint"], ["Space", "Jump"], ["Ctrl", "Dodge or roll"], ["Left click", "Punch, keep clicking for combos"],
	["Hold left", "Charge a heavy punch"], ["Right click", "Block; tap just before a hit to parry"], ["E", "Talk and calm down"], ["Q", "Insult"], ["G", "Sit down or stand up"],
	["H", "Change shirt, helps to lose the police"], ["F12", "Save a screenshot"], ["Esc", "Pause"]
]
const DEFAULTS := {
	"master": 0.8, "effects": 1.0, "street": 0.8, "interface": 0.7, "sensitivity": 0.003, "field_of_view": 62.0,
	"quality": 2, "resolution": 0, "fullscreen": true, "vsync": true, "show_fps": false
}
const LIMITS := {
	"master": [0.0, 1.0], "effects": [0.0, 1.0], "street": [0.0, 1.0], "interface": [0.0, 1.0], "sensitivity": [0.0008, 0.008], "field_of_view": [50.0, 90.0],
	"quality": [0, 3], "resolution": [0, 4]
}

var game: Node3D
var hud: CanvasLayer
var open := false
var playing := false
var show_fps := false
var values := DEFAULTS.duplicate()
var shade: TextureRect
var title: Control
var pages := {}
var page := ""
var start_button: Button
var widgets := {}
var tour: Camera3D
var tour_time := 0.0
var saving := 0.0


func setup(owner_game: Node3D, owner_hud: CanvasLayer) -> void:
	game = owner_game
	hud = owner_hud


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	visible = false
	shade = TextureRect.new()
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	var gradient := GradientTexture2D.new()
	gradient.gradient = Gradient.new()
	gradient.gradient.colors = PackedColorArray([Color(0.02, 0.06, 0.045, 0.90), Color(0.02, 0.06, 0.045, 0.62), Color(0.02, 0.06, 0.045, 0.0)])
	gradient.gradient.offsets = PackedFloat32Array([0.0, 0.42, 0.78])
	shade.texture = gradient
	add_child(shade)
	_build_title()
	_build_main()
	_build_settings()
	_build_controls()
	load_settings()


# ---------------------------------------------------------------- building

## The one big gesture: the game's name as the sign of its own street.
func _build_title() -> void:
	title = Control.new()
	title.position = Vector2(92, 84)
	title.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(title)
	var pole := ColorRect.new()
	pole.color = Color(0.62, 0.65, 0.63)
	pole.position = Vector2(-34, -90)
	pole.size = Vector2(9, 1400)
	pole.mouse_filter = MOUSE_FILTER_IGNORE
	title.add_child(pole)
	var sign := PanelContainer.new()
	sign.mouse_filter = MOUSE_FILTER_IGNORE
	sign.add_theme_stylebox_override("panel", Look.blade(Vector2(30, 4)))
	sign.position = Vector2(-22, 0)
	title.add_child(sign)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	sign.add_child(row)
	row.add_child(Look.label("Talk Back", 92, Look.WHITE, Look.TITLE, false))
	var suffix := Look.label("St", 40, Look.WHITE, Look.TITLE, false)
	suffix.size_flags_vertical = SIZE_SHRINK_BEGIN
	suffix.add_theme_constant_override("line_spacing", 0)
	row.add_child(suffix)


func _page(name: String, top: float, width: float) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.position = Vector2(92, top)
	column.custom_minimum_size.x = width
	column.visible = false
	add_child(column)
	pages[name] = column
	return column


func _build_main() -> void:
	var column := _page("main", 262, 320)
	column.add_theme_constant_override("separation", 6)
	start_button = _entry("Start", resume)
	column.add_child(start_button)
	column.add_child(_entry("Settings", show_page.bind("settings")))
	column.add_child(_entry("Controls", show_page.bind("controls")))
	column.add_child(_entry("Quit", get_tree().quit))


## Menu line that turns into a sign of its own while it is selected.
func _entry(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_override("font", Look.SIGN)
	button.add_theme_font_size_override("font_size", 38)
	button.add_theme_color_override("font_pressed_color", Look.WHITE)
	button.size_flags_horizontal = SIZE_SHRINK_BEGIN
	button.custom_minimum_size.x = 250
	var margin := Vector2(18, 2)
	button.add_theme_stylebox_override("normal", Look.box(Color.TRANSPARENT, 6, margin, 2, Color.TRANSPARENT))
	for state in ["hover", "pressed", "focus"]:
		button.add_theme_stylebox_override(state, Look.box(Look.GREEN, 6, margin, 2))
	button.pressed.connect(func() -> void:
		game.sound.ui("click")
		action.call())
	button.mouse_entered.connect(button.grab_focus)
	button.focus_entered.connect(func() -> void:
		if open:
			game.sound.ui("hover"))
	return button


func _heading(parent: Control, text: String) -> void:
	var label := Look.label(text, 40, Look.WHITE, Look.SIGN)
	parent.add_child(label)


func _build_settings() -> void:
	var column := _page("settings", 84, 640)
	column.add_theme_constant_override("separation", 10)
	_heading(column, "Settings")
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(640, 470)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 9)
	scroll.add_child(list)
	_section(list, "Picture")
	_choice(list, "quality", "Quality", Quality.PRESETS)
	_choice(list, "resolution", "3D resolution", ["Automatic, keeps 60 FPS", "100 %", "85 %", "70 %", "55 %"])
	_slider(list, "field_of_view", "Field of view", 1.0, func(value: float) -> String: return "%d°" % roundi(value))
	_toggle(list, "fullscreen", "Fullscreen")
	_toggle(list, "vsync", "Vertical sync")
	_toggle(list, "show_fps", "Show frames per second")
	_section(list, "Sound")
	var percent := func(value: float) -> String: return "%d %%" % roundi(value * 100.0)
	_slider(list, "master", "Overall volume", 0.05, percent)
	_slider(list, "effects", "Effects", 0.05, percent)
	_slider(list, "street", "Street noise", 0.05, percent)
	_slider(list, "interface", "Menus", 0.05, percent)
	_section(list, "Mouse")
	_slider(list, "sensitivity", "Sensitivity", 0.0002, func(value: float) -> String: return "%.1f" % (value * 1000.0))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	column.add_child(row)
	row.add_child(_small("Back", show_page.bind("main")))
	row.add_child(_small("Reset to defaults", _reset))


func _build_controls() -> void:
	var column := _page("controls", 84, 620)
	column.add_theme_constant_override("separation", 14)
	_heading(column, "Controls")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 22)
	grid.add_theme_constant_override("v_separation", 7)
	column.add_child(grid)
	for item in CONTROLS:
		var caps := HBoxContainer.new()
		caps.add_theme_constant_override("separation", 4)
		for key in (item[0].split(" ") if item[0] == "W A S D" else [item[0]]):
			caps.add_child(hud.key_cap(key))
		grid.add_child(caps)
		grid.add_child(Look.label(item[1], 19))
	column.add_child(_small("Back", show_page.bind("main")))


func _small(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.size_flags_horizontal = SIZE_SHRINK_BEGIN
	button.pressed.connect(func() -> void:
		game.sound.ui("click")
		action.call())
	return button


func _section(parent: Control, text: String) -> void:
	var label := Look.label(text, 25, Look.AMBER, Look.SIGN)
	if parent.get_child_count() > 0:
		label.custom_minimum_size.y = 46
		label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	parent.add_child(label)


func _row(parent: Control, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 38
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)
	var label := Look.label(text, 19, Look.WHITE, Look.TEXT)
	label.custom_minimum_size.x = 230
	row.add_child(label)
	return row


func _slider(parent: Control, key: String, text: String, step: float, format: Callable) -> void:
	var row := _row(parent, text)
	var slider := HSlider.new()
	slider.min_value = LIMITS[key][0]
	slider.max_value = LIMITS[key][1]
	slider.step = step
	slider.custom_minimum_size.x = 270
	slider.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(slider)
	var number := Look.label("", 19)
	number.custom_minimum_size.x = 70
	row.add_child(number)
	slider.value_changed.connect(func(value: float) -> void:
		number.text = format.call(value)
		_change(key, value))
	widgets[key] = slider


func _choice(parent: Control, key: String, text: String, options: Array) -> void:
	var button := OptionButton.new()
	for option in options:
		button.add_item(option)
	button.custom_minimum_size.x = 270
	button.item_selected.connect(func(index: int) -> void: _change(key, index))
	_row(parent, text).add_child(button)
	widgets[key] = button


func _toggle(parent: Control, key: String, text: String) -> void:
	var button := CheckButton.new()
	button.toggled.connect(func(on: bool) -> void: _change(key, on))
	_row(parent, text).add_child(button)
	widgets[key] = button


# ---------------------------------------------------------------- opening and closing

func show_page(name: String) -> void:
	page = name
	for key in pages:
		pages[key].visible = key == name
	title.visible = name == "main"
	shade.modulate.a = 1.0
	if name == "main":
		start_button.grab_focus()


func show_start() -> void:
	playing = false
	start_button.text = "Start"
	_open()
	get_tree().paused = false
	game.player.process_mode = Node.PROCESS_MODE_DISABLED
	if not is_instance_valid(tour):
		tour = Camera3D.new()
		tour.fov = 58.0
		tour.far = 600.0
		tour.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		game.add_child(tour)
	tour.make_current()
	_update_tour(0.0)


func show_pause() -> void:
	start_button.text = "Resume"
	_open()
	get_tree().paused = true


func _open() -> void:
	open = true
	visible = true
	modulate.a = 1.0
	show_page("main")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if playing:
		game.sound.ui("open")


func resume() -> void:
	open = false
	get_tree().paused = false
	game.player.process_mode = Node.PROCESS_MODE_INHERIT
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var fade := create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 0.18)
	fade.tween_callback(func() -> void: visible = open)
	if not playing:
		playing = true
		_fly_to_player()
	_write()


func escape() -> void:
	if not open:
		show_pause()
	elif page != "main":
		show_page("main")
	elif playing:
		resume()


## The start camera drifts over the crossing.
func _update_tour(delta: float) -> void:
	tour_time += delta
	var angle := 0.62 + sin(tour_time * 0.045) * 0.22
	var center := Vector3(-3.0, 2.6, -4.0) - Vector3(game.city.origin)
	tour.look_at_from_position(center + Vector3(sin(angle) * 19.0, 2.2, cos(angle) * 19.0), center + Vector3(-5.0, 1.2, 0))


func _fly_to_player() -> void:
	if not is_instance_valid(tour):
		game.player.camera.make_current()
		return
	var from := tour.global_transform
	var start_fov := tour.fov
	var flight := create_tween()
	flight.tween_method(func(t: float) -> void:
		var target: Camera3D = game.player.camera
		tour.global_transform = from.interpolate_with(target.global_transform, t)
		tour.fov = lerpf(start_fov, target.fov, t), 0.0, 1.0, 1.1).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	flight.tween_callback(func() -> void:
		game.player.camera.make_current()
		tour.queue_free())
	hud.notice("Walk up to somebody and press E or Q. Your move.", 7.0)


func _process(delta: float) -> void:
	if open and not playing and is_instance_valid(tour):
		_update_tour(delta)
	if saving > 0.0:
		saving -= delta
		if saving <= 0.0:
			_write()


# ---------------------------------------------------------------- settings

func load_settings(path: String = SAVE) -> void:
	var file := ConfigFile.new()
	if file.load(path) == OK:
		for key in DEFAULTS:
			values[key] = _checked(key, file.get_value("settings", key, DEFAULTS[key]))
	_show_values()


## Broken or foreign files must never break the game.
static func _checked(key: String, value: Variant) -> Variant:
	var fallback: Variant = DEFAULTS[key]
	if fallback is bool:
		return value if value is bool else fallback
	if not (value is int or value is float) or not is_finite(float(value)):
		return fallback
	var limited := clampf(float(value), LIMITS[key][0], LIMITS[key][1])
	if fallback is int:
		return int(limited)
	return limited


func _show_values() -> void:
	for key in widgets:
		var widget: Control = widgets[key]
		if widget is HSlider:
			widget.set_value_no_signal(values[key])
			widget.value_changed.emit(values[key])
		elif widget is OptionButton:
			widget.select(values[key])
		else:
			widget.set_pressed_no_signal(values[key])
	_apply_all()


func _change(key: String, value: Variant) -> void:
	if values[key] == value:
		return
	values[key] = value
	_apply(key)
	saving = 0.6


func _apply_all() -> void:
	for key in values:
		if key != "resolution":
			_apply(key)


func _apply(key: String) -> void:
	var value: Variant = values[key]
	match key:
		"master", "effects", "street", "interface":
			var bus := AudioServer.get_bus_index("Master" if key == "master" else key.capitalize())
			if bus >= 0:
				AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(value, 0.0001)))
				AudioServer.set_bus_mute(bus, value <= 0.0)
		"sensitivity":
			game.mouse_sensitivity = value
		"field_of_view":
			if is_instance_valid(game.player):
				game.player.base_fov = value
		"quality", "resolution":
			hud.quality.choose(values.quality, values.resolution)
		"fullscreen":
			if DisplayServer.get_name() != "headless" and not OS.get_cmdline_args().has("--script"):
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if value else DisplayServer.WINDOW_MODE_MAXIMIZED)
		"vsync":
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if value else DisplayServer.VSYNC_DISABLED)
		"show_fps":
			show_fps = value


func _reset() -> void:
	values = DEFAULTS.duplicate()
	_show_values()
	_write()


func _write(path: String = SAVE) -> void:
	saving = 0.0
	var file := ConfigFile.new()
	for key in values:
		file.set_value("settings", key, values[key])
	if file.save(path) != OK:
		hud.notice("Settings could not be saved to " + ProjectSettings.globalize_path(path))
