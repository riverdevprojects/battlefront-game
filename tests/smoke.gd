extends SceneTree
## godot --headless --path . -s tests/smoke.gd

var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1

func frames(n: int) -> void:
	for i in n:
		await physics_frame

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	var fx: Node = root.get_node("Fx")
	load("res://scripts/main.gd").map = "ramen"
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.show_help = false
	await frames(20)
	var player = game.player
	var nav = game.nav
	check(game.droids_left() == 6, "six droids spawn")
	# Every droid can reach the player spawn.
	var reach := 0
	for d in game.droids:
		var p: PackedVector3Array = nav.path(d.global_position, player.global_position)
		if p.size() > 0 and p[p.size() - 1].distance_to(Vector3(player.global_position.x, 0, player.global_position.z)) < 0.8:
			reach += 1
	check(reach == 6, "all droids can path to the street (%d/6)" % reach)
	# Patrol for a while: nobody should end up stuck in a wall or falling.
	var start: Array = game.droids.map(func(d): return d.global_position)
	player.position = Vector3(1.0, 0.05, 17.0)
	await frames(600)
	var moved := 0
	var grounded := 0
	for i in 6:
		if game.droids[i].global_position.distance_to(start[i]) > 0.7:
			moved += 1
		if absf(game.droids[i].global_position.y) < 0.2:
			grounded += 1
	check(moved >= 4, "droids patrol (%d moved)" % moved)
	check(grounded == 6, "droids stay on the floor")

	# Walls: bullets make holes in drywall, a breach charge opens a walkable gap.
	var wall = game.level.walls[4]
	var at := Vector3(5.0, 1.5, 8.0)
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	var through := PhysicsRayQueryParameters3D.create(Vector3(9.5, 1.5, 7.0), Vector3(9.5, 1.5, 9.0), 1)
	through = PhysicsRayQueryParameters3D.create(Vector3(7.6, 1.5, 7.3), Vector3(7.6, 1.5, 8.7), 1)
	check(not space.intersect_ray(through).is_empty(), "drywall blocks sight before shooting it")
	check(wall.damage(Vector3(7.6, 1.5, 8.0), 0.13) > 0, "a bullet removes cells")
	await frames(3)
	check(space.intersect_ray(through).is_empty(), "you can see through the bullet hole")
	var before: int = nav.path(Vector3(3.0, 0, 7.0), Vector3(3.0, 0, 9.0)).size()
	wall.breach(Vector3(3.0, 1.2, 8.0))
	await frames(4)
	var after: int = nav.path(Vector3(3.0, 0, 7.0), Vector3(3.0, 0, 9.0)).size()
	check(after < before and after <= 14, "breach opens a route (%d -> %d steps)" % [before, after])

	# Hearing and masking.
	var d0 = game.droids[2]
	d0.set_state(d0.S.PATROL)
	check(fx.make_noise(d0.global_position + Vector3(3, 0, 0), 14.0, "impact"), "impact noise is heard")
	check(d0.state == d0.S.INVESTIGATE, "droid goes to look at a noise")
	fx.make_noise(Vector3(1, 0, 17), 45.0, "boom")
	check(not fx.make_noise(Vector3(5, 0, 5), 8.0, "step"), "explosion covers footsteps")
	await frames(150)
	check(fx.make_noise(Vector3(1, 0, 17), 8.0, "step"), "cover wears off")

	# Combat: a droid facing the player spots, shoots and alerts the squad.
	game.queue_free()
	await frames(5)
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.show_help = false
	player = game.player
	await frames(90)
	check(player.health == 100.0 and game.alert_level() == "UNDETECTED", "the start point is safe")
	for d in game.droids:
		d.set_state(d.S.PATROL)
		d.patrol = []
		d.path = PackedVector3Array()
	var spot = game.droids[0]
	spot.global_position = Vector3(6.0, 0, 11.4)
	spot.facing = Vector3(1, 0, 0)
	player.position = Vector3(9.8, 0.05, 11.0)
	player.velocity = Vector3.ZERO
	var states := {}
	var hp: float = player.health
	for i in 420:
		await physics_frame
		for d in game.droids:
			states[d.state] = true
		if player.health < 40.0:
			break
	check(states.has(spot.S.ENGAGE), "droid engages on sight")
	check(states.has(spot.S.FLANK), "squad mates flank")
	check(player.health < hp, "droids can hit the player (%d hp)" % int(player.health))

	# Cover really protects you.
	var crate := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(0.3, 3.0, 2.0)
	cs.shape = bx
	crate.add_child(cs)
	game.add_child(crate)
	for d in game.droids:
		d.set_physics_process(false)
	spot.global_position = Vector3(6.0, 0, 11.4)
	spot.facing = Vector3(1, 0, 0)
	spot._body.rotation.y = PI / 2
	player.position = Vector3(9.8, 0.05, 11.4)
	crate.position = Vector3(8.5, 1.5, 11.4)
	await frames(3)
	player.health = 100.0
	# Movement checks need a live player and a clear street: droids wander to random spots.
	for d in game.droids:
		d.set_physics_process(false)
		d.collision_layer = 0
	# He may have been shot earlier in this run, which brings up the end screen and pauses.
	game.result = ""
	if game.pause_menu != null:
		game.close_pause()
		paused = false
	player.alive = true
	for i in 60:
		spot.shoot_wait = 0.0
		spot._shoot(0.1)
	check(player.health == 100.0, "cover stops droid fire")

	# Kill them all.
	for d in game.droids:
		if d.health > 0:
			d.take_hit(500.0, d.global_position + Vector3.UP, Vector3(1, 0, 0))
	await frames(5)
	check(game.droids_left() == 0, "droids die")
	check(game.result != "", "round ends: " + game.result)

	# A fresh round: weapons, grenade, charge.
	game.queue_free()
	await frames(5)
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.show_help = false
	await frames(30)
	player = game.player
	player.position = Vector3(8.0, 0.05, 9.0)
	player.cooldown = 0.0
	check(player.fire() and player.ammo[0] == 29, "rifle fires")
	player.position = Vector3(7.4, 0.05, 8.6)
	await frames(10)
	check(player.blocked, "long gun is blocked nose to wall")
	player.switch_to(3)
	await frames(30)
	check(not player.blocked and player.fire(), "sidearm still fires there")
	check(player.plant_charge(), "charge sticks to a wall")
	player.position = Vector3(8.0, 0.05, 11.2)
	await frames(3)
	player.detonate()
	await frames(10)
	check(nav.grid != null and game.nav.path(Vector3(8, 0, 9), Vector3(8, 0, 7)).size() < 14, "detonation opens the kitchen wall")
	player.throw_grenade()
	await frames(150)
	check(player.grenades == 2, "grenade thrown and goes off")
	# Slide from a sprint, and from a jump.
	for d in game.droids:
		d.set_physics_process(false)
	# He may have been shot earlier in this run, which brings up the end screen and pauses.
	game.result = ""
	if game.pause_menu != null:
		game.close_pause()
		paused = false
	player.alive = true
	player.health = 100.0
	player.view.visible = true
	player.position = Vector3(17.5, 0.05, 15.0)
	player.rotation.y = PI / 2
	Input.action_press("forward")
	Input.action_press("sprint")
	await frames(30)
	Input.action_press("crouch")
	await frames(3)
	check(player.slide > 0.0, "crouch while sprinting slides")
	await frames(60)
	Input.action_release("crouch")
	player.position = Vector3(17.5, 0.05, 15.0)
	await frames(30)
	Input.action_press("jump")
	await frames(3)
	Input.action_release("jump")
	await frames(6)
	Input.action_press("crouch")
	var slid := false
	for i in 60:
		await physics_frame
		slid = slid or player.slide > 0.0
	check(slid, "crouch after a jump slides on landing")
	for a in ["forward", "sprint", "crouch"]:
		Input.action_release(a)
	# Ctrl is a toggle: tap to crouch, tap again to stand.
	player.position = Vector3(17.5, 0.05, 15.0)
	await frames(90)
	check(player.crouch < 0.1, "a slide leaves you standing (%.2f)" % player.crouch)
	for want in [1.0, 0.0]:
		Input.action_press("crouch")
		await frames(3)
		Input.action_release("crouch")
		await frames(40)
		check(absf(player.crouch - want) < 0.05, "tapping Ctrl %s" % ("crouches" if want > 0.5 else "stands up again"))

	# F sticks, F again blows.
	player.position = Vector3(2.7, 0.05, 6.8)
	player.rotation.y = PI
	player.charges = 3
	await frames(20)
	player.use_charge()
	check(player.planted.size() == 1, "first F sticks a charge")
	player.use_charge()
	check(player.planted.is_empty() and player.charges == 2, "second F blows it")

	# Mac: Control + click arrives as a right click and must fire, not aim.
	Input.action_press("aim")
	player.mac_click(true, true)
	check(Input.is_action_pressed("fire") and not Input.is_action_pressed("aim"), "mac ctrl-click fires")
	player.mac_click(false, true)
	check(not Input.is_action_pressed("fire"), "mac ctrl-click releases")

	# The temple map: everyone can reach the start, and the start is safe.
	game.queue_free()
	await frames(5)
	load("res://scripts/main.gd").map = "temple"
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.show_help = false
	player = game.player
	await frames(20)
	var home := Vector3(player.global_position.x, 0, player.global_position.z)
	var ok := 0
	for d in game.droids:
		var path: PackedVector3Array = game.nav.path(d.global_position, home)
		if path.size() > 0 and path[path.size() - 1].distance_to(home) < 0.8:
			ok += 1
	check(ok == game.droids.size() and ok >= 6, "temple: all droids can reach the start (%d/%d)" % [ok, game.droids.size()])
	await frames(600)
	check(player.health == 100.0, "temple: the start is safe (%d hp)" % int(player.health))
	var down := 0
	for d in game.droids:
		if absf(d.global_position.y) > 0.3:
			down += 1
	check(down == 0, "temple: droids stay on the floor")

	print("FAILURES: %d" % fails)
	quit(1 if fails else 0)
