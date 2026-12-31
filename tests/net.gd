extends SceneTree
## Two copies of the game over the local network:
## godot --headless --fixed-fps 60 --path . -s tests/net.gd -- host elim   (and another with: join elim)

var fails := 0
var net: Node
var role := "host"

func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1

## Real seconds matter here: the other copy runs at its own pace.
func wait(cond: Callable, seconds := 25.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
		OS.delay_msec(5)
	return false

func coop(game) -> void:
	check(game.droids.size() > 8, "droids are in (%d)" % game.droids.size())
	check(net.team_of(net.my_id()) == 0, "everyone is one squad")
	check(await wait(func(): return game.avatars.size() == 1), "the teammate is visible")
	check(game.avatars.values()[0].friend, "as a friend")
	var first = game.droids[0]
	if role == "host":
		check(game.squad.targets.size() == 2, "droids can go after either of us")
		await wait(func(): return false, 3.0)
		check(await wait(func(): return first.health <= 0.0), "the teammate's shots destroy a droid")
		await wait(func(): return false, 1.0)
		var mate = game.avatars.values()[0]
		mate.take_damage(30.0)
		await wait(func(): return false, 1.0)
		for d in game.droids:
			d.take_hit(999.0, d.global_position + Vector3.UP, Vector3.FORWARD)
		check(await wait(func(): return net.banner.begins_with("AREA CLEAR")), "clearing them all wins")
		await wait(func(): return false, 2.0)
	else:
		var at: Vector3 = first.global_position
		check(await wait(func(): return first.global_position.distance_to(at) > 0.3), "droids move as the host moves them")
		await wait(func(): return false, 1.0)
		for i in 6:
			first.take_hit(40.0, first.global_position + Vector3.UP, Vector3.FORWARD)
		check(await wait(func(): return first.health <= 0.0), "the droid falls here too")
		check(game.player.kill_marker > 0.0, "and our kill is confirmed")
		check(await wait(func(): return game.player.health < 100.0), "droid damage reaches us (%.0f)" % game.player.health)
		check(await wait(func(): return game.droids_left() == 0), "all destroyed here too")

func bots(game) -> void:
	check(game.droids.size() > 0, "droids are the other team (%d)" % game.droids.size())
	check(net.team_of(net.my_id()) == 0, "both players share a side")
	check(await wait(func(): return game.avatars.size() == 1), "the teammate is visible")
	var first = game.droids[0]
	var class_id: int = first.role
	var pair_id: int = first.pair_id
	check(class_id == first.Role.SNIPER and game.droids[1].role == first.Role.LIGHT and game.droids[1].pair_id == pair_id, "the rooftop pair is the same on both copies")
	check(game.droids.all(func(d): return wears_role(d)), "every droid shows its role's body on this copy")
	if role == "host":
		await wait(func(): return false, 3.0)
		check(game.droids.any(func(d): return d.state != d.S.PATROL), "droids come looking for us")
		first.take_hit(999.0, first.global_position + Vector3.UP, Vector3.FORWARD)
		check(await wait(func(): return net.score[0] == 1), "a destroyed droid scores for us (%s)" % [net.score])
		check(await wait(func(): return game.droids[0] != first and game.droids[0].health > 0.0, 12.0), "and it comes back")
		check(game.squad.droids[0] == game.droids[0], "the squad knows the new one")
		check(game.droids[0].role == class_id and game.droids[0].pair_id == pair_id, "host respawn preserves role and pair")
		check(wears_role(game.droids[0]), "and the sniper body")
		var me = game.player
		me.take_damage(999.0)
		check(await wait(func(): return net.score[1] >= 1), "our death scores for the droids (%s)" % [net.score])
		check(await wait(func(): return me.alive, 8.0), "and we respawn")
		await wait(func(): return false, 3.0)
	else:
		check(await wait(func(): return first.health <= 0.0), "the droid falls here too")
		check(await wait(func(): return game.droids[0].health > 0.0, 12.0), "and returns here too")
		check(net.score[0] >= 1, "score arrived (%s)" % [net.score])
		check(game.droids[0].role == class_id and game.droids[0].pair_id == pair_id, "joiner respawn preserves role and pair")
		check(wears_role(game.droids[0]), "and the sniper body")
		await wait(func(): return false, 6.0)

## Host droid or joining player's copy, the body comes from the role alone.
func wears_role(d) -> bool:
	var Droid = load("res://scripts/droid.gd")
	var MK = load("res://scripts/meshkit.gd")
	for pair in [["chest", d._chest], ["head", d._head], ["thigh", d._legs[0]], ["fore", d._fore[0]], ["eye", d._eye]]:
		var i: int = d._meshes.find(pair[1])
		var mesh = d._full[i] if i >= 0 else pair[1].mesh
		if mesh == null or mesh != MK.cached(Droid.body_key(pair[0], d.role)):
			return false
	return d.role == Droid.Role.STANDARD or d._full[d._meshes.find(d._chest)] != MK.cached("droid/chest")

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	net = root.get_node("Net")
	var args := OS.get_cmdline_user_args()
	role = args[0]
	var mode: String = args[1]
	root.get_node("Settings").values.name = role
	if role == "host":
		check(net.host(), "hosting")
		check(await wait(func(): return net.players.size() == 2), "the other player joined")
		net.set_options("tehran", mode)
		if mode == "tdm":
			check(await wait(func(): return net.count(0) == 2), "they can move to our team")
			check(net.blocker() != "", "no start with an empty team")
			check(await wait(func(): return net.count(1) == 1), "and back to the other")
		await wait(func(): return false, 0.5)
		net.start_match()
	else:
		await wait(func(): return false, 1.0)
		net.browse(true)
		check(await wait(func(): return not net.rooms.is_empty(), 8.0), "the room shows up in the list")
		if net.rooms.is_empty():
			net.join("127.0.0.1")
		else:
			var address: String = net.rooms.keys()[0]
			print("ROOM ", address, " ", net.rooms[address])
			check(net.rooms.size() == 1, "listed once")
			net.join(address)
		if mode == "tdm":
			check(await wait(func(): return net.players.size() == 2), "in the lobby")
			net.join_team(0)
			await wait(func(): return false, 1.0)
			net.join_team(1)
	check(await wait(func(): return net.in_match and is_instance_valid(net.game)), "the match loaded")
	var game = net.game
	if mode == "coop":
		await coop(game)
		print("FAILURES: %d" % fails)
		quit()
		return
	if mode == "bots":
		await bots(game)
		print("FAILURES: %d" % fails)
		quit()
		return
	check(game.droids.is_empty(), "no droids online")
	check(net.team_of(net.my_id()) == (0 if role == "host" else 1), "teams are split")
	check(await wait(func(): return game.avatars.size() == 1), "the other player is visible")
	var them = game.avatars.values()[0]
	check(them.team != net.team_of(net.my_id()) and not them.friend, "as an enemy")
	check(them.global_position.distance_to(game.player.global_position) > 15.0, "teams start apart (%.0f m)" % them.global_position.distance_to(game.player.global_position))
	var kits: Array = game.pickups.map(func(p): return str(p[1].position.snapped(Vector3.ONE * 0.01)))
	print("KITS ", ",".join(PackedStringArray(kits)).md5_text())
	var wall = game._walls.filter(func(w): return w.kind == "drywall")[0]
	var before: int = wall.cells.count(1)
	await wait(func(): return false, 1.0)
	if role == "host":
		wall.damage(wall.to_global(Vector3(0, 1.2, 0)), 0.4)
		check(wall.cells.count(1) < before, "a shot holes the wall")
		await wait(func(): return false, 1.0)
		for i in 8:
			them.take_hit(24.0, them.global_position + Vector3.UP, Vector3.FORWARD)
		check(await wait(func(): return net.score[0] >= 1), "the kill scores for blue (%s)" % [net.score])
		if mode == "tdm":
			check(await wait(func(): return game.avatars.size() == 1 and game.avatars.values()[0].health > 0.0), "they respawn")
		else:
			check(await wait(func(): return net.players.values().all(func(p): return p.alive)), "a new round starts")
		await wait(func(): return false, 2.0)
		if mode == "tdm":
			net.kick(net.players.keys().filter(func(id): return id != 1)[0])
			check(net.players.size() == 1, "the host can kick")
			await wait(func(): return false, 2.0)
	else:
		check(await wait(func(): return wall.cells.count(1) < before), "their hole shows here too")
		check(await wait(func(): return not game.player.alive), "enough hits put us down")
		check(await wait(func(): return game.player.alive and game.player.health == 100.0), "and we come back")
		check(net.score[0] == 1, "score arrived (%s)" % [net.score])
		if mode == "tdm":
			check(await wait(func(): return not net.active and net.status.contains("removed")), "we are told we were removed (%s)" % net.status)
		await wait(func(): return false, 3.0)
	print("FAILURES: %d" % fails)
	quit()
