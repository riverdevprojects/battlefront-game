extends SceneTree
## godot --headless --fixed-fps 60 --path . -s tests/bug_hunt.gd
## Focused checks for the bug-hunt fixes, and what the rooftop sniper's rifle actually does.
## Runs on the small ramen map. Part of it pokes Net's state by hand to stand in for a host;
## an offline run may print an RPC warning from that, the PASS/FAIL lines are what count.

var fails := 0
var Droid: GDScript  # loaded after the autoloads exist

func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1

func frames(n: int) -> void:
	for i in n:
		await physics_frame

## A droid that never thinks or moves on its own.
func probe(game, role: int, at: Vector3, facing := Vector3(0, 0, 1)):
	var d = Droid.new()
	d.role = role
	d.process_mode = Node.PROCESS_MODE_DISABLED
	d.nav = game.nav
	d.squad = game.squad
	d.player = game.player
	d.position = at
	d.facing = facing
	game.add_child(d)
	d._body.rotation.y = atan2(facing.x, facing.z)
	return d

## What one shot added to the level (Fx.world): the sound it played and its tracer's size.
func shot_seen(game, fx, fire: Callable) -> Dictionary:
	var before := {}
	for n in game.get_children():
		before[n] = true
	fire.call()
	var seen := {"sound": "", "tracer": Vector3.ZERO}
	for n in game.get_children():
		if before.has(n):
			continue
		if n is AudioStreamPlayer3D:
			for k in fx._sounds:
				if fx._sounds[k] == n.stream:
					seen.sound = k
		elif n is MeshInstance3D and n.mesh is BoxMesh:
			seen.tracer = n.mesh.size
	return seen

## Stand in for a host mid-way through an elimination or 1v1 match. teams: id -> team.
func round_setup(net, md: String, teams: Dictionary) -> void:
	net._match_id += 1  # forget the timers the last case left behind
	net.game = null
	net.in_match = true
	net.mode = md
	net.score = [0, 0]
	net._round_over = false
	net._resume = Callable()
	net.players = {}
	for id in teams:
		net.players[id] = net._entry("p%d" % id, teams[id])

func _initialize() -> void:
	await process_frame
	var fx: Node = root.get_node("Fx")
	var net: Node = root.get_node("Net")
	Droid = load("res://scripts/droid.gd")
	var Grenade: GDScript = load("res://scripts/grenade.gd")
	var MK = load("res://scripts/meshkit.gd")
	load("res://scripts/main.gd").map = "ramen"
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await frames(3)
	var player = game.player
	for d in game.droids:
		d.set_physics_process(false)
		d.collision_layer = 0

	# 1. A bomber's grenade waits under the briefing (and the pause menu) like everything else.
	check(paused and game.show_help, "set-up: the briefing has the game paused")
	var bomber = game.droids[0]
	game.squad.specialists = true
	bomber.role = Droid.Role.BOMBER  # flush() only looks at the role
	bomber.global_position = Vector3(10, 30, 10)  # open air above the bar
	bomber.facing = Vector3(1, 0, 0)
	bomber.contact_pos = Vector3(17, 30, 10)
	bomber.contact_at = fx.clock - 2.0
	bomber.sees = false
	var before: Array = game.get_children().filter(func(n): return n.get_script() == Grenade)
	check(game.squad.flush(bomber), "set-up: the bomber lobs at the hidden contact")
	var lobbed: Array = game.get_children().filter(func(n): return n.get_script() == Grenade and n not in before)
	check(lobbed.size() == 1, "set-up: one grenade thrown")
	if lobbed.size() == 1:
		var g = lobbed[0]
		var fuse: float = g.fuse
		await frames(90)  # 1.5 s, longer than any lob's fuse
		check(is_instance_valid(g) and is_equal_approx(g.fuse, fuse), "a droid's grenade does not burn its fuse while the game is paused")
		game.show_help = false
		var went := false
		for i in 240:
			await physics_frame
			if not is_instance_valid(g):
				went = true
				break
		check(went, "and it goes off once play resumes")
	bomber.role = Droid.Role.STANDARD
	game.show_help = false
	await frames(2)

	# 2. The sniper's rifle: muzzle at the end of the long barrel, one 18-damage shot every 2.35 s.
	for role in [Droid.Role.STANDARD, Droid.Role.SNIPER, Droid.Role.HEAVY, Droid.Role.LIGHT, Droid.Role.BOMBER]:
		var p = probe(game, role, Vector3(2.0 + role * 2.0, 0, 2.0))
		var box: AABB = MK.cached(Droid.body_key("blaster", role)).get_aabb()
		var tip: Vector3 = p._gun_tip.position
		print("INFO  role %d  muzzle z %.3f, rifle ends z %.3f" % [role, tip.z, box.end.z])
		check(tip.z >= box.end.z and tip.z - box.end.z < 0.03, "role %d's shots leave from the end of its own barrel" % role)
		p.queue_free()
	player.position = Vector3(9.8, 0.05, 11.0)
	player.velocity = Vector3.ZERO
	await frames(10)
	var to: Vector3 = player.global_position - Vector3(6.0, 0, 11.4)
	to.y = 0.0
	var sniper = probe(game, Droid.Role.SNIPER, Vector3(6.0, 0, 11.4), to.normalized())
	sniper.sees = true
	sniper.awareness = 1.0
	sniper.state = sniper.S.ENGAGE
	sniper._aim = 1.0
	sniper._animate(0.0)  # rifle shouldered, pointing at the player
	var hits := 0
	var odd: Array = []
	var waits := true
	for i in 40:
		player.health = 100.0
		player.armor = 0.0
		sniper.shoot_wait = 0.0
		sniper._shoot(1.0 / 60.0)
		waits = waits and is_equal_approx(sniper.shoot_wait, 2.35)
		var lost: float = 100.0 - player.health
		if is_equal_approx(lost, 18.0):
			hits += 1
		elif lost != 0.0:
			odd.append(lost)
	print("INFO  sniper at %.1f m: %d of 40 shots hit" % [sniper._gun_tip.global_position.distance_to(player.eye()), hits])
	check(waits, "the sniper fires single shots 2.35 s apart")
	check(hits >= 10 and odd.is_empty(), "every sniper hit takes 18 health (%d hits, other amounts %s)" % [hits, odd])
	var shot := func():
		sniper.shoot_wait = 0.0
		sniper._shoot(1.0 / 60.0)
	var seen: Dictionary = shot_seen(game, fx, shot)
	print("INFO  sniper droid's shot: %s" % seen)
	check(seen.sound == "sniper" and is_equal_approx(seen.tracer.x, 0.04), "the sniper droid fires with the sniper crack and the thick tracer")
	sniper.role = Droid.Role.STANDARD  # _shoot's effects only look at the role
	seen = shot_seen(game, fx, shot)
	check(seen.sound == "blaster" and is_equal_approx(seen.tracer.x, 0.015), "a standard droid still fires the stock blaster bolt (%s)" % seen)
	sniper.role = Droid.Role.SNIPER
	sniper.queue_free()
	player.health = 100.0

	# 3. A downed player lying on a kit does not use it up.
	var kit: Array = game.pickups[0]
	var kits: int = game.pickups.size()
	player.alive = false
	player.health = 40.0
	player.global_position = kit[1].global_position - Vector3.UP * 0.4
	for i in 5:
		await process_frame
	check(game.pickups.size() == kits and is_instance_valid(kit[1]) and player.health == 40.0, "a downed player does not use up the %s they lie on" % kit[0])
	check(not player.collect("heal") and not player.collect("ammo"), "nor collect anything while down")
	player.alive = true
	player.health = 100.0
	player.position = Vector3(9.8, 0.05, 11.0)
	await frames(3)

	# 4. Host side of an online game: bodies of players who go are not left behind or held on to.
	net.players = {1: net._entry("host", 0), 7: net._entry("mate", 0), 8: net._entry("other", 0)}
	game.squad.targets = [player]
	game.move_avatar(7, Vector3(8, 0, 9), 0.0, 0.0)
	game.move_avatar(8, Vector3(9, 0, 9), 0.0, 0.0)
	check(game.avatars.size() == 2 and game.squad.targets.size() == 3, "set-up: two teammates on the host")
	var hunter = game.droids[1]
	var mate = game.avatars[7]
	hunter.player = mate
	game.drop_avatar(7, false)
	await frames(2)
	check(not is_instance_valid(mate) and hunter.player == player, "a droid after a removed player turns back to the host's own, not a freed body")
	net.game = game
	var other = game.avatars[8]
	hunter.player = other
	net._on_left(8)
	await frames(2)
	check(not game.avatars.has(8) and not is_instance_valid(other) and game.squad.targets.size() == 1, "a player who disconnects leaves no frozen body in the host's world")
	check(hunter.player == player, "and no droid keeps aiming at it")
	net.game = null

	# 5. Team vs Team: once a team has won, kills before the restart do not change the score.
	net.players = {1: net._entry("host", 0), 9: net._entry("rival", 1)}
	net.mode = "tdm"
	net.score = [net.KILLS_TO_WIN, 3]
	net._round_over = true
	net._died(9)  # called directly, so we are the victim and the rival the killer
	check(net.score == [net.KILLS_TO_WIN, 3], "a kill after the winning one leaves the final score alone (%s)" % [net.score])
	net._round_over = false
	net.leave("")

	# 6. Co-op: clearing the droids online leaves the end of the round to the host. No solo
	# "press Enter to run it again" card, which cannot work online.
	game.online = true
	for d in game.droids:
		if d.health > 0.0:
			d.take_hit(500.0, d.global_position + Vector3.UP, Vector3(1, 0, 0))
	await frames(2)
	check(game.droids_left() == 0 and game.result == "", "online, clearing the droids shows no solo end card (result '%s')" % game.result)
	game.online = false

	# 7. A droid's shot looks and sounds the same on a joining player's machine (Net._droid_fired)
	# as on the host (Fx.droid_shot): the sniper's crack and long thick streak, everyone else's bolt.
	var a := Vector3(2, 20, 2)   # high in the open air, 20 m long, nowhere near the player
	var b := Vector3(2, 20, 22)
	net.game = game
	var host_sniper: Dictionary = shot_seen(game, fx, func(): fx.droid_shot(a, b, true))
	var guest_sniper: Dictionary = shot_seen(game, fx, func(): net._droid_fired(a, b, true))
	var host_bolt: Dictionary = shot_seen(game, fx, func(): fx.droid_shot(a, b, false))
	var guest_bolt: Dictionary = shot_seen(game, fx, func(): net._droid_fired(a, b, false))
	print("INFO  sniper shot host %s, joining %s" % [host_sniper, guest_sniper])
	check(host_sniper.sound == "sniper" and host_sniper.tracer.is_equal_approx(Vector3(0.04, 0.04, 7.0)), "a sniper shot plays the sniper sound with a 7 m, 4 cm tracer")
	check(guest_sniper == host_sniper, "a joining player gets the same sniper shot (%s)" % guest_sniper)
	check(host_bolt.sound == "blaster" and host_bolt.tracer.is_equal_approx(Vector3(0.015, 0.015, 2.5)), "other droids keep the stock blaster bolt (%s)" % host_bolt)
	check(guest_bolt == host_bolt, "and so do joining players (%s)" % guest_bolt)
	check(net.VERSION >= 7, "Net.VERSION was bumped for the new shot message")
	net.game = null

	# 8. Elimination and 1v1: a team that quits mid-round loses the round. Host side.
	round_setup(net, "elim", {1: 0, 5: 1, 6: 1})
	net._on_left(5)
	check(net.score == [0, 0] and not net._round_over, "one of two rivals leaving does not end the round")
	net._on_left(6)
	check(net.score == [1, 0] and net._round_over, "the last rival quitting gives the round to BLUE (%s)" % [net.score])
	net._check_round()
	net._on_left(6)
	check(net.score == [1, 0], "and it is scored once, whatever runs the check again (%s)" % [net.score])
	net._match_id += 1  # drop the 4 s next-round timer and run it by hand
	net._next_round()
	check(net._round_over and net._resume.is_valid() and net._resume.get_method() == "_next_round", "with ORANGE empty the next round waits instead of starting with no one to fight")
	net.players[10] = net._entry("newcomer", 1)
	net.players[10].alive = false  # joined mid-match: plays from the next round
	net._try_resume()
	check(not net._resume.is_valid(), "a player joining ORANGE sets it going")
	await create_timer(4.5).timeout
	check(not net._round_over, "and the next round starts")
	check(net.players.values().all(func(p): return p.alive), "with everyone up, newcomer included")

	round_setup(net, "elim", {1: 0, 5: 1})
	net.players[5].alive = false
	net._check_round()
	net._on_left(5)
	check(net.score == [1, 0], "a rival taken out and then quitting is one round, not two (%s)" % [net.score])

	round_setup(net, "duel", {1: 0, 4: 1})
	net._on_left(4)
	check(net.score == [1, 0] and net._round_over, "1v1: the opponent quitting gives the round to the one left (%s)" % [net.score])

	round_setup(net, "elim", {})
	net._check_round()
	check(net.score == [0, 0] and not net._round_over, "both teams empty: no round awarded")
	round_setup(net, "elim", {1: 0})
	net.in_match = false
	net._check_round()
	check(net.score == [0, 0] and not net._round_over, "no match running: no round awarded")
	round_setup(net, "tdm", {1: 0})
	net._check_round()
	check(net.score == [0, 0] and not net._round_over, "Team vs Team has no rounds to award")

	round_setup(net, "elim", {1: 0, 5: 1})
	net.score = [net.ROUNDS_TO_WIN - 1, 2]
	net._on_left(5)
	check(net.score == [net.ROUNDS_TO_WIN, 2], "a round won by a quit can win the match (%s)" % [net.score])
	net._match_id += 1  # drop the 8 s restart timer and run it by hand
	net._restart()
	check(net.in_match and net._resume.is_valid() and net._resume.get_method() == "_restart", "the restart waits for a player on each team instead of sticking on the finished match")
	net.players[11] = net._entry("newcomer", 1)
	net._try_resume()
	check(not net._resume.is_valid(), "and a joining player sets the new match going")
	net.leave("")

	print("FAILURES: %d" % fails)
	quit(1 if fails else 0)
