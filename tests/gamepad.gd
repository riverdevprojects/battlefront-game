extends SceneTree
## godot --headless --fixed-fps 60 --path . -s tests/gamepad.gd
## Controller support, driven the way a real pad drives it: InputEventJoypadButton / Motion
## events go through Input.parse_input_event, then each check looks at what the game did.
## Also checks that the keyboard and mouse still do what they did. Your settings file is
## put back as it was at the end (a crash part-way can leave a test value in it).

const START := Vector3(17.5, 0.05, 16.3)   # open street on the ramen map, facing -x

var fails := 0
var pad: Node
var settings: Node
var manual := false   # set if Input's events do not reach the scene by themselves in this run

func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1

func frames(n: int) -> void:
	for i in n:
		await physics_frame

## Events are sent right after a physics_frame signal, before the nodes' own physics step, so
## "just pressed" lands in the same step the player reads it (as with a real pad).
func send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	if manual:
		root.push_input(e)

func button(index: int, down: bool, device := 0) -> void:
	var e := InputEventJoypadButton.new()
	e.device = device
	e.button_index = index
	e.pressed = down
	send(e)

func axis(index: int, value: float, device := 0) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = device
	e.axis = index
	e.axis_value = value
	send(e)

## Press and let go a few frames later, as a thumb does.
func tap(index: int, device := 0) -> void:
	button(index, true, device)
	await frames(3)
	button(index, false, device)
	await frames(3)

func key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	send(e)

func click(index: MouseButton, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = index
	e.pressed = down
	send(e)

func let_go() -> void:
	for device in [0, 1]:
		for a in int(JOY_AXIS_SDL_MAX):
			axis(a, 0.0, device)
		for b in int(JOY_BUTTON_SDL_MAX):
			button(b, false, device)

func focused() -> Control:
	return root.gui_get_focus_owner()

func focus_text() -> String:
	var f = focused()
	if f == null:
		return "<none>"
	return f.text if f is Button else "<%s>" % f.get_class()

func speed(p) -> float:
	return Vector2(p.velocity.x, p.velocity.z).length()

## Back on his feet in the open street, no menus, nothing held.
func revive(game, p) -> void:
	let_go()
	game.result = ""
	game._over = 0.0
	if game.pause_menu != null:
		game.close_pause()
	game.show_help = false
	p.alive = true
	p.health = 100.0
	p.view.visible = true
	p.menu_open = false
	p.position = START
	p.velocity = Vector3.ZERO
	p.rotation.y = PI / 2
	p.pitch = 0.0
	p._crouched = false
	p.reloading = 0.0
	p.cooldown = 0.0
	await frames(12)   # unpaused and standing on the street again

func has_pad_event(action: String) -> bool:
	return InputMap.action_get_events(action).any(func(e): return e is InputEventJoypadButton or e is InputEventJoypadMotion)

func has_key(action: String, code: Key) -> bool:
	return InputMap.action_get_events(action).any(func(e): return e is InputEventKey and (e.physical_keycode == code or e.keycode == code))

func _initialize() -> void:
	await process_frame
	pad = root.get_node("Pad")
	settings = root.get_node("Settings")
	var saved: Dictionary = settings.values.duplicate()
	settings.reset(["pad_sensitivity", "pad_ads_sensitivity", "pad_invert_y", "pad_deadzone", "sensitivity", "ads_sensitivity", "invert_y", "fov"])

	# Does Input hand its events on to the scene in this run? (Pad notices any pad button.)
	pad.using_pad = false
	button(JOY_BUTTON_TOUCHPAD, true)
	button(JOY_BUTTON_TOUCHPAD, false)
	if not pad.using_pad:
		await frames(3)
		if pad.using_pad:
			print("INFO  Input delivers events a frame late here; checks may be off by a frame")
		else:
			manual = true
			print("INFO  Input does not pass events to the scene in this run: also pushing them to the root viewport")
			button(JOY_BUTTON_TOUCHPAD, true)
			button(JOY_BUTTON_TOUCHPAD, false)
	check(pad.using_pad, "a pad button marks the controller as in use")

	# --- 1. Menus -----------------------------------------------------------------------
	check(not InputMap.action_get_events("ui_up").any(func(e): return e is InputEventJoypadButton or e is InputEventJoypadMotion) and has_key("ui_up", KEY_UP),
		"ui_up keeps the arrow key; pad steps come from Pad (one per tilt)")
	check(InputMap.action_get_events("ui_accept").any(func(e): return e is InputEventJoypadButton and e.button_index == JOY_BUTTON_A) and has_key("ui_accept", KEY_ENTER),
		"A and Enter both confirm")
	var menu: Control = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	await frames(4)
	check(focus_text() == "Play solo", "main menu opens with Play solo highlighted (%s)" % focus_text())
	button(JOY_BUTTON_DPAD_DOWN, true)
	await frames(2)
	check(focus_text() == "Multiplayer", "d-pad down moves the highlight (%s)" % focus_text())
	await frames(10)
	check(focus_text() == "Multiplayer", "a short hold is still one step (%s)" % focus_text())
	button(JOY_BUTTON_DPAD_DOWN, false)
	await frames(2)
	# A real stick sends many events on the way over; that is still one step.
	for v in [0.3, 0.5, 0.7, 0.9, 1.0, 0.95, 1.0]:
		axis(JOY_AXIS_LEFT_Y, v)
		await frames(1)
	check(focus_text() == "Settings", "one tilt of the left stick is one step (%s)" % focus_text())
	axis(JOY_AXIS_LEFT_Y, 0.0)
	await frames(2)
	axis(JOY_AXIS_LEFT_Y, 1.0)
	await frames(60)
	axis(JOY_AXIS_LEFT_Y, 0.0)
	check(focus_text() == "Quit", "holding the stick repeats down to the last button (%s)" % focus_text())
	axis(JOY_AXIS_LEFT_Y, -0.3)   # a worn stick resting off-centre
	await frames(30)
	axis(JOY_AXIS_LEFT_Y, 0.0)
	check(focus_text() == "Quit", "a slight tilt does not move the highlight")
	await tap(JOY_BUTTON_DPAD_UP)
	await tap(JOY_BUTTON_DPAD_UP)
	check(focus_text() == "Settings", "d-pad up goes back (%s)" % focus_text())
	await tap(JOY_BUTTON_A)
	await frames(2)
	check(menu.page == "settings", "A opens Settings (%s)" % menu.page)
	check(focus_text() == "Back", "Settings opens on Back (%s)" % focus_text())
	var fov_slider: HSlider = menu._box.find_children("*", "HSlider", true, false)[0]
	var fov0: float = fov_slider.value
	fov_slider.grab_focus()
	await frames(1)
	await tap(JOY_BUTTON_DPAD_RIGHT)
	check(is_equal_approx(fov_slider.value, fov0 + 1.0) and is_equal_approx(settings.get_value("fov"), fov0 + 1.0), "d-pad right steps a slider and saves it (%.0f -> %.0f)" % [fov0, fov_slider.value])
	button(JOY_BUTTON_DPAD_LEFT, true)
	await frames(50)
	button(JOY_BUTTON_DPAD_LEFT, false)
	await frames(2)
	check(fov_slider.value < fov0 - 4.0, "holding the d-pad keeps stepping (%.0f)" % fov_slider.value)
	fov_slider.value = fov0
	await tap(JOY_BUTTON_B)
	await frames(2)
	check(menu.page == "main", "B goes back to the main menu (%s)" % menu.page)
	menu.show_page("sensitivity")
	await frames(2)
	check(menu._box.find_children("*", "HSlider", true, false).size() == 5, "Sensitivity has the controller sliders")
	var invert: Array = menu._box.find_children("*", "Button", true, false).filter(func(b): return b.get_meta("key", "") == "pad_invert_y")
	check(invert.size() == 1, "Sensitivity has a controller invert switch")
	if invert.size() == 1:
		invert[0].grab_focus()
		await frames(1)
		await tap(JOY_BUTTON_A)
		check(settings.get_value("pad_invert_y") == true and settings.get_value("invert_y") == false, "A flips controller invert, not the mouse's")
		await tap(JOY_BUTTON_A)
		check(settings.get_value("pad_invert_y") == false, "and back")
	root.gui_release_focus()
	await tap(JOY_BUTTON_DPAD_DOWN)
	check(focus_text() == "Back", "with nothing highlighted, the d-pad brings the highlight back (%s)" % focus_text())
	root.gui_release_focus()
	await tap(JOY_BUTTON_A)
	check(menu.page == "sensitivity" and focus_text() == "Back", "a blind A only brings the highlight back, it presses nothing")
	var file := ConfigFile.new()
	check(file.load("user://settings.cfg") == OK and file.has_section_key("settings", "pad_sensitivity") and file.has_section_key("settings", "pad_deadzone"),
		"controller settings are saved with the others")
	await tap(JOY_BUTTON_B)
	menu.queue_free()
	await frames(3)

	# --- 2. Bindings ----------------------------------------------------------------------
	load("res://scripts/main.gd").map = "ramen"
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await frames(3)
	var p = game.player
	for d in game.droids:
		d.set_physics_process(false)
		d.collision_layer = 0
	var gameplay := ["forward", "back", "left", "right", "look_left", "look_right", "look_up", "look_down", "fire", "aim", "jump", "crouch",
		"sprint_pad", "lean_left", "lean_right", "reload", "grenade", "charge", "next_weapon", "sidearm_pad", "pause", "help"]
	var missing := gameplay.filter(func(a): return not InputMap.has_action(a) or not has_pad_event(a))
	check(missing.is_empty(), "every play action has a controller binding (missing: %s)" % [missing])
	var keys := {"forward": KEY_W, "back": KEY_S, "left": KEY_A, "right": KEY_D, "jump": KEY_SPACE, "sprint": KEY_SHIFT, "crouch": KEY_CTRL,
		"lean_left": KEY_Q, "lean_right": KEY_E, "reload": KEY_R, "grenade": KEY_G, "charge": KEY_F, "weapon1": KEY_1, "weapon4": KEY_4,
		"next_weapon": KEY_TAB, "pause": KEY_ESCAPE, "help": KEY_H, "restart": KEY_ENTER, "graphics": KEY_V, "swap_map": KEY_M}
	var lost_keys := keys.keys().filter(func(a): return not has_key(a, keys[a]))
	check(lost_keys.is_empty() and has_key("crouch", KEY_C), "every key binding is still there (lost: %s)" % [lost_keys])
	var mouse_ok: bool = InputMap.action_get_events("fire").any(func(e): return e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) \
		and InputMap.action_get_events("aim").any(func(e): return e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_RIGHT)
	check(mouse_ok, "left and right click still fire and aim")
	check(InputMap.action_get_events("fire").filter(func(e): return e is InputEventMouseButton).size() == 1, "the mouse button is bound once")

	# --- 3. Briefing ----------------------------------------------------------------------
	check(paused and game.show_help, "set-up: the briefing is up and the game paused")
	check(pad.prefer_pad(), "the briefing shows the controller layout after pad use")
	p.position = START
	p.rotation.y = PI / 2
	await tap(JOY_BUTTON_A)
	check(not game.show_help, "A starts from the briefing")
	await frames(3)
	check(not paused, "and the game runs")
	check(p.velocity.y <= 0.01, "that A did not also jump (%.2f up)" % p.velocity.y)

	# --- 4. Moving ------------------------------------------------------------------------
	await revive(game, p)
	var fwd: Vector3 = -p.global_transform.basis.z
	axis(JOY_AXIS_LEFT_Y, -1.0)
	await frames(20)
	var full := speed(p)
	check(p.velocity.dot(fwd) > 3.3 and full < 3.9, "left stick forward walks forward (%.2f m/s)" % full)
	await revive(game, p)
	axis(JOY_AXIS_LEFT_Y, -0.5)
	await frames(20)
	var half := speed(p)
	check(half > 0.8 and half < full * 0.75, "half a stick walks slower: analog (%.2f m/s)" % half)
	await revive(game, p)
	axis(JOY_AXIS_LEFT_Y, -0.1)
	axis(JOY_AXIS_LEFT_X, 0.08)
	await frames(20)
	check(speed(p) < 0.05, "a drifting left stick does not walk (%.3f m/s)" % speed(p))
	await revive(game, p)
	axis(JOY_AXIS_LEFT_X, 1.0)
	await frames(20)
	check(p.velocity.dot(p.global_transform.basis.x) > 3.3, "left stick right strafes right")
	await revive(game, p)
	axis(JOY_AXIS_LEFT_Y, -1.0)
	await frames(8)
	await tap(JOY_BUTTON_LEFT_STICK)
	await frames(10)
	check(speed(p) > 5.0, "L3 sprints (%.2f m/s)" % speed(p))
	axis(JOY_AXIS_LEFT_Y, 0.0)
	await frames(6)
	axis(JOY_AXIS_LEFT_Y, -1.0)
	await frames(15)
	check(speed(p) < 3.9, "the sprint ends when the stick lets go (%.2f m/s)" % speed(p))
	await revive(game, p)
	var y0: float = p.position.y
	button(JOY_BUTTON_A, true)
	await frames(6)
	check(p.position.y > y0 + 0.08, "A jumps (%.2f m up)" % (p.position.y - y0))
	button(JOY_BUTTON_A, false)
	await frames(60)
	await tap(JOY_BUTTON_B)
	await frames(40)
	check(p.crouch > 0.95, "B crouches (%.2f)" % p.crouch)
	await tap(JOY_BUTTON_B)
	await frames(40)
	check(p.crouch < 0.05, "B again stands (%.2f)" % p.crouch)
	button(JOY_BUTTON_DPAD_RIGHT, true)
	await frames(15)
	check(Input.get_axis("lean_left", "lean_right") == 1.0 and p.lean > 0.0, "d-pad right leans right (%.2f)" % p.lean)
	button(JOY_BUTTON_DPAD_RIGHT, false)
	button(JOY_BUTTON_DPAD_LEFT, true)
	await frames(30)
	check(p.lean < 0.0, "d-pad left leans left (%.2f)" % p.lean)
	button(JOY_BUTTON_DPAD_LEFT, false)

	# --- 5. Looking -----------------------------------------------------------------------
	await revive(game, p)
	var yaw0: float = p.rotation.y
	axis(JOY_AXIS_RIGHT_X, 0.09)
	axis(JOY_AXIS_RIGHT_Y, -0.09)
	await frames(30)
	check(is_equal_approx(p.rotation.y, yaw0) and is_equal_approx(p.pitch, 0.0), "a drifting right stick does not move the camera")
	axis(JOY_AXIS_RIGHT_Y, 0.0)
	axis(JOY_AXIS_RIGHT_X, 1.0)
	await frames(30)
	axis(JOY_AXIS_RIGHT_X, 0.0)
	var turned: float = yaw0 - p.rotation.y
	check(turned > 1.6 and turned < 2.6, "right stick right turns right at about 4.2 rad/s (%.2f rad in 0.5 s)" % turned)
	await frames(2)
	var pitch0: float = p.pitch
	axis(JOY_AXIS_RIGHT_Y, -1.0)
	await frames(10)
	axis(JOY_AXIS_RIGHT_Y, 0.0)
	check(p.pitch > pitch0 + 0.3, "right stick up looks up (%.2f)" % (p.pitch - pitch0))
	settings.set_value("pad_invert_y", true)
	pitch0 = p.pitch
	axis(JOY_AXIS_RIGHT_Y, -1.0)
	await frames(10)
	axis(JOY_AXIS_RIGHT_Y, 0.0)
	check(p.pitch < pitch0 - 0.3, "with controller invert on, stick up looks down")
	pitch0 = p.pitch
	p.look(Vector2(0, 10))
	check(is_equal_approx(p.pitch, pitch0 - 10 * 0.0022), "the mouse ignores the controller's invert setting")
	settings.set_value("pad_invert_y", false)
	await frames(2)
	# Pure checks on the look function, with the sticks at rest.
	var turn := func(stick: Vector2, steps: int, dt: float) -> float:
		var before: float = p.rotation.y
		for i in steps:
			p.pad_look(stick, dt)
		var out: float = before - p.rotation.y
		p.rotation.y = before
		return out
	var at30: float = turn.call(Vector2(0.7, 0), 1, 1.0 / 30.0)
	var at120: float = turn.call(Vector2(0.7, 0), 4, 1.0 / 120.0)
	var at144: float = turn.call(Vector2(0.7, 0), 144, 1.0 / 144.0)
	var at24: float = turn.call(Vector2(0.7, 0), 24, 1.0 / 24.0)
	check(absf(at30 - at120) < 1e-5 and absf(at144 - at24) < 1e-4, "the same tilt turns as far at 24, 30, 120 or 144 fps (%.4f / %.4f, %.3f / %.3f)" % [at30, at120, at144, at24])
	var full_turn: float = turn.call(Vector2(1, 0), 1, 0.1)
	var half_turn: float = turn.call(Vector2(0.5, 0), 1, 0.1)
	check(half_turn > 0.0 and half_turn < full_turn * 0.4, "response curve: half tilt turns well under half as fast (%.3f vs %.3f)" % [half_turn, full_turn])
	check(turn.call(Vector2(0.1, 0.1), 1, 0.1) == 0.0 and turn.call(Vector2(0.14, 0.0), 1, 0.1) == 0.0, "the deadzone is round: 0.14 along or across does nothing")
	check(turn.call(Vector2(0.15, 0.1), 1, 0.1) > 0.0, "just past the deadzone it moves")
	settings.set_value("pad_deadzone", 0.3)
	check(turn.call(Vector2(0.25, 0), 1, 0.1) == 0.0, "the dead zone setting is used")
	settings.set_value("pad_deadzone", 0.15)
	settings.set_value("pad_sensitivity", 2.0)
	check(absf(turn.call(Vector2(1, 0), 1, 0.1) - full_turn * 2.0) < 1e-4, "controller look speed scales the turn")
	settings.set_value("pad_sensitivity", 1.0)
	axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	await frames(25)
	check(p.ads > 0.95, "LT aims (%.2f)" % p.ads)
	var aimed: float = turn.call(Vector2(1, 0), 1, 0.1)
	check(aimed < full_turn * 0.8, "aiming turns slower, as the mouse does (%.3f vs %.3f)" % [aimed, full_turn])
	axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	await frames(25)

	# --- 6. Weapons -----------------------------------------------------------------------
	await revive(game, p)
	p.switch_to(0)
	p.ammo[0] = 30
	await frames(25)
	check(not p.blocked, "set-up: nothing in front of the gun")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.15)
	await frames(20)
	check(p.ammo[0] == 30, "a light touch on RT does not fire")
	axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await frames(20)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await frames(2)
	check(p.ammo[0] <= 27, "RT fires the carbine (%d shots)" % (30 - p.ammo[0]))
	await tap(JOY_BUTTON_X)
	check(p.reloading > 0.0, "X reloads")
	await frames(130)
	check(p.ammo[0] == 30, "and the magazine fills")
	await tap(JOY_BUTTON_Y)
	check(p.weapon == 1, "Y takes the next weapon (%d)" % p.weapon)
	await tap(JOY_BUTTON_DPAD_UP)
	check(p.weapon == 3, "d-pad up draws the sidearm (%d)" % p.weapon)
	await tap(JOY_BUTTON_DPAD_UP)
	check(p.weapon == 1, "d-pad up again goes back to the long gun (%d)" % p.weapon)
	await tap(JOY_BUTTON_Y)
	await tap(JOY_BUTTON_Y)
	await tap(JOY_BUTTON_Y)
	check(p.weapon == 0, "Y cycles round all four (%d)" % p.weapon)
	var g0: int = p.grenades
	await tap(JOY_BUTTON_RIGHT_SHOULDER)
	check(p.grenades == g0 - 1, "RB throws a grenade")
	await frames(150)
	await revive(game, p)
	p.position = Vector3(2.7, 0.05, 6.8)
	p.rotation.y = PI
	p.charges = 3
	await frames(20)
	await tap(JOY_BUTTON_LEFT_SHOULDER)
	check(p.planted.size() == 1, "LB sticks a breach charge")
	await tap(JOY_BUTTON_LEFT_SHOULDER)
	check(p.planted.is_empty() and p.charges == 2, "LB again blows it")
	await frames(10)

	# --- 7. Help card, pause menu ------------------------------------------------------------
	await revive(game, p)
	await tap(JOY_BUTTON_BACK)
	check(game.show_help, "Back shows the help card")
	await frames(2)
	check(paused, "which pauses a solo game")
	await tap(JOY_BUTTON_START)
	check(not game.show_help, "any button puts it away")
	await frames(3)
	await tap(JOY_BUTTON_START)
	await frames(2)
	check(game.pause_menu != null and paused, "Start opens the menu and pauses")
	check(focus_text() == "Resume", "with Resume highlighted (%s)" % focus_text())
	var pm = game.pause_menu.get_child(0) if game.pause_menu != null else null
	check(pm != null and pm._box.find_children("*", "Button", true, false).any(func(b): return b.text.begins_with("Next map")), "the solo menu offers the next map (M on keys)")
	await tap(JOY_BUTTON_DPAD_DOWN)
	check(focus_text() == "Settings", "d-pad works in the pause menu (%s)" % focus_text())
	await tap(JOY_BUTTON_A)
	check(pm != null and pm.page == "settings", "A opens its Settings")
	await tap(JOY_BUTTON_B)
	check(pm != null and pm.page == "main", "B steps back a page")
	button(JOY_BUTTON_B, true)   # held through the resume
	await frames(3)
	check(game.pause_menu == null, "B again resumes")
	await frames(20)
	check(not paused and p.crouch < 0.05, "and that B does not also crouch (%.2f)" % p.crouch)
	button(JOY_BUTTON_B, false)
	await frames(2)
	await tap(JOY_BUTTON_START)
	check(game.pause_menu != null, "Start opens the menu")
	await tap(JOY_BUTTON_START)
	check(game.pause_menu == null, "and Start closes it")

	# --- 8. The online menu does not pause: the pad's soldier stands still under it ------------
	await revive(game, p)
	p.menu_open = true
	axis(JOY_AXIS_LEFT_Y, -1.0)
	axis(JOY_AXIS_RIGHT_X, 1.0)
	var yaw1: float = p.rotation.y
	await frames(15)
	check(speed(p) < 0.05 and is_equal_approx(p.rotation.y, yaw1), "with the menu open, the pad's stick moves the menu, not the soldier")
	let_go()
	key(KEY_W, true)
	await frames(15)
	check(speed(p) > 3.0, "keys still walk under the online menu, as before")
	key(KEY_W, false)
	p.menu_open = false

	# --- 9. Plugging in and out, two pads ----------------------------------------------------
	await revive(game, p)
	axis(JOY_AXIS_LEFT_Y, -1.0)
	axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await frames(5)
	check(Input.is_action_pressed("fire") and Input.get_vector("left", "right", "forward", "back").length() > 0.5, "set-up: stick and trigger held")
	pad._on_joy_changed(0, false)   # what Godot calls when the pad is pulled out
	await frames(3)
	check(not Input.is_action_pressed("fire") and Input.get_vector("left", "right", "forward", "back") == Vector2.ZERO, "pulling the pad out lets go of everything")
	check(game.pause_menu != null, "and the menu comes up so the fight waits")
	await revive(game, p)
	axis(JOY_AXIS_LEFT_Y, -1.0, 1)
	await frames(20)
	check(speed(p) > 3.3, "a second pad drives too (%.2f m/s)" % speed(p))
	axis(JOY_AXIS_LEFT_Y, 0.0, 1)
	axis(JOY_AXIS_TRIGGER_RIGHT, 1.0, 1)
	axis(JOY_AXIS_TRIGGER_RIGHT, 1.0, 0)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.0, 1)
	await frames(1)
	check(Input.is_action_pressed("fire"), "two pads do not fight: pad 0 still holds RT after pad 1 lets go")
	pad._on_joy_changed(1, false)
	await frames(3)
	check(Input.is_action_pressed("fire") and game.pause_menu == null, "pulling out the other pad leaves this one alone")
	let_go()
	await frames(2)
	check(not Input.is_action_pressed("fire"), "set-up: trigger released")

	# --- 10. Keyboard and mouse, as before ---------------------------------------------------
	await revive(game, p)
	key(KEY_W, true)
	await frames(20)
	check(absf(speed(p) - 3.6) < 0.15, "W walks at the usual 3.6 m/s (%.2f)" % speed(p))
	check(not pad.using_pad and pad.key("R", "x") == "R", "and the prompts go back to keys")
	key(KEY_W, false)
	await frames(20)
	check(speed(p) < 0.05, "letting go stops")
	await revive(game, p)
	key(KEY_W, true)
	key(KEY_D, true)
	await frames(20)
	check(absf(speed(p) - 3.6) < 0.15, "W+D diagonal is still 3.6 m/s, not faster (%.2f)" % speed(p))
	key(KEY_D, false)
	key(KEY_W, false)
	await revive(game, p)
	key(KEY_W, true)
	key(KEY_SHIFT, true)
	await frames(20)
	check(speed(p) > 5.3, "Shift sprints (%.2f)" % speed(p))
	key(KEY_SHIFT, false)
	key(KEY_W, false)
	await frames(10)
	var yaw2: float = p.rotation.y
	p.look(Vector2(100, 0))
	check(is_equal_approx(p.rotation.y, yaw2 - 100 * 0.0022), "the mouse turns as before (0.0022 rad a pixel)")
	click(MOUSE_BUTTON_LEFT, true)
	await frames(1)
	check(Input.is_action_pressed("fire"), "left click presses fire")
	click(MOUSE_BUTTON_LEFT, false)
	click(MOUSE_BUTTON_RIGHT, true)
	await frames(1)
	check(Input.is_action_pressed("aim") and not Input.is_action_pressed("fire"), "right click aims")
	click(MOUSE_BUTTON_RIGHT, false)
	await revive(game, p)
	p.ammo[0] = 10
	key(KEY_R, true)
	await frames(2)
	key(KEY_R, false)
	check(p.reloading > 0.0, "R reloads")
	p.reloading = 0.0
	key(KEY_2, true)
	await frames(2)
	key(KEY_2, false)
	check(p.weapon == 1, "2 takes the heavy rifle")
	p.switch_to(0)
	key(KEY_ESCAPE, true)
	await frames(2)
	key(KEY_ESCAPE, false)
	await frames(2)
	check(game.pause_menu != null, "Esc opens the menu")
	key(KEY_ESCAPE, true)
	await frames(2)
	key(KEY_ESCAPE, false)
	check(game.pause_menu == null, "Esc closes it straight away, as before")
	key(KEY_ESCAPE, true)
	await frames(2)
	key(KEY_ESCAPE, false)
	await frames(3)
	key(KEY_ENTER, true)
	await frames(2)
	key(KEY_ENTER, false)
	check(game.pause_menu == null, "Enter presses Resume")

	game.queue_free()
	await frames(3)
	settings.values = saved
	settings.apply()
	settings.save()
	print("FAILURES: %d" % fails)
	quit(1 if fails else 0)
