extends SceneTree
## godot --headless --fixed-fps 60 --path . -s tests/droid_roles.gd

var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1

func _initialize() -> void:
	await process_frame
	var fx := root.get_node("Fx")
	load("res://scripts/main.gd").map = "tehran"
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await physics_frame
	await physics_frame
	var droids: Array = game.droids
	var d = droids[0]
	var r: Dictionary = d.Role
	var by_role := {}
	var pairs := {}
	for bot in droids:
		by_role[bot.role] = by_role.get(bot.role, 0) + 1
		if bot.pair_id >= 0:
			if not pairs.has(bot.pair_id):
				pairs[bot.pair_id] = []
			pairs[bot.pair_id].append(bot)
	check(droids.size() == 36, "Tehran keeps its garrison size")
	check(by_role.size() == 5, "four specialists plus the standard droids")
	for pair in pairs.values():
		pair.sort_custom(func(a, b): return a.role < b.role)
		var roles: Array = pair.map(func(bot): return bot.role)
		check(roles in [[r.SNIPER, r.LIGHT], [r.HEAVY, r.BOMBER]], "pair %d has complementary roles" % pair[0].pair_id)
		check(pair[0].post.distance_to(pair[1].post) < 22.0, "pair %d is in radio range" % pair[0].pair_id)
		for bot in pair:
			check(game.nav.walkable(bot.post), "specialist post %s is on navigable floor" % bot.post)
			if bot.role == r.SNIPER:
				check(bot.post.y >= 6.4, "sniper starts above the street")
	var team: Array = game._droid_posts(true)
	check(team.size() == 8 and team == game._droid_posts(true), "online bot roster is fixed at eight")
	for i in range(0, team.size(), 2):
		check(team[i][2] == team[i+1][2], "online roster keeps each pair intact")
	var sniper = pairs[0][0]
	var light = pairs[0][1]
	var heavy = pairs[1][0]
	var bomber = pairs[1][1]
	var at: Vector3 = light.post + Vector3(0, 0, 3)
	game.squad.report(at, sniper)
	check(light.contact_pos.is_equal_approx(game.nav.ground(at)) and light.state == light.S.ENGAGE, "sniper alerts its light partner")
	check(bomber.state == bomber.S.PATROL, "a different pair does not join on that sighting")
	light._think_role()
	check(not light.path.is_empty(), "light pushes the last sighting")
	sniper._think_role()
	check(Array(sniper.path).all(func(point): return absf(point.y - sniper.post.y) < 0.35), "sniper never leaves its roof to chase")
	game.squad.report(at, bomber)
	heavy._think_role()
	check(heavy.state == heavy.S.COVER and heavy.path.is_empty(), "heavy holds and covers instead of rushing")
	# Check the in-game lob in an unobstructed test area above the map.
	bomber.global_position = Vector3(32, 18, 35)
	bomber.contact_pos = Vector3(39, 18, 35)
	bomber.contact_at = fx.clock - 2.0
	check(game.squad.flush(bomber), "bomber throws at a recent hidden position")
	check(not game.squad.flush(bomber), "bomber cannot throw repeatedly in the same instant")
	check(not game.squad.flush(heavy), "heavy never throws a bomber grenade")
	print("FAILURES: %d" % fails)
	quit(1 if fails else 0)
