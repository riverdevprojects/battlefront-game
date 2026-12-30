extends Node3D

const Level := preload("res://scripts/level.gd")
const Temple := preload("res://scripts/temple.gd")
const Tehran := preload("res://scripts/tehran.gd")
const Nav := preload("res://scripts/nav.gd")
const NavLevels := preload("res://scripts/nav_levels.gd")
const Squad := preload("res://scripts/squad.gd")
const Droid := preload("res://scripts/droid.gd")
const Player := preload("res://scripts/player.gd")
const Hud := preload("res://scripts/hud.gd")

## Which map to load. M cycles them. Start on one with: godot --path . -- --map=tehran
const MAPS := ["temple", "ramen", "tehran"]
static var map := ""

var level
var nav
var squad
var player
var droids: Array = []
var pickups: Array = []
var result := ""
var elapsed := 0.0
var show_help := true
var _nav_dirty := false
var low_graphics := false

## V swaps to a lighter picture for slower computers.
func set_low_graphics(low: bool) -> void:
	low_graphics = low
	var e: Environment = level.environment
	e.ssao_enabled = not low and level.screen_fx
	e.ssil_enabled = not low and level.screen_fx
	e.ssr_enabled = not low and level.screen_fx
	_fit_render_scale()
	for l in get_tree().get_nodes_in_group("shadow_lamps"):
		l.shadow_enabled = not low

## Big Retina screens have far more pixels than the 3D picture needs: cap its height.
func _fit_render_scale() -> void:
	# The temple and ramen bar already run well, so they keep full resolution.
	if map != "tehran":
		get_viewport().scaling_3d_scale = 0.7 if low_graphics else 1.0
		return
	var height := maxf(1.0, get_viewport().get_visible_rect().size.y)
	if get_viewport() is Window:
		height = maxf(1.0, (get_viewport() as Window).size.y)
	get_viewport().scaling_3d_scale = minf(1.0, 1440.0 / height) * (0.7 if low_graphics else 1.0)

func _ready() -> void:
	get_viewport().size_changed.connect(_fit_render_scale)
	_fit_render_scale()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_inputs()
	Fx.world = self
	Fx.mask_until = 0.0
	if map == "":
		map = "temple"
		for arg in OS.get_cmdline_user_args():
			if arg.trim_prefix("--map=") in MAPS:
				map = arg.trim_prefix("--map=")
	level = Temple.new() if map == "temple" else (Tehran.new() if map == "tehran" else Level.new())
	level.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(level)
	level.build()
	if level.floors.is_empty():
		nav = Nav.new()
		nav.size = Vector2i(level.extent / Nav.STEP)
		nav.build(level.walls, level.props)
	else:
		nav = NavLevels.new()
		nav.bake(level, level.walls)
	for w in level.walls:
		w.changed.connect(func(_w): _nav_dirty = true)
	squad = Squad.new()
	squad.nav = nav
	player = Player.new()
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	player.position = level.player_spawn
	add_child(player)
	player.died.connect(func(): result = "YOU WENT DOWN")
	for s in level.droid_spawns:
		var d := Droid.new()
		d.process_mode = Node.PROCESS_MODE_PAUSABLE
		d.nav = nav
		d.squad = squad
		d.player = player
		d.position = s[0]
		d.patrol = s[1]
		d.facing = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
		add_child(d)
		droids.append(d)
		d.destroyed.connect(_on_destroyed)
	squad.droids = droids
	for p in level.pickups + (_scatter_heals() if map == "tehran" else []):
		var node := Node3D.new()
		node.position = p[1]
		var col: Color = {"heal": Color(0.92, 0.94, 0.92), "stim": Color(0.25, 1.0, 0.45), "armor": Color(0.3, 0.65, 1.0), "ammo": Color(1.0, 0.75, 0.2)}[p[0]]
		Fx.box(node, Vector3(0.3, 0.2, 0.22), Vector3.ZERO, Fx.mat(col, 0.4, 0.3, 0.5 if p[0] == "heal" else 1.2))
		if p[0] == "heal":
			# A red cross on the lid and both faces, so a med kit reads at a glance.
			var red := Fx.mat(Color(0.95, 0.08, 0.06), 0.4, 0.1, 1.2)
			for bar in [Vector3(0.16, 0.012, 0.05), Vector3(0.05, 0.012, 0.16)]:
				Fx.box(node, bar, Vector3(0, 0.103, 0), red)
			for side in [-0.113, 0.113]:
				Fx.box(node, Vector3(0.14, 0.045, 0.008), Vector3(0, 0, side), red)
				Fx.box(node, Vector3(0.045, 0.14, 0.008), Vector3(0, 0, side), red)
		add_child(node)
		pickups.append([p[0], node])
	var layer := CanvasLayer.new()
	add_child(layer)
	var hud := Hud.new()
	hud.player = player
	hud.game = self
	layer.add_child(hud)

const HEALS := 12

## Med kits at random spots the player can walk to, on any floor, well apart from each other.
func _scatter_heals() -> Array:
	var out: Array = []
	var home: Vector3 = level.player_spawn
	for attempt in 6000:
		if out.size() >= HEALS:
			break
		var p := Vector3(randf_range(2.0, level.extent.x - 2.0), [0.0, 3.2, 6.4, 9.6].pick_random(), randf_range(2.0, level.extent.y - 2.0))
		var open := p.distance_to(home) > 8.0
		for o in [Vector3.ZERO, Vector3(0.6, 0, 0), Vector3(-0.6, 0, 0), Vector3(0, 0, 0.6), Vector3(0, 0, -0.6)]:
			open = open and nav.walkable(p + o)
		if not open or out.any(func(h): return h[1].distance_to(p) < 10.0):
			continue
		var way: PackedVector3Array = nav.path(p, home)
		if way.is_empty() or way[way.size() - 1].distance_to(home) > 1.0:
			continue
		out.append(["heal", p + Vector3.UP * 0.4])
	return out

func _on_destroyed(_d) -> void:
	if droids_left() == 0 and result == "":
		result = "BUILDING CLEAR"

func droids_left() -> int:
	return droids.filter(func(d): return d.health > 0.0).size()

func alert_level() -> String:
	var out := "UNDETECTED"
	for d in droids:
		if d.health <= 0.0:
			continue
		if d.sees and d.awareness >= 1.0:
			return "SPOTTED"
		if d.state != d.S.PATROL or d.awareness > 0.0:
			out = "SUSPICIOUS"
	return out

func _process(delta: float) -> void:
	# Nothing moves while the briefing is up.
	get_tree().paused = show_help
	if show_help:
		return
	if result == "" and not show_help:
		elapsed += delta
	if _nav_dirty:
		_nav_dirty = false
		nav.refresh()
	for p in pickups.duplicate():
		p[1].rotate_y(delta * 1.5)
		if p[1].global_position.distance_to(player.global_position + Vector3.UP * 0.4) < 0.9 and player.collect(p[0]):
			p[1].queue_free()
			pickups.erase(p)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and (show_help or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		show_help = false
		# The click that starts the game must not also fire the gun.
		player.wait_for_release = true
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		show_help = true
	if event.is_action_pressed("graphics"):
		set_low_graphics(not low_graphics)
	if event.is_action_pressed("swap_map"):
		map = MAPS[(MAPS.find(map) + 1) % MAPS.size()]
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().paused = false
		get_tree().reload_current_scene()
		return
	if event.is_action_pressed("help"):
		show_help = not show_help
	if event.is_action_pressed("restart") and result != "":
		get_tree().reload_current_scene()

func _inputs() -> void:
	var keys := {"forward": [KEY_W], "back": [KEY_S], "left": [KEY_A], "right": [KEY_D], "jump": [KEY_SPACE], "sprint": [KEY_SHIFT], "crouch": [KEY_CTRL, KEY_C],
		"lean_left": [KEY_Q], "lean_right": [KEY_E], "reload": [KEY_R], "grenade": [KEY_G], "charge": [KEY_F],
		"weapon1": [KEY_1], "weapon2": [KEY_2], "weapon3": [KEY_3], "weapon4": [KEY_4], "next_weapon": [KEY_TAB],
		"pause": [KEY_ESCAPE], "help": [KEY_H], "restart": [KEY_ENTER], "graphics": [KEY_V], "swap_map": [KEY_M], "fire": [], "aim": []}
	for action in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for k in keys[action]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(action, e)
	for pair in [["fire", MOUSE_BUTTON_LEFT], ["aim", MOUSE_BUTTON_RIGHT]]:
		if InputMap.action_get_events(pair[0]).is_empty():
			var e := InputEventMouseButton.new()
			e.button_index = pair[1]
			InputMap.action_add_event(pair[0], e)
