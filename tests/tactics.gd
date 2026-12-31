extends SceneTree
## godot --headless --path . --fixed-fps 60 -s tests/tactics.gd
## Multi-storey path finding and squad tactics.

var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1

func _init() -> void:
	_run()

func _box(parent: Node3D, size: Vector3, pos: Vector3, tilt := 0.0) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation.z = tilt
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	parent.add_child(body)

func _run() -> void:
	await process_frame
	# A yard, a 3.2 m roof beside it and a 36 degree stair ramp up to the roof.
	var src := GDScript.new()
	src.source_code = "extends Node3D\nvar floors := []\nvar links := []\nvar props := []\nvar blockers := []\n"
	src.reload()
	var level: Node3D = src.new()
	root.add_child(level)
	_box(level, Vector3(20, 0.2, 10), Vector3(10, -0.1, 5))
	_box(level, Vector3(8, 0.2, 10), Vector3(16, 3.1, 5))
	var run := 4.4
	var angle := atan2(3.2, run)
	_box(level, Vector3(Vector2(run, 3.2).length(), 0.1, 1.4), Vector3(12 - run * 0.5 + 0.03 * sin(angle), 1.6 - 0.05 * cos(angle), 5), angle)
	_box(level, Vector3(1.0, 1.0, 1.0), Vector3(4, 0.5, 5))
	level.floors = [{"rect": Rect2(0, 0, 20, 10), "y": 0.0}, {"rect": Rect2(12, 0, 8, 10), "y": 3.2}]
	level.links = [{"a": Vector3(12 - run - 0.2, 0, 5), "b": Vector3(12.3, 3.2, 5)}]
	_box(level, Vector3(1.2, 0.05, 1.2), Vector3(14, 3.95, 2))  # a table top on the roof
	level.blockers = [{"rect": Rect2(17, 1, 1, 1), "y": 3.2}]
	var nav = load("res://scripts/nav_levels.gd").new()
	nav.bake(level, [])
	var up: PackedVector3Array = nav.path(Vector3(2, 0, 2), Vector3(17, 3.2, 8))
	check(up.size() > 0 and up[up.size() - 1].distance_to(Vector3(17, 3.2, 8)) < 0.6, "path climbs the stairs to the roof")
	check(not nav.walkable(Vector3(4, 0, 5)) and nav.walkable(Vector3(2, 0, 2)), "a crate blocks, open ground does not")
	check(absf(nav.ground(Vector3(17, 4.0, 5)).y - 3.2) < 0.01 and absf(nav.ground(Vector3(17, 0.1, 5)).y) < 0.01, "ground() picks the right storey")
	check(not nav.walkable(Vector3(14, 3.2, 2)), "a thin table top blocks")
	check(not nav.walkable(Vector3(17.5, 3.2, 1.5)) and nav.walkable(Vector3(17.5, 0, 1.5)), "a roof blocker blocks only its own storey")
	# A droid actually walks it.
	await physics_frame
	var droid = load("res://scripts/droid.gd").new()
	var player = load("res://scripts/player.gd").new()
	player.position = Vector3(1, 0.05, 9)
	root.add_child(player)
	player.set_physics_process(false)
	var squad = load("res://scripts/squad.gd").new()
	squad.nav = nav
	droid.nav = nav
	droid.squad = squad
	droid.player = player
	droid.position = Vector3(3, 0, 3)
	squad.droids = [droid]
	level.add_child(droid)
	droid.set_state(droid.S.INVESTIGATE)
	droid.go(Vector3(17, 3.2, 7))
	for i in 900:
		droid.awareness = 0.0
		droid.facing = Vector3(-1, 0, 0)
		await physics_frame
		if droid.global_position.y > 3.0 and droid.global_position.x > 15.0:
			break
	check(droid.global_position.y > 3.0 and droid.global_position.x > 15.0, "a droid walks up to the roof (%s)" % droid.global_position)
	level.queue_free()
	player.queue_free()
	await process_frame

	# On first contact the temple squad splits up.
	load("res://scripts/main.gd").map = "temple"
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.show_help = false
	for i in 20:
		await physics_frame
	var spotter = game.droids[0]
	game.squad.report(spotter.global_position + Vector3(0, 0, 8), spotter)
	var roles := {}
	for d in game.droids:
		if d != spotter and d.state != d.S.PATROL:
			roles[d.state] = roles.get(d.state, 0) + 1
	var s = spotter.S
	check(roles.get(s.FLANK, 0) == 2 and roles.get(s.COVER, 0) >= 1, "two flank and others hold cover (%s)" % roles)
	check(not game.squad.crowd(), "temple keeps its old firing rules")
	# Tehran: a noise or a sighting only pulls a few droids.
	game.queue_free()
	await process_frame
	load("res://scripts/main.gd").map = "tehran"
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	paused = false
	var at: Vector3 = game.droids[0].global_position
	root.get_node("Fx").noise.emit(at, 60.0, "boom")
	var drawn: int = game.droids.filter(func(d): return d.state != d.S.PATROL).size()
	check(game.squad.crowd() and drawn >= 1 and drawn <= 3, "a blast draws at most three (%d of %d)" % [drawn, game.droids.size()])
	for d in game.droids:
		d.set_state(d.S.PATROL)
	game.squad.report(at + Vector3(0, 0, 3), game.droids[0])
	var called: int = game.droids.filter(func(d): return d.state != d.S.PATROL).size()
	check(called <= 4, "a sighting calls in at most four (%d)" % called)
	# Med kits: scattered apart, each worth 20 to 100.
	var kits: Array = game.pickups.filter(func(p): return p[0] == "heal")
	check(kits.size() == 12, "twelve med kits are placed (%d)" % kits.size())
	var low := 999.0
	var high := 0.0
	for i in 300:
		game.player.health = 0.0
		game.player.collect("heal")
		low = minf(low, game.player.health)
		high = maxf(high, game.player.health)
	check(low >= 20.0 and high <= 100.0 and high - low > 50.0, "a kit heals a random 20 to 100 (%d..%d)" % [low, high])
	game.player.health = 100.0
	check(not game.player.collect("heal"), "a kit is left alone at full health")
	# Esc menu pauses a solo game and resumes it. Sensitivity starts at normal.
	game.show_help = false
	game.open_pause()
	await process_frame
	await process_frame
	check(paused and game.pause_menu != null, "the menu pauses the game")
	game.close_pause()
	await process_frame
	await process_frame
	check(not paused and game.pause_menu == null, "and resume carries on")
	check(root.get_node("Settings").DEFAULTS.sensitivity == 1.0, "default sensitivity is 1.0")
	# Nobody gets out of the map, and whoever does is put back.
	game.show_help = false
	for bad in [Vector3(-30, 1, 5), Vector3(10, -80, 10), Vector3(NAN, 0, 0)]:
		game.player.position = bad
		for i in 4:
			await process_frame
			await physics_frame
		var p: Vector3 = game.player.position
		check(p.is_finite() and p.y > -5.0 and p.x > -0.5 and p.x < game.level.extent.x + 0.5, "put back from %s (%s)" % [bad, p])
	game.player.position = Vector3(1.0, 12.0, 24.0)
	game.player.velocity = Vector3.ZERO
	var fence := PhysicsRayQueryParameters3D.create(Vector3(1.0, 20.0, 24.0), Vector3(-3.0, 20.0, 24.0), 8)
	check(not game.player.get_world_3d().direct_space_state.intersect_ray(fence).is_empty(), "the edge is fenced")
	print("FAILURES: %d" % fails)
	quit(1 if fails else 0)
