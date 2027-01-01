extends Control
## Start menu, settings, sensitivity, online rooms and lobby, pause menu and end screen.

signal resume

const UI := preload("res://scripts/ui.gd")
const Screens := preload("res://scripts/screens.gd")
const MAP_NAMES := {"temple": "Flooded temple", "ramen": "Night Shift ramen bar", "tehran": "Tehran rooftops"}

var pause := false
var first := ""  # page to open on
var game  # the level under a pause or end screen
var page := ""
var _box: VBoxContainer
var _rooms: VBoxContainer
var _status: Label
var _scroll: ScrollContainer  # the lobby's player lists
var _stale := false  # the lobby changed while a dropdown was open
var _hero

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UI.theme()
	add_to_group("pad_menu")   # Pad steps the focus here with the d-pad and left stick
	var back := ColorRect.new()
	back.color = Color(UI.GROUND, 0.88 if pause else 1.0)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	if not pause:
		_backdrop()
	# A column on the left of the front menu (a droid stands on the right), centred over a match.
	var frame := MarginContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["top", "bottom"]:
		frame.add_theme_constant_override("margin_" + side, 32)
	frame.add_theme_constant_override("margin_left", 32 if pause else 140)
	frame.add_theme_constant_override("margin_right", 32)
	add_child(frame)
	_box = VBoxContainer.new()
	_box.custom_minimum_size.x = 540
	_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if pause else Control.SIZE_SHRINK_BEGIN
	_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_box.add_theme_constant_override("separation", 10)
	frame.add_child(_box)
	if not pause:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().paused = false
		Net.changed.connect(_on_net)
	show_page(first if first == "result" else "lobby" if not pause and Net.active else ("online" if not pause and Net.status != "" else "main"))

## A battle droid under warm and cold light, slowly shifting its weight.
func _backdrop() -> void:
	var holder := SubViewportContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.anchor_left = 0.5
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

## A pad's A with nothing highlighted only brings the highlight back, so it never presses blind.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.is_action_pressed("ui_accept") and rescue_focus():
		get_viewport().set_input_as_handled()

## Puts the highlight back on this page's main button if a controller user lost it (the room
## list refreshed under it, a click landed on empty space, a text box let go). True if it did.
func rescue_focus() -> bool:
	if _picking():
		return false
	var had := get_viewport().gui_get_focus_owner()
	if had != null and is_ancestor_of(had) and had.is_visible_in_tree():
		return false
	var buttons := _box.find_children("*", "Button", true, false).filter(func(b): return not b.disabled and b.is_visible_in_tree() and b.text != "Kick")
	if buttons.is_empty():
		return false
	var main: Array = buttons.filter(func(b): return b.theme_type_variation == &"Primary")
	(main[0] if not main.is_empty() else buttons[0]).grab_focus()
	return true

## Esc steps back a page on the front menu. A pad's B does too, and in the pause menu steps
## back to its first page, then resumes (Esc there still closes the menu straight away).
func _unhandled_input(event: InputEvent) -> void:
	if pause and event is InputEventJoypadButton and event.is_action_pressed("ui_cancel"):
		if page in ["settings", "sensitivity"]:
			get_viewport().set_input_as_handled()
			show_page("main")
		elif page == "main" and (game == null or game.result == "" or Net.in_match):
			get_viewport().set_input_as_handled()
			resume.emit()
		return
	if pause or not event.is_action_pressed("ui_cancel") or page in ["main", "lobby"]:
		return
	get_viewport().set_input_as_handled()
	if page == "online":
		Net.leave()
	show_page("main")

## The room list refreshes by itself, so only that part is rebuilt: typing is never interrupted.
func _on_net() -> void:
	if page == "online" and not (Net.active and not Net.players.is_empty()):
		_fill_rooms()
	elif page == "lobby" and _picking():
		_stale = true  # rebuilding now would shut the list under the host's mouse
	elif page in ["online", "lobby"]:
		show_page("lobby" if Net.active and not Net.players.is_empty() else "online")

func _picking() -> bool:
	return _box.find_children("*", "OptionButton", true, false).any(func(o): return o.get_popup().visible)

func show_page(name: String) -> void:
	_stale = false
	var same := name == page
	page = name
	var had := get_viewport().gui_get_focus_owner()
	var keep := str(had.get_meta("key", "")) if had != null and is_ancestor_of(had) else ""
	var at := _scroll.scroll_vertical if same and is_instance_valid(_scroll) else 0
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_rooms = null
	Net.browse(name == "online")
	call("_page_" + name)
	if at > 0 and name == "lobby":
		# Once the list has its height again, go back to where the host was looking.
		_scroll.set_deferred.call_deferred("scroll_vertical", at)
	# Keyboard focus: where it was after a refresh, else the first button.
	var buttons := _box.find_children("*", "Button", true, false).filter(func(b): return not b.disabled)
	for b in buttons:
		if same and keep != "" and b.get_meta("key", "") == keep:
			b.grab_focus.call_deferred()
			return
	# Never a Kick button by default: Enter must not remove someone.
	var safe := buttons.filter(func(b): return b.text != "Kick")
	safe.sort_custom(func(a, b): return a.theme_type_variation == &"Primary" and b.theme_type_variation != &"Primary")
	if not safe.is_empty() and get_viewport().gui_get_focus_owner() == null:
		safe[0].grab_focus.call_deferred()

# --- pieces ------------------------------------------------------------------------------

func _heading(words: String, note := "", size := 56) -> void:
	var l := UI.text(words, size, UI.TEXT, UI.DISPLAY)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_box.add_child(l)
	if note != "":
		_note(note)
	_gap(10)

func _note(words: String, color := UI.MUTED) -> Label:
	var l := UI.text(words, 18, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 540
	_box.add_child(l)
	return l

func _gap(height: int) -> void:
	var c := Control.new()
	c.custom_minimum_size.y = height
	_box.add_child(c)

func _button(words: String, action: Callable, kind := "", into: Container = null) -> Button:
	var b := Button.new()
	b.text = words
	b.theme_type_variation = kind
	b.custom_minimum_size.y = 54 if kind == "Primary" else 48
	b.set_meta("key", words)
	b.pressed.connect(action)
	(into if into != null else _box).add_child(b)
	return b

func _row(label: String, control: Control) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 46
	var l := UI.text(label, 20, UI.MUTED)
	l.custom_minimum_size.x = 200
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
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
	var v := UI.text("", 20)
	v.custom_minimum_size.x = 76
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var write := func(x: float): v.text = show % (x * 100.0 if show.ends_with("%%") else x)
	write.call(s.value)
	s.value_changed.connect(func(x):
		Settings.set_value(key, x)
		write.call(x))
	row.add_child(s)
	row.add_child(v)
	_row(label, row)

## A switch that says what it is set to.
func _toggle(label: String, key: String) -> void:
	var c := Button.new()
	c.toggle_mode = true
	c.button_pressed = Settings.get_value(key)
	c.text = "On" if c.button_pressed else "Off"
	c.custom_minimum_size = Vector2(96, 40)
	c.set_meta("key", key)   # the setting, not the label: mouse and pad both have "Invert up / down"
	c.toggled.connect(func(on):
		c.text = "On" if on else "Off"
		Settings.set_value(key, on))
	var holder := HBoxContainer.new()
	holder.alignment = BoxContainer.ALIGNMENT_END
	holder.add_child(c)
	_row(label, holder)

func _field(label: String, key: String, hint: String) -> void:
	var e := LineEdit.new()
	e.text = Settings.get_value(key)
	e.placeholder_text = hint
	e.max_length = 64
	e.custom_minimum_size.y = 42
	e.text_changed.connect(func(t): Settings.set_value(key, t))
	_row(label, e)

func _choice(label: String, names: Dictionary, current: String, action: Callable) -> void:
	var o := OptionButton.new()
	var keys := names.keys()
	for k in keys:
		o.add_item(names[k])
	o.selected = keys.find(current)
	o.custom_minimum_size.y = 46
	o.set_meta("key", label)
	o.item_selected.connect(func(i): action.call(keys[i]))
	o.get_popup().popup_hide.connect(func():
		if _stale:
			_on_net.call_deferred())
	_row(label, o)

func _to_menu() -> void:
	Screens.go(get_tree(), "res://menu.tscn", "BATTLEFRONT", "Back to the menu")

func _play(map: String) -> void:
	load("res://scripts/main.gd").map = map
	Screens.go(get_tree(), "res://main.tscn", MAP_NAMES[map].to_upper())

# --- pages -------------------------------------------------------------------------------

func _page_main() -> void:
	if pause:
		_heading("PAUSED" if not Net.in_match else "MENU", "" if not Net.in_match else "The match carries on while this is open.")
		_button("Resume", func(): resume.emit(), "Primary")
		_button("Settings", show_page.bind("settings"))
		_button("Sensitivity", show_page.bind("sensitivity"))
		if not Net.in_match and game != null:
			# M on the keyboard; here so a controller can do it too.
			var maps := MAP_NAMES.keys()
			var next: String = maps[(maps.find(game.map) + 1) % maps.size()]
			_button("Next map: " + MAP_NAMES[next], _play.bind(next))
		if Net.in_match and Net.is_host() and Net.players.size() > 1:
			_gap(8)
			for id in Net.players:
				if id != 1:
					_player_row(id, _box)
		_gap(8)
		_button("Leave match" if Net.in_match else "Main menu", func():
			Net.leave()
			_to_menu(), "Quiet")
		return
	_heading("BATTLEFRONT", "", 96)
	_button("Play solo", show_page.bind("solo"), "Primary")
	_button("Multiplayer", show_page.bind("online"))
	_button("Settings", show_page.bind("settings"))
	_button("Sensitivity", show_page.bind("sensitivity"))
	_gap(8)
	_button("Quit", func(): get_tree().quit(), "Quiet")

## What to do after a solo fight is decided.
func _page_result() -> void:
	var won: bool = game.result != "YOU WENT DOWN"
	_heading(game.result, MAP_NAMES[game.map], 72)
	var total: int = game.droids.size()
	for line in [["Droids destroyed", "%d of %d" % [total - game.droids_left(), total]], ["Time", "%d:%02d" % [int(game.elapsed) / 60, int(game.elapsed) % 60]]]:
		var v := UI.text(line[1], 30, UI.ACCENT if won else UI.TEXT, UI.DISPLAY)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_row(line[0], v)
		_box.add_child(HSeparator.new())
	_gap(14)
	_button("Play again" if won else "Try again", func(): game.play_again(), "Primary")
	var maps := MAP_NAMES.keys()
	var next: String = maps[(maps.find(game.map) + 1) % maps.size()]
	_button("Next map: " + MAP_NAMES[next], _play.bind(next))
	_button("Main menu", _to_menu, "Quiet")

func _page_solo() -> void:
	_heading("CHOOSE A MAP")
	for map in MAP_NAMES:
		_button(MAP_NAMES[map], _play.bind(map))
	_gap(8)
	_button("Back", show_page.bind("main"), "Quiet")

func _page_settings() -> void:
	_heading("SETTINGS")
	_slider("Field of view", "fov", 60.0, 100.0, 1.0, "%.0f")
	_slider("Volume", "volume", 0.0, 1.0, 0.05, "%.0f%%")
	_toggle("Lighter graphics", "lighter")
	_toggle("Full screen", "fullscreen")
	_toggle("Show frame rate", "show_fps")
	_gap(10)
	_button("Back", show_page.bind("main"), "Primary")
	_button("Reset to default", func():
		Settings.reset(["fov", "volume", "lighter", "fullscreen", "show_fps"])
		show_page("settings"), "Quiet")

func _page_sensitivity() -> void:
	_heading("SENSITIVITY")
	_box.add_child(UI.text("Mouse", 26, UI.TEXT, UI.LABEL))
	_slider("Look speed", "sensitivity", 0.1, 3.0, 0.05, "%.2f")
	_slider("While aiming", "ads_sensitivity", 0.1, 2.0, 0.05, "%.2f")
	_toggle("Invert up / down", "invert_y")
	_gap(6)
	_box.add_child(UI.text("Controller", 26, UI.TEXT, UI.LABEL))
	_slider("Look speed", "pad_sensitivity", 0.2, 3.0, 0.05, "%.2f")
	_slider("While aiming", "pad_ads_sensitivity", 0.1, 2.0, 0.05, "%.2f")
	_toggle("Invert up / down", "pad_invert_y")
	_slider("Stick dead zone", "pad_deadzone", 0.05, 0.4, 0.01, "%.0f%%")
	_gap(10)
	_button("Back", show_page.bind("main"), "Primary")
	_button("Reset to default", func():
		Settings.reset(["sensitivity", "ads_sensitivity", "invert_y", "pad_sensitivity", "pad_ads_sensitivity", "pad_invert_y", "pad_deadzone"])
		show_page("sensitivity"), "Quiet")

## Rooms on this network, one button each. Click one and you are in.
func _page_online() -> void:
	_heading("MULTIPLAYER")
	_field("Your name", "name", "Name")
	_gap(6)
	_box.add_child(UI.text("Games on your network", 26, UI.TEXT, UI.LABEL))
	_rooms = VBoxContainer.new()
	_rooms.add_theme_constant_override("separation", 8)
	_box.add_child(_rooms)
	_status = _note("", UI.ACCENT)
	_fill_rooms()
	_button("Host a game", func(): Net.host(), "Primary")
	_gap(6)
	_field("Or by address", "address", "e.g. 192.168.1.20")
	_button("Join address", func(): Net.join(Settings.get_value("address")))
	_button("Back", func():
		Net.leave()
		show_page("main"), "Quiet")

func _fill_rooms() -> void:
	if _rooms == null:
		return
	_status.text = Net.status
	_status.visible = Net.status != ""
	for c in _rooms.get_children():
		_rooms.remove_child(c)
		c.queue_free()
	if Net.rooms.is_empty():
		var empty := PanelContainer.new()
		empty.add_theme_stylebox_override("panel", UI.box(Color.TRANSPARENT, UI.LINE, 1))
		var l := UI.text("None yet. When someone on your Wi-Fi hosts, their room shows up here.", 18, UI.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(500, 56)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		empty.add_child(l)
		_rooms.add_child(empty)
		return
	for address in Net.rooms:
		var room: Dictionary = Net.rooms[address]
		var full: bool = room.mode == "duel" and room.players >= 2
		var other: bool = room.v != Net.VERSION
		var detail: String = "Different game version: update both copies" if other else "%s  ·  %s" % [Net.MODES[room.mode], MAP_NAMES.get(room.map, "?")]
		var count: String = "" if other else ("Full" if full else "%d %s" % [room.players, "playing" if room.playing else "waiting"])
		var b := _button("", func(): Net.join(address), "", _rooms)
		b.custom_minimum_size.y = 68
		b.disabled = full or other
		b.set_meta("key", address)
		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var names := VBoxContainer.new()
		names.add_theme_constant_override("separation", -4)
		names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		names.mouse_filter = Control.MOUSE_FILTER_IGNORE
		names.add_child(UI.text(room.name + "'s room", 24, UI.TEXT, UI.LABEL))
		names.add_child(UI.text(detail, 16, UI.MUTED))
		row.add_child(names)
		var n := UI.text(count, 22, UI.ACCENT, UI.LABEL)
		n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(n)
		b.add_child(row)

## One player's name, with the host's kick button beside everyone but the host.
func _player_row(id: int, into: Container) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 40
	var l := UI.text(Net.players[id].name + ("  (you)" if id == Net.my_id() else ""), 22)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	row.add_child(l)
	if Net.is_host() and id != 1:
		var b := _button("Kick", func():
			Net.kick(id)
			show_page(page), "Quiet", row)
		b.custom_minimum_size.y = 36
		b.set_meta("key", "kick%d" % id)
		b.tooltip_text = "Remove this player from your room"
	into.add_child(row)

func _page_lobby() -> void:
	var mine := Array(IP.get_local_addresses()).filter(func(a): return a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172.") or a.begins_with("100."))
	var note := "Waiting for the host to start."
	if Net.is_host():
		note = "Anyone on your Wi-Fi can see this room." + (" Address: " + ", ".join(PackedStringArray(mine)) if mine else "")
	_heading("LOBBY", note)
	var sides := HBoxContainer.new()
	sides.add_theme_constant_override("separation", 14)
	for team in 2:
		var droids: bool = team == 1 and Net.vs_droids()
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.custom_minimum_size.x = 260
		var title: String = "DROIDS" if droids else ("YOUR TEAM" if Net.vs_droids() else Net.TEAMS[team])
		column.add_child(UI.text(title, 32, Net.COLOURS[team], UI.DISPLAY))
		if droids:
			column.add_child(UI.text("First to %d kills" % Net.BOT_KILLS if Net.mode == "bots" else "Clear them all", 20, UI.MUTED))
		else:
			# Above the names, so a long list never hides it.
			if not Net.vs_droids() and Net.team_of(Net.my_id()) != team:
				_button("Join " + Net.TEAMS[team], func(): Net.join_team(team), "", column)
			var any := false
			for id in Net.players:
				if Net.players[id].team == team:
					_player_row(id, column)
					any = true
			if not any:
				column.add_child(UI.text("Nobody yet", 20, UI.MUTED))
		sides.add_child(column)
	# A full room scrolls, so the buttons under it never leave the screen.
	var scroll := ScrollContainer.new()
	_scroll = scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	sides.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(sides)
	_box.add_child(scroll)
	var fit := func(): scroll.custom_minimum_size.y = minf(280.0, sides.get_combined_minimum_size().y)
	sides.minimum_size_changed.connect(fit)
	fit.call_deferred()
	_gap(12)
	if Net.is_host():
		_choice("Mode", Net.MODES, Net.mode, func(m): Net.set_options(Net.map, m))
		_choice("Map", MAP_NAMES, Net.map, func(m): Net.set_options(m, Net.mode))
		_gap(8)
		var start := _button("Start match", func(): Net.start_match(), "Primary")
		start.disabled = Net.blocker() != ""
		if Net.blocker() != "":
			_note(Net.blocker(), UI.ACCENT)
	else:
		_row("Mode", UI.text(Net.MODES[Net.mode], 22))
		_row("Map", UI.text(MAP_NAMES[Net.map], 22))
	_button("Leave room", func():
		Net.leave()
		show_page("online"), "Quiet")
