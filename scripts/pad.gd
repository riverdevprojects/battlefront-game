extends Node
## Autoload: game controllers. Their buttons, how the look stick feels, moving round the menus
## with the d-pad or left stick, plugging in and out, and whether a pad is what's in use.
## Uses Godot's standard layout (JoyButton / JoyAxis), so Xbox, PlayStation and Switch Pro pads
## all work. Names below are Xbox positions: A is the bottom face button on every pad.

signal lost   # the controller in use was unplugged

const LOOK_TURN := 4.2     # radians a second at full tilt, sensitivity 1 (about 240 degrees)
const LOOK_PITCH := 0.75   # up and down a little slower than turning
const LOOK_CURVE := 1.8    # small tilts aim finely, the rim turns fast
const LOOK_RIM := 0.96     # worn sticks rarely reach 1.0: past this counts as full tilt
const TRIGGER_PULL := 0.25 # how far a trigger goes in before it fires or aims
const NAV_ON := 0.55       # menus: stick tilt that counts as a press
const NAV_OFF := 0.35      # ...and where it lets go
const NAV_DELAY := 0.38    # held: first repeat after this long
const NAV_REPEAT := 0.085  # ...then this often (sliders step while held)

## Gameplay actions on buttons. Device -1: any controller.
const BUTTONS := {
	"jump": [JOY_BUTTON_A], "crouch": [JOY_BUTTON_B], "reload": [JOY_BUTTON_X], "next_weapon": [JOY_BUTTON_Y],
	"charge": [JOY_BUTTON_LEFT_SHOULDER], "grenade": [JOY_BUTTON_RIGHT_SHOULDER],
	"sprint_pad": [JOY_BUTTON_LEFT_STICK], "sidearm_pad": [JOY_BUTTON_DPAD_UP],
	"lean_left": [JOY_BUTTON_DPAD_LEFT], "lean_right": [JOY_BUTTON_DPAD_RIGHT],
	"pause": [JOY_BUTTON_START], "help": [JOY_BUTTON_BACK],
}
## Gameplay actions on sticks and triggers: [axis, direction].
const AXES := {
	"left": [JOY_AXIS_LEFT_X, -1.0], "right": [JOY_AXIS_LEFT_X, 1.0],
	"forward": [JOY_AXIS_LEFT_Y, -1.0], "back": [JOY_AXIS_LEFT_Y, 1.0],
	"look_left": [JOY_AXIS_RIGHT_X, -1.0], "look_right": [JOY_AXIS_RIGHT_X, 1.0],
	"look_up": [JOY_AXIS_RIGHT_Y, -1.0], "look_down": [JOY_AXIS_RIGHT_Y, 1.0],
	"aim": [JOY_AXIS_TRIGGER_LEFT, 1.0], "fire": [JOY_AXIS_TRIGGER_RIGHT, 1.0],
}
## Menu movement, read here and turned into ui_up/down/left/right one step at a time.
const NAV := {
	"up": [JOY_BUTTON_DPAD_UP, JOY_AXIS_LEFT_Y, -1.0], "down": [JOY_BUTTON_DPAD_DOWN, JOY_AXIS_LEFT_Y, 1.0],
	"left": [JOY_BUTTON_DPAD_LEFT, JOY_AXIS_LEFT_X, -1.0], "right": [JOY_BUTTON_DPAD_RIGHT, JOY_AXIS_LEFT_X, 1.0],
}

const XBOX := {"a": "A", "b": "B", "x": "X", "y": "Y", "lb": "LB", "rb": "RB", "lt": "LT", "rt": "RT",
	"ls": "Left stick", "rs": "Right stick", "l3": "L3", "back": "Back", "start": "Start",
	"dpad_up": "D-pad up", "dpad_lr": "D-pad left / right"}
const PLAYSTATION := {"a": "Cross", "b": "Circle", "x": "Square", "y": "Triangle", "lb": "L1", "rb": "R1", "lt": "L2", "rt": "R2",
	"ls": "Left stick", "rs": "Right stick", "l3": "L3", "back": "Share", "start": "Options",
	"dpad_up": "D-pad up", "dpad_lr": "D-pad left / right"}

var using_pad := false   # the last thing touched was a controller
var device := 0          # ...and which one
var _keys_seen := false  # keyboard or mouse touched since launch
var _releasing := false
var _nav_dir := ""
var _nav_wait := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_menu_bindings()
	Input.joy_connection_changed.connect(_on_joy_changed)

## Godot's own ui_* pad bindings fire once per stick event, so a held stick skips several
## buttons. Those come out; _process steps the focus instead. A and B keep confirm and back.
func _menu_bindings() -> void:
	for dir in NAV:
		var ui: String = "ui_" + dir
		if InputMap.has_action(ui):
			for e in InputMap.action_get_events(ui):
				if e is InputEventJoypadButton or e is InputEventJoypadMotion:
					InputMap.action_erase_event(ui, e)
		var nav: String = "pad_nav_" + dir
		_need(nav, 0.2)
		_add(nav, _button(NAV[dir][0]))
		_add(nav, _motion(NAV[dir][1], NAV[dir][2]))
	_need("ui_accept")
	_add("ui_accept", _button(JOY_BUTTON_A))
	_need("ui_cancel")
	_add("ui_cancel", _button(JOY_BUTTON_B))

## The controller half of every gameplay action. main.gd adds the keys and mouse first.
func bind_game() -> void:
	for action in BUTTONS:
		_need(action)
		for b in BUTTONS[action]:
			_add(action, _button(b))
	for action in AXES:
		_need(action)
		_add(action, _motion(AXES[action][0], AXES[action][1]))
	for action in ["fire", "aim"]:
		InputMap.action_set_deadzone(action, TRIGGER_PULL)

static func _need(action: String, deadzone := 0.2) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, deadzone)

static func _add(action: String, e: InputEvent) -> void:
	if not InputMap.action_has_event(action, e):
		InputMap.action_add_event(action, e)

static func _button(index: int) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.device = -1
	e.button_index = index
	return e

static func _motion(axis: int, direction: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.device = -1
	e.axis = axis
	e.axis_value = direction
	return e

# --- which device ------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if _releasing:
		return
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.4):
		using_pad = true
		device = event.device
	elif event is InputEventKey or event is InputEventMouseButton or (event is InputEventMouseMotion and event.relative.length() > 3.0):
		using_pad = false
		_keys_seen = true

## Show controller prompts: a pad is in use, or one is plugged in and nothing else touched yet.
func prefer_pad() -> bool:
	return using_pad or (not _keys_seen and not Input.get_connected_joypads().is_empty())

## The button's name on the pad in hand (PlayStation names on a PlayStation pad).
func label(key: String) -> String:
	var n := Input.get_joy_name(device).to_lower()
	var sony := ["playstation", "dualsense", "dualshock", "ps3", "ps4", "ps5", "sony"].any(func(s): return s in n)
	var names: Dictionary = PLAYSTATION if sony else XBOX
	if sony and key == "back" and ("dualsense" in n or "ps5" in n):
		return "Create"
	return names.get(key, key)

## A prompt: the key's name for keyboard players, the button's for pad players.
func key(keyboard: String, pad_key: String) -> String:
	return label(pad_key) if prefer_pad() else keyboard

## A controller button that should do what a click does (start from the briefing, take the mouse).
static func is_press(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return event.pressed
	return event is InputEventJoypadMotion and event.axis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT] and event.axis_value > 0.5

# --- the look stick ----------------------------------------------------------------------

func deadzone() -> float:
	return clampf(float(Settings.get_value("pad_deadzone")), 0.02, 0.6)

## Radial deadzone (a drifting stick stays still), then the response curve. Length 0..1.
func shape(stick: Vector2) -> Vector2:
	var r := stick.length()
	var dead := deadzone()
	if r <= dead:
		return Vector2.ZERO
	var t := clampf((r - dead) / maxf(0.01, LOOK_RIM - dead), 0.0, 1.0)
	return stick / r * pow(t, LOOK_CURVE)

# --- menus -------------------------------------------------------------------------------

func _process(delta: float) -> void:
	var menu := get_tree().get_first_node_in_group("pad_menu")
	if menu == null:
		_nav_dir = ""
		return
	var v := Input.get_vector("pad_nav_left", "pad_nav_right", "pad_nav_up", "pad_nav_down", 0.0)
	var dir := ""
	if v.length() > (NAV_OFF if _nav_dir != "" else NAV_ON):
		if absf(v.x) > absf(v.y):
			dir = "right" if v.x > 0.0 else "left"
		else:
			dir = "down" if v.y > 0.0 else "up"
	if dir == "":
		_nav_dir = ""
	elif dir != _nav_dir:
		_nav_dir = dir
		_nav_wait = NAV_DELAY
		_step(menu, dir)
	else:
		_nav_wait -= delta
		if _nav_wait <= 0.0:
			_nav_wait += NAV_REPEAT
			_step(menu, dir)

func _step(menu: Node, dir: String) -> void:
	# With nothing highlighted, the first press only brings the highlight back.
	if menu.has_method("rescue_focus") and menu.rescue_focus():
		return
	# Straight to the window, as the arrow key would arrive: focus moves, a slider steps, an
	# open dropdown list moves its highlight.
	for pressed in [true, false]:
		var e := InputEventAction.new()
		e.action = "ui_" + dir
		e.pressed = pressed
		e.strength = 1.0 if pressed else 0.0
		get_viewport().push_input(e)

# --- plugging in and out -----------------------------------------------------------------

func _on_joy_changed(index: int, connected: bool) -> void:
	if not connected:
		_forget.call_deferred(index)   # may arrive from the driver's thread

## An unplugged pad lets go of everything it held, so nothing stays pressed.
func _forget(index: int) -> void:
	_releasing = true
	for b in int(JOY_BUTTON_SDL_MAX):
		var e := InputEventJoypadButton.new()
		e.device = index
		e.button_index = b
		e.pressed = false
		Input.parse_input_event(e)
	for a in int(JOY_AXIS_SDL_MAX):
		var m := InputEventJoypadMotion.new()
		m.device = index
		m.axis = a
		m.axis_value = 0.0
		Input.parse_input_event(m)
	Input.flush_buffered_events()
	_releasing = false
	_nav_dir = ""
	if using_pad and index == device:
		using_pad = false
		lost.emit()
