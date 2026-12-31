extends Control
## Start menu, settings, sensitivity, online lobby, and the in-game pause menu.

signal resume

const Screens := preload("res://scripts/screens.gd")
const MAP_NAMES := {"temple": "Flooded temple", "ramen": "Night Shift ramen bar", "tehran": "Tehran rooftops"}

var pause := false
var first := ""  # page to open on
var game  # the level under a pause or end screen
var page := ""
var _box: VBoxContainer
var _hero

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = _style()
	var back := ColorRect.new()
	back.color = Color(0.035, 0.05, 0.068, 0.82 if pause else 1.0)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	if not pause:
		_backdrop()
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not pause:
		centre.anchor_right = 0.55   # the menu sits left, a droid stands on the right
	add_child(centre)
	_box = VBoxContainer.new()
	_box.custom_minimum_size.x = 520
	_box.add_theme_constant_override("separation", 12)
	centre.add_child(_box)
	if not pause:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().paused = false
		Net.changed.connect(_on_net)
	show_page(first if first == "result" else "lobby" if not pause and Net.active else ("online" if not pause and Net.status != "" else "main"))

func _style() -> Theme:
	var t := Theme.new()
	for state in {"normal": [Color(0.09, 0.12, 0.16, 0.92), Color(0.3, 0.36, 0.44)], "hover": [Color(0.17, 0.2, 0.26, 0.96), Color(1.0, 0.6, 0.15)],
			"pressed": [Color(0.5, 0.28, 0.06, 0.96), Color(1.0, 0.7, 0.25)], "focus": [Color(0, 0, 0, 0), Color(1.0, 0.6, 0.15)]}.keys():
		var colours: Array = {"normal": [Color(0.09, 0.12, 0.16, 0.92), Color(0.3, 0.36, 0.44)], "hover": [Color(0.17, 0.2, 0.26, 0.96), Color(1.0, 0.6, 0.15)],
			"pressed": [Color(0.5, 0.28, 0.06, 0.96), Color(1.0, 0.7, 0.25)], "focus": [Color(0, 0, 0, 0), Color(1.0, 0.6, 0.15)]}[state]
		var box := StyleBoxFlat.new()
		box.bg_color = colours[0]
		box.border_color = colours[1]
		box.border_width_left = 6
		box.content_margin_left = 20
		t.set_stylebox(state, "Button", box)
	return t

## A battle droid under warm and cold light, slowly shifting its weight.
func _backdrop() -> void:
	var holder := SubViewportContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.anchor_left = 0.48
	holder.stretch = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	var view := SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	holder.add_child(view)
	var droid := preload("res://scripts/avatar.gd").new()
	droid.team = 1
	view.add_child(droid)
	droid.set_physics_process(false)
	droid.facing = Vector3(-0.4, 0, 1).normalized()
	droid._body.rotation.y = atan2(droid.facing.x, droid.facing.z)
	droid.state = droid.S.ENGAGE
	_hero = droid
	var cam := Camera3D.new()
	cam.fov = 36.0
	cam.position = Vector3(0.0, 1.35, 3.3)
	view.add_child(cam)
	cam.look_at(Vector3(0, 1.05, 0))
	for light in [[Color(1.0, 0.62, 0.3), 2.2, Vector3(-0.5, -0.9, 0)], [Color(0.35, 0.6, 1.0), 1.6, Vector3(-0.3, 2.4, 0)], [Color(0.8, 0.85, 1.0), 0.5, Vector3(-0.2, 0.3, 0)]]:
		var sun := DirectionalLight3D.new()
		sun.light_color = light[0]
		sun.light_energy = light[1]
		sun.rotation = light[2]
		view.add_child(sun)

func _process(delta: float) -> void:
	if _hero != null:
		_hero._animate(delta)

func _on_net() -> void:
	if page in ["online", "lobby"]:
		show_page("lobby" if Net.active and not Net.players.is_empty() else "online")

func show_page(name: String) -> void:
	page = name
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	call("_page_" + name)

# --- pieces ------------------------------------------------------------------------------

func _title(text: String, size := 44) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	_box.add_child(l)

func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 48
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(action)
	_box.add_child(b)
	return b

func _row(label: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 210
	l.add_theme_font_size_override("font_size", 20)
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	_box.add_child(row)

func _slider(label: String, key: String, low: float, high: float, step: float, show: String) -> void:
	var row := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = low
	s.max_value = high
	s.step = step
	s.value = Settings.get_value(key)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var v := Label.new()
	v.custom_minimum_size.x = 70
	var write := func(x: float): v.text = show % (x * 100.0 if show.ends_with("%%") else x)
	write.call(s.value)
	s.value_changed.connect(func(x):
		Settings.set_value(key, x)
		write.call(x))
	row.add_child(s)
	row.add_child(v)
	_row(label, row)

func _toggle(label: String, key: String) -> void:
	var c := CheckButton.new()
	c.button_pressed = Settings.get_value(key)
	c.toggled.connect(func(on): Settings.set_value(key, on))
	_row(label, c)

func _field(label: String, key: String, hint: String) -> void:
	var e := LineEdit.new()
	e.text = Settings.get_value(key)
	e.placeholder_text = hint
	e.max_length = 64
	e.text_changed.connect(func(t): Settings.set_value(key, t))
	_row(label, e)

# --- pages -------------------------------------------------------------------------------

func _page_main() -> void:
	if pause:
		_title("PAUSED" if not Net.in_match else "MENU")
		_button("Resume", func(): resume.emit())
		_button("Settings", show_page.bind("settings"))
		_button("Sensitivity", show_page.bind("sensitivity"))
		if Net.in_match and Net.is_host():
			_kick_buttons()
		_button("Leave match" if Net.in_match else "Main menu", func():
			Net.leave()
			Screens.go(get_tree(), "res://menu.tscn", "BATTLEFRONT", "Back to the menu..."))
		return
	_title("BATTLEFRONT", 64)
	_button("Play solo", show_page.bind("solo"))
	_button("Multiplayer", show_page.bind("online"))
	_button("Settings", show_page.bind("settings"))
	_button("Sensitivity", show_page.bind("sensitivity"))
	_button("Quit", func(): get_tree().quit())

func _page_result() -> void:
	var won: bool = game.result != "YOU WENT DOWN"
	_title(game.result, 56)
	_title(MAP_NAMES[game.map], 22)
	var total: int = game.droids.size()
	_title("Droids destroyed  %d of %d" % [total - game.droids_left(), total], 24)
	_title("Time  %d:%02d" % [int(game.elapsed) / 60, int(game.elapsed) % 60], 24)
	_button("Play again" if won else "Try again", func(): game.play_again())
	var maps := MAP_NAMES.keys()
	var next: String = maps[(maps.find(game.map) + 1) % maps.size()]
	_button("Next map: " + MAP_NAMES[next], func():
		load("res://scripts/main.gd").map = next
		Screens.go(get_tree(), "res://main.tscn", MAP_NAMES[next].to_upper()))
	_button("Main menu", func(): Screens.go(get_tree(), "res://menu.tscn", "BATTLEFRONT", "Back to the menu..."))

func _page_solo() -> void:
	_title("CHOOSE A MAP", 34)
	for map in MAP_NAMES:
		_button(MAP_NAMES[map], func():
			load("res://scripts/main.gd").map = map
			Screens.go(get_tree(), "res://main.tscn", MAP_NAMES[map].to_upper()))
	_button("Back", show_page.bind("main"))

func _page_settings() -> void:
	_title("SETTINGS", 34)
	_slider("Field of view", "fov", 60.0, 100.0, 1.0, "%.0f")
	_slider("Volume", "volume", 0.0, 1.0, 0.05, "%.0f%%")
	_toggle("Lighter graphics", "lighter")
	_toggle("Full screen", "fullscreen")
	_button("Reset to default", func():
		Settings.reset(["fov", "volume", "lighter", "fullscreen"])
		show_page("settings"))
	_button("Back", show_page.bind("main"))

func _page_sensitivity() -> void:
	_title("SENSITIVITY", 34)
	_slider("Mouse", "sensitivity", 0.1, 3.0, 0.05, "%.2f")
	_slider("While aiming", "ads_sensitivity", 0.1, 2.0, 0.05, "%.2f")
	_toggle("Invert up / down", "invert_y")
	_button("Reset to default", func():
		Settings.reset(["sensitivity", "ads_sensitivity", "invert_y"])
		show_page("sensitivity"))
	_button("Back", show_page.bind("main"))

## Rooms on this network, one button each. Click one and you are in.
func _page_online() -> void:
	Net.browse(true)
	_title("MULTIPLAYER", 34)
	_field("Your name", "name", "Name")
	_title("Games on your network", 20)
	if Net.rooms.is_empty():
		_title("Looking... When someone on your Wi-Fi hosts, their room appears here.", 16)
	for address in Net.rooms:
		var room: Dictionary = Net.rooms[address]
		var full: bool = room.mode == "duel" and room.players >= 2
		var text := "%s's room:  %s, %s  (%d%s%s)" % [room.name, Net.MODES[room.mode], MAP_NAMES.get(room.map, "?"), room.players,
			"/2" if room.mode == "duel" else " in", ", playing" if room.playing else ""]
		if room.v != Net.VERSION:
			text = "%s's room:  different game version" % room.name
		var b := _button(text, func(): Net.join(address))
		b.disabled = full or room.v != Net.VERSION
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 18)
	_button("Host a game", func(): Net.host())
	_field("Or join by address", "address", "e.g. 192.168.1.20")
	_button("Join address", func(): Net.join(Settings.get_value("address")))
	if Net.status != "":
		_title(Net.status, 18)
	_button("Back", func():
		Net.leave()
		Net.browse(false)
		show_page("main"))

func _kick_buttons() -> void:
	for id in Net.players:
		if id != 1:
			_button("Kick " + Net.players[id].name, func():
				Net.kick(id)
				show_page(page))

func _page_lobby() -> void:
	_title("LOBBY", 34)
	if Net.is_host():
		var mine := Array(IP.get_local_addresses()).filter(func(a): return a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172.") or a.begins_with("100."))
		_title("Your room shows up for anyone on your Wi-Fi. Address: " + (", ".join(PackedStringArray(mine)) if mine else "see your Wi-Fi settings"), 16)
	for team in (1 if Net.vs_droids() else 2):
		var names: Array = Net.players.values().filter(func(p): return p.team == team).map(func(p): return p.name)
		var who := ", ".join(PackedStringArray(names)) if names else "nobody"
		_title("%s:  %s" % ["YOUR TEAM" if Net.vs_droids() else Net.TEAMS[team], who], 22)
	if Net.mode == "bots":
		_title("ORANGE:  droids (first to %d)" % Net.BOT_KILLS, 22)
	if not Net.vs_droids():
		var row := HBoxContainer.new()
		for team in 2:
			var b := Button.new()
			b.text = "Join " + Net.TEAMS[team]
			b.custom_minimum_size.y = 48
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.add_theme_color_override("font_color", Net.COLOURS[team])
			b.disabled = Net.team_of(Net.my_id()) == team
			b.pressed.connect(func(): Net.join_team(team))
			row.add_child(b)
		_box.add_child(row)
	if Net.is_host():
		var modes := Net.MODES.keys()
		_button("Mode: " + Net.MODES[Net.mode], func(): Net.set_options(Net.map, modes[(modes.find(Net.mode) + 1) % modes.size()]))
		var maps := MAP_NAMES.keys()
		_button("Map: " + MAP_NAMES[Net.map], func(): Net.set_options(maps[(maps.find(Net.map) + 1) % maps.size()], Net.mode))
		var start := _button("Start match", func(): Net.start_match())
		start.disabled = Net.blocker() != ""
		if Net.blocker() != "":
			_title(Net.blocker(), 16)
		_kick_buttons()
	else:
		_title("%s on %s" % [Net.MODES[Net.mode], MAP_NAMES[Net.map]], 20)
		_title(Net.status, 18)
	_button("Leave", func():
		Net.leave()
		show_page("online"))
