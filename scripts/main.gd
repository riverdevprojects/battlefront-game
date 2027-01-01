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
const Menu := preload("res://scripts/menu.gd")
const Avatar := preload("res://scripts/avatar.gd")
const Puppet := preload("res://scripts/puppet.gd")
const Grenade := preload("res://scripts/grenade.gd")
const Screens := preload("res://scripts/screens.gd")
const BOTS := 8
# Tehran's hand-placed posts: a rooftop and nearby street, or two outdoor ground posts.
# The first four pairs are spread out for the eight-slot Team vs Bots roster.
const TEHRAN_PAIRS := [
	[9, 22, Droid.Role.SNIPER, Droid.Role.LIGHT],
	[18, 23, Droid.Role.HEAVY, Droid.Role.BOMBER],
	[14, 19, Droid.Role.SNIPER, Droid.Role.LIGHT],
	[29, 31, Droid.Role.HEAVY, Droid.Role.BOMBER],
	[3, 17, Droid.Role.SNIPER, Droid.Role.LIGHT],
	[34, 24, Droid.Role.HEAVY, Droid.Role.BOMBER],
	[33, 16, Droid.Role.HEAVY, Droid.Role.BOMBER],
	[35, 21, Droid.Role.SNIPER, Droid.Role.LIGHT],
]
const TITLES := {"temple": "FLOODED TEMPLE", "ramen": "NIGHT SHIFT", "tehran": "TEHRAN ROOFTOPS"}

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
var online := false
var avatars := {}   # peer id -> other player's body
var last_attacker := 0
var pause_menu: CanvasLayer
var _walls: Array = []
var _over := 0.0
var _safe := Vector3.ZERO   # last solid footing inside the map
var _spawns: Array = [[], []]

## V swaps to a lighter picture for slower computers.
func set_low_graphics(low: bool) -> void:
	low_graphics = low
	var e: Environment = level.environment
	e.ssao_enabled = not low and level.screen_fx
	e.ssil_enabled = not low and level.screen_fx
	e.ssr_enabled = not low and level.screen_fx
	_fit_render_scale()
	# Smoothing edges as a last pass costs far less than 2x multisampling, and a smaller
	# sun shadow map is a large saving on a laptop's graphics chip.
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED if low else Viewport.MSAA_2X
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if low else Viewport.SCREEN_SPACE_AA_DISABLED
	RenderingServer.directional_shadow_atlas_set_size(2048 if low else 4096, true)
	for sun in level.find_children("*", "DirectionalLight3D", true, false):
		if not sun.has_meta("reach"):
			sun.set_meta("reach", sun.directional_shadow_max_distance)
		sun.directional_shadow_max_distance = float(sun.get_meta("reach")) * (0.72 if low else 1.0)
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
	Pad.lost.connect(_on_pad_lost)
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
	_fence()
	squad = Squad.new()
	squad.nav = nav
	squad.specialists = map == "tehran"
	player = Player.new()
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	player.position = level.player_spawn
	add_child(player)
	player.died.connect(func():
		if online:
			Net.i_died(last_attacker)
		else:
			result = "YOU WENT DOWN")
	online = Net.in_match
	_walls = level.walls.duplicate()
	for i in _walls.size():
		_walls[i].set_meta("net_id", i)
	var coop: bool = online and Net.vs_droids()
	var mirrored: bool = coop and not Net.is_host()
	var posts := _droid_posts(online and Net.mode == "bots") if not online or coop else []
	for post in posts:
		var d = Puppet.new() if mirrored else Droid.new()
		if mirrored:
			d.index = droids.size()
		_setup_droid(d, post)
		add_child(d)
		droids.append(d)
		d.destroyed.connect(_on_destroyed)
		if online and Net.mode == "bots" and Net.is_host():
			d.destroyed.connect(func(_d): Net.bot_down(droids.find(_d)))
	squad.droids = droids
	if coop and Net.is_host():
		squad.targets = [player]
	if online:
		seed(Net.match_seed)   # everyone gets the med kits in the same places
	var index := -1
	for p in level.pickups + (_scatter_heals() if map == "tehran" else []):
		index += 1
		if online and index in Net.taken:
			continue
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
		pickups.append([p[0], node, index])
	var layer := CanvasLayer.new()
	add_child(layer)
	var hud := Hud.new()
	hud.player = player
	hud.game = self
	layer.add_child(hud)
	set_low_graphics(Settings.get_value("lighter"))
	if online:
		_go_online()
	if DisplayServer.get_name() != "headless":
		_warm_up()

func _go_online() -> void:
	randomize()
	Net.game = self
	show_help = false
	_spawns = _team_spawns()
	for op in Net.wall_log:
		apply_wall(op)
	if Net.players[Net.my_id()].alive:
		respawn()
	else:
		player.alive = false
		player.view.visible = false
		Net.say("You join at the next round")
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## The graphics card prepares each new effect the first time it draws it, which shows as a
## hitch mid-fight. Draw them all once now, while the loading screen is still up.
func _warm_up() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var cam: Camera3D = player.camera
	var at: Vector3 = cam.global_position - cam.global_transform.basis.z * 0.6   # close, so no wall can hide them
	for colour in [Color(0.8, 0.76, 0.68), Color(1.0, 0.75, 0.3), Color(1.0, 0.75, 0.25), Color(1.0, 0.6, 0.2),
			Color(0.5, 0.53, 0.5), Color(0.42, 0.42, 0.44), Color(1.0, 0.55, 0.15), Color(0.55, 0.5, 0.45)]:
		Fx.burst(at, colour, 1, 0.1, 0.002, 0.1)
	for colour in [Color(1.0, 0.85, 0.5), Color(1.0, 0.2, 0.12), Color(0.25, 0.6, 1.0), Color(1.0, 0.55, 0.1)]:
		Fx.tracer(at, at + cam.global_transform.basis.x, colour)
	Fx.flash(at, Color(1.0, 0.7, 0.35), 0.01, 1.0, 0.1)

## Both machines derive identical slot roles and posts. No random selection here.
func _droid_posts(bot_team: bool) -> Array:
	var posts: Array = level.droid_spawns
	var by_index := {}
	if map == "tehran":
		for i in TEHRAN_PAIRS.size():
			var pair: Array = TEHRAN_PAIRS[i]
			for j in 2:
				var n: int = pair[j]
				var partner: Vector3 = posts[pair[1 - j]][0]
				var at: Vector3 = posts[n][0]
				var toward := partner - at
				# A rooftop sniper's post names the street it watches; the rest face their partner.
				if posts[n].size() > 2:
					toward = posts[n][2]
				toward.y = 0.0
				by_index[n] = [posts[n], pair[2 + j], i, toward.normalized()]
	var indices: Array = range(posts.size())
	if bot_team:
		indices = []
		if map == "tehran":
			for pair in TEHRAN_PAIRS.slice(0, BOTS / 2):
				indices.append_array(pair.slice(0, 2))
		else:
			var count := mini(BOTS, posts.size())
			for i in count:
				indices.append(i * posts.size() / count)
	return indices.map(func(i): return by_index.get(i, [posts[i], Droid.Role.STANDARD, -1, Vector3.ZERO]))

func _setup_droid(d, post: Array) -> void:
	d.process_mode = Node.PROCESS_MODE_PAUSABLE
	d.nav = nav
	d.squad = squad
	d.player = player
	d.position = post[0][0]
	d.patrol = post[0][1]
	d.role = post[1]
	d.pair_id = post[2]
	d.post = d.position
	d.facing = post[3] if post[3] != Vector3.ZERO else Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)

## Blue starts where the solo game does; orange as far from there as the map goes, or at the
## level's orange_base where it names one.
func _team_spawns() -> Array:
	var home: Vector3 = level.player_spawn
	var far := home
	for s in level.droid_spawns:
		if s[0].distance_to(home) > far.distance_to(home):
			far = s[0]
	if level.get("orange_base") != null:
		far = level.orange_base
	var out: Array = []
	for base in [home, far]:
		var spots: Array = [base]
		for ring in [1.2, 2.4]:
			for i in 8:
				var p: Vector3 = base + Vector3(ring, 0, 0).rotated(Vector3.UP, i * TAU / 8.0)
				if nav.walkable(p):
					spots.append(p)
		out.append(spots)
	return out

func respawn() -> void:
	var me := Net.my_id()
	var team := Net.team_of(me)
	var mates: Array = Net.players.keys().filter(func(id): return Net.team_of(id) == team)
	mates.sort()
	var at: Vector3 = _spawns[team][maxi(0, mates.find(me)) % _spawns[team].size()]
	var to: Vector3 = _spawns[1 - team][0] - at
	if Net.vs_droids():
		to = -Vector3.FORWARD.rotated(Vector3.UP, PI)
	last_attacker = 0
	player.respawn(at + Vector3.UP * 0.1, atan2(-to.x, -to.z))

func move_avatar(id: int, pos: Vector3, yaw: float, crouch: float) -> void:
	if not Net.players.has(id) or not Net.players[id].alive:
		return
	if not avatars.has(id):
		var a := Avatar.new()
		a.peer = id
		a.team = Net.team_of(id)
		a.friend = a.team == Net.team_of(Net.my_id())
		a.position = pos
		add_child(a)
		avatars[id] = a
		if squad.targets.size() > 0:
			a.add_to_group("mates")
			squad.targets.append(a)
	avatars[id].move_to(pos, yaw, crouch)

## A player went down (their body falls and stays a moment) or has to be removed at once.
func drop_avatar(id: int, fall := true) -> void:
	if not avatars.has(id):
		return
	var a = avatars[id]
	avatars.erase(id)
	squad.targets.erase(a)
	a.remove_from_group("mates")
	# Droids still after this player go back to ours until they pick a new target, so none
	# holds on to a body that is about to be freed.
	for d in droids:
		if d.player == a:
			d.player = player
	if fall:
		a.fall()
		get_tree().create_timer(6.0).timeout.connect(a.queue_free)
	else:
		a.queue_free()

## Every droid as six numbers: position, heading, state (-1 once destroyed) and whether it sees.
func droid_snapshot() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for d in droids:
		var p: Vector3 = d.global_position
		out.append_array(PackedFloat32Array([p.x, p.y, p.z, atan2(d.facing.x, d.facing.z), d.state if d.health > 0.0 else -1.0, 1.0 if d.sees else 0.0]))
	return out

## Team vs Bots: replace a destroyed droid. Specialists return to their paired posts.
func revive_droid(index: int) -> void:
	if index < 0 or index >= droids.size() or droids[index].health > 0.0:
		return
	var old = droids[index]
	var post: Array = _droid_posts(true)[index]
	if old.role == Droid.Role.STANDARD:
		var best := -1.0
		for s in level.droid_spawns:
			var near: float = s[0].distance_to(player.global_position)
			for a in avatars.values():
				near = minf(near, s[0].distance_to(a.global_position))
			near = minf(near, 30.0) + randf() * 8.0
			if near > best:
				best = near
				post[0] = s
	var d = old.get_script().new()
	if "index" in old:
		d.index = index
	_setup_droid(d, post)
	old.queue_free()
	add_child(d)
	droids[index] = d
	if Net.is_host():
		d.destroyed.connect(func(_d): Net.bot_down(droids.find(_d)))

## Team vs Bots: idle droids come looking for us instead of walking their posts.
func hunt() -> void:
	var up: Array = squad.targets.filter(func(t): return is_instance_valid(t) and t.alive)
	if up.is_empty():
		return
	for i in droids.size():
		var d = droids[i]
		if d.health > 0.0 and d.state == d.S.PATROL and d.role in [Droid.Role.STANDARD, Droid.Role.LIGHT]:
			d.set_state(d.S.INVESTIGATE)
			d.go(nav.ground(up[i % up.size()].global_position))

func apply_droids(data: PackedFloat32Array) -> void:
	for i in mini(droids.size(), data.size() / 6):
		var k := i * 6
		var d = droids[i]
		if data[k + 4] < 0.0:
			d.fall(-d.facing)
		else:
			d.sync_to(Vector3(data[k], data[k + 1], data[k + 2]), data[k + 3], int(data[k + 4]), data[k + 5] > 0.5)

func apply_wall(op: Array) -> void:
	if op[0] < 0 or op[0] >= _walls.size() or not is_instance_valid(_walls[op[0]]):
		return
	Net.applying = true
	if op[1]:
		_walls[op[0]].breach(op[2])
	else:
		_walls[op[0]].damage(op[2], op[3])
	Net.applying = false

func show_grenade(pos: Vector3, vel: Vector3, fuse: float) -> void:
	var g := Grenade.new()
	g.harmless = true
	g.fuse = fuse
	add_child(g)
	g.global_position = pos
	g.linear_velocity = vel

func remove_pickup(index: int) -> void:
	for p in pickups.duplicate():
		if p[2] == index:
			p[1].queue_free()
			pickups.erase(p)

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

## Unseen sides round the whole map, far higher than anyone can jump.
func _fence() -> void:
	_safe = level.player_spawn
	var body := StaticBody3D.new()
	body.collision_layer = 8
	body.collision_mask = 0
	var w: float = level.extent.x
	var d: float = level.extent.y
	for side in [[Vector3(-0.5, 20, d * 0.5), Vector3(1, 50, d + 2)], [Vector3(w + 0.5, 20, d * 0.5), Vector3(1, 50, d + 2)],
			[Vector3(w * 0.5, 20, -0.5), Vector3(w + 2, 50, 1)], [Vector3(w * 0.5, 20, d + 0.5), Vector3(w + 2, 50, 1)]]:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = side[1]
		shape.shape = box
		shape.position = side[0]
		body.add_child(shape)
	level.add_child(body)

## Anyone who still ends up outside, under the floor or at a broken position goes back
## to where they last stood, before the camera can follow them into nothing.
func _keep_inside() -> void:
	var p: Vector3 = player.position
	var inside: bool = p.is_finite() and p.y > -5.0 and p.y < 40.0 and p.x > -0.5 and p.z > -0.5 and p.x < level.extent.x + 0.5 and p.z < level.extent.y + 0.5
	if inside and player.velocity.is_finite():
		if player.is_on_floor():
			_safe = p
		return
	player.position = _safe + Vector3.UP * 0.2
	player.velocity = Vector3.ZERO
	if not is_finite(player.pitch) or not player.rotation.is_finite():
		player.pitch = 0.0
		player.rotation = Vector3.ZERO

func _on_destroyed(_d) -> void:
	# Online the host ends the round for everyone (Net._check_droids); Enter cannot restart it.
	if droids_left() == 0 and result == "" and not online:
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
	get_tree().paused = (show_help or pause_menu != null) and not online
	if get_tree().paused:
		return
	if result == "" and not show_help:
		elapsed += delta
	_keep_inside()
	_end_screen(delta)
	if _nav_dirty:
		_nav_dirty = false
		nav.refresh()
	for p in pickups.duplicate():
		p[1].rotate_y(delta * 1.5)
		if p[1].global_position.distance_to(player.global_position + Vector3.UP * 0.4) < 0.9 and player.collect(p[0]):
			p[1].queue_free()
			pickups.erase(p)
			if online:
				Net.took(p[2])

func open_pause(first := "main") -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause_menu = CanvasLayer.new()
	pause_menu.layer = 10
	pause_menu.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(pause_menu)
	var menu := Menu.new()
	menu.pause = true
	menu.first = first
	menu.game = self
	menu.resume.connect(close_pause)
	pause_menu.add_child(menu)
	player.menu_open = true

## The controller in use came unplugged mid-fight: bring up the menu (a solo game stops there)
## rather than leave the soldier standing in the open.
func _on_pad_lost() -> void:
	if pause_menu == null and result == "" and not show_help:
		open_pause()

func play_again() -> void:
	Screens.go(get_tree(), "res://main.tscn", TITLES[map])

## A moment after the fight is decided, the end screen with what to do next.
func _end_screen(delta: float) -> void:
	if online or result == "" or pause_menu != null:
		return
	_over += delta
	if _over > 1.6:
		open_pause("result")

func close_pause() -> void:
	pause_menu.queue_free()
	pause_menu = null
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	set_low_graphics(Settings.get_value("lighter"))
	player.wait_for_release = true
	player.menu_open = false
	player.mute_edges()

func _unhandled_input(event: InputEvent) -> void:
	if pause_menu != null:
		if event.is_action_pressed("pause") and (result == "" or online):
			close_pause()
		if event.is_action_pressed("restart") and result != "" and not online:
			play_again()
		return
	# A controller button does what the click below does: starts from the briefing (without
	# firing), and takes the mouse back so the pointer is out of the way.
	if Pad.is_press(event):
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and get_window().has_focus():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if show_help:
			show_help = false
			player.wait_for_release = true
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed and (show_help or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		show_help = false
		# The click that starts the game must not also fire the gun.
		player.wait_for_release = true
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause"):
		open_pause()
		return
	if event.is_action_pressed("graphics"):
		Settings.set_value("lighter", not low_graphics)
		set_low_graphics(not low_graphics)
	if event.is_action_pressed("swap_map") and not online:
		map = MAPS[(MAPS.find(map) + 1) % MAPS.size()]
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		Screens.go(get_tree(), "res://main.tscn", TITLES[map])
		return
	if event.is_action_pressed("help"):
		show_help = not show_help
	if event.is_action_pressed("restart") and result != "" and not online:
		play_again()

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
		if not InputMap.action_get_events(pair[0]).any(func(e): return e is InputEventMouseButton):
			var e := InputEventMouseButton.new()
			e.button_index = pair[1]
			InputMap.action_add_event(pair[0], e)
	Pad.bind_game()
