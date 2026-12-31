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
		await wait(func(): return false, 0.5)
		net.start_match()
	else:
		await wait(func(): return false, 1.0)
		net.join("127.0.0.1")
	check(await wait(func(): return net.in_match and is_instance_valid(net.game)), "the match loaded")
	var game = net.game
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
	else:
		check(await wait(func(): return wall.cells.count(1) < before), "their hole shows here too")
		check(await wait(func(): return not game.player.alive), "enough hits put us down")
		check(await wait(func(): return game.player.alive and game.player.health == 100.0), "and we come back")
		check(net.score[0] == 1, "score arrived (%s)" % [net.score])
		await wait(func(): return false, 3.0)
	print("FAILURES: %d" % fails)
	quit()
