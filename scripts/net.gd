extends Node
## Autoload: online team play. One player hosts, the others join by address. Everyone moves
## and takes damage on their own machine; the host keeps the roster, the score and the rounds.

signal changed

const PORT := 24565
const TEAMS := ["BLUE", "ORANGE"]
const COLOURS := [Color(0.25, 0.6, 1.0), Color(1.0, 0.55, 0.1)]
const MODES := {"tdm": "Team Deathmatch", "elim": "Elimination", "coop": "Co-op vs droids"}
const KILLS_TO_WIN := 30
const ROUNDS_TO_WIN := 5

var active := false
var players := {}  # id -> {name, team, kills, deaths, alive}
var map := "tehran"
var mode := "tdm"
var score := [0, 0]
var in_match := false
var status := ""
var banner := ""
var banner_time := 0.0
var game  # the running level, once loaded
var wall_log: Array = []
var taken: Array = []  # pickups already used
var match_seed := 1
var applying := false
var _send := 0.0
var _round_over := false
var _match_id := 0
var _droid_send := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_disconnected.connect(_on_left)
	multiplayer.connected_to_server.connect(func(): _hello.rpc_id(1, Settings.get_value("name")))
	multiplayer.connection_failed.connect(func(): leave("Could not connect. Check the address, and that the host is waiting."))
	multiplayer.server_disconnected.connect(func(): _drop("The host left."))

func host(port := PORT) -> bool:
	leave("")
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(port, 15) != OK:
		status = "Could not host: is a game already running on this computer?"
		changed.emit()
		return false
	multiplayer.multiplayer_peer = peer
	active = true
	players = {1: _entry(Settings.get_value("name"), 0)}
	status = "Waiting for players"
	changed.emit()
	return true

func join(address: String, port := PORT) -> bool:
	leave("")
	var peer := ENetMultiplayerPeer.new()
	if address.strip_edges() == "" or peer.create_client(address.strip_edges(), port) != OK:
		status = "Type the host's address first."
		changed.emit()
		return false
	multiplayer.multiplayer_peer = peer
	active = true
	status = "Connecting..."
	changed.emit()
	return true

func leave(why := "") -> void:
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	active = false
	in_match = false
	game = null
	players = {}
	score = [0, 0]
	wall_log = []
	taken = []
	banner_time = 0.0
	status = why
	_match_id += 1
	changed.emit()

func _drop(why: String) -> void:
	var was_playing := in_match
	leave(why)
	if was_playing:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().change_scene_to_file("res://menu.tscn")

func _entry(who: String, team: int) -> Dictionary:
	return {"name": who.left(16), "team": team, "kills": 0, "deaths": 0, "alive": true}

func my_id() -> int:
	return multiplayer.get_unique_id()

func is_host() -> bool:
	return active and multiplayer.is_server()

func team_of(id: int) -> int:
	return players[id].team if players.has(id) else 0

func count(team: int, only_alive := false) -> int:
	return players.values().filter(func(p): return p.team == team and (p.alive or not only_alive)).size()

# --- lobby -------------------------------------------------------------------------------

@rpc("any_peer", "reliable")
func _hello(who: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	players[id] = _entry(who, 0 if mode == "coop" or count(0) <= count(1) else 1)
	if in_match and mode == "elim":
		players[id].alive = false  # join at the next round
	_share()
	if in_match:
		_start.rpc_id(id, map, mode, match_seed, players, score, wall_log, taken)

func _share() -> void:
	_sync.rpc(players, map, mode, score)
	changed.emit()

@rpc("authority", "reliable")
func _sync(roster: Dictionary, m: String, md: String, sc: Array) -> void:
	players = roster
	map = m
	mode = md
	score = sc
	if not in_match:
		status = "Connected. Waiting for the host to start."
	changed.emit()

func set_options(m: String, md: String) -> void:
	if is_host():
		map = m
		if md != mode:
			mode = md
			var i := 0
			for p in players.values():
				p.team = 0 if md == "coop" else i % 2
				i += 1
		_share()

func switch_team() -> void:
	if multiplayer.is_server():
		_switch(1)
	else:
		_ask_switch.rpc_id(1)

@rpc("any_peer", "reliable")
func _ask_switch() -> void:
	if multiplayer.is_server():
		_switch(multiplayer.get_remote_sender_id())

func _switch(id: int) -> void:
	if not in_match and mode != "coop" and players.has(id):
		players[id].team = 1 - players[id].team
		_share()

func start_match() -> void:
	if not is_host():
		return
	score = [0, 0]
	wall_log = []
	taken = []
	_round_over = false
	_match_id += 1
	for p in players.values():
		p.kills = 0
		p.deaths = 0
		p.alive = true
	match_seed = randi()
	_start.rpc(map, mode, match_seed, players, score, [], [])
	_start(map, mode, match_seed, players, score, [], [])

@rpc("authority", "reliable")
func _start(m: String, md: String, sd: int, roster: Dictionary, sc: Array, walls: Array, used: Array) -> void:
	map = m
	mode = md
	match_seed = sd
	players = roster
	score = sc
	wall_log = walls.duplicate()
	taken = used.duplicate()
	in_match = true
	game = null
	load("res://scripts/main.gd").map = m
	get_tree().paused = false
	get_tree().change_scene_to_file("res://main.tscn")

# --- in the match ------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	banner_time = maxf(0.0, banner_time - delta)
	if not in_match or not is_instance_valid(game):
		return
	_send -= delta
	if _send <= 0.0:
		_send = 1.0 / 30.0
		var p = game.player
		if p.alive and players.has(my_id()) and players[my_id()].alive:
			_state.rpc(p.global_position, p.rotation.y, p.crouch)
	if mode == "coop" and multiplayer.is_server():
		_droid_send -= delta
		if _droid_send <= 0.0:
			_droid_send = 1.0 / 15.0
			_droids.rpc(game.droid_snapshot())
			_check_droids()

@rpc("any_peer", "unreliable_ordered")
func _state(pos: Vector3, yaw: float, crouch: float) -> void:
	if is_instance_valid(game):
		game.move_avatar(multiplayer.get_remote_sender_id(), pos, yaw, crouch)

func fired(sound: String, from: Vector3, to: Vector3) -> void:
	if in_match:
		_fired.rpc(sound, from, to)

@rpc("any_peer", "unreliable")
func _fired(sound: String, from: Vector3, to: Vector3) -> void:
	if is_instance_valid(game):
		Fx.play(sound, from, -2.0)
		Fx.tracer(from, to, COLOURS[team_of(multiplayer.get_remote_sender_id())])
		Fx.flash(from, Color(1.0, 0.7, 0.35), 2.0, 4.0, 0.07)

## Our shot or blast landed on someone. Their own machine takes the health off.
func hit(id: int, amount: float) -> void:
	if in_match and team_of(id) != team_of(my_id()) and not _round_over:
		_hurt.rpc_id(id, amount)

@rpc("any_peer", "reliable")
func _hurt(amount: float) -> void:
	var from := multiplayer.get_remote_sender_id()
	if is_instance_valid(game) and team_of(from) != team_of(my_id()) and game.player.alive:
		game.last_attacker = from
		game.player.take_damage(amount)

func i_died(killer: int) -> void:
	if in_match:
		_died.rpc(killer)

@rpc("any_peer", "call_local", "reliable")
func _died(killer: int) -> void:
	var victim := multiplayer.get_remote_sender_id()
	if victim == 0:
		victim = my_id()
	if not players.has(victim) or not players[victim].alive:
		return
	players[victim].alive = false
	players[victim].deaths += 1
	var by_enemy := players.has(killer) and team_of(killer) != team_of(victim)
	if by_enemy:
		players[killer].kills += 1
		say("%s took out %s" % [players[killer].name, players[victim].name])
	else:
		say("%s went down" % players[victim].name)
	if is_instance_valid(game):
		game.drop_avatar(victim)
	if not multiplayer.is_server():
		return
	if mode == "coop":
		_coop_down(victim)
	elif mode == "tdm":
		if by_enemy:
			score[team_of(killer)] += 1
		_share()
		if score.max() >= KILLS_TO_WIN:
			_finish()
		else:
			_later(3.0, func(): _respawn_one(victim))
	else:
		_check_round()

func _check_round() -> void:
	if _round_over or not in_match or mode != "elim" or count(0) == 0 or count(1) == 0:
		return
	var up := [count(0, true), count(1, true)]
	if up[0] > 0 and up[1] > 0:
		return
	_round_over = true
	if up[0] + up[1] > 0:
		var winner := 0 if up[0] > 0 else 1
		score[winner] += 1
		_say.rpc("%s wins the round" % TEAMS[winner])
	_share()
	if score.max() >= ROUNDS_TO_WIN:
		_finish()
	else:
		_later(4.0, func():
			_round_over = false
			for id in players:
				_respawn_one(id))

func _finish() -> void:
	_round_over = true
	_say.rpc("%s TEAM WINS  %d - %d" % [TEAMS[0 if score[0] > score[1] else 1], score[0], score[1]])
	_later(8.0, start_match)

# --- co-op: the host runs the droids ------------------------------------------------------

## Someone went down. They are back in 10 s while a teammate still stands.
func _coop_down(victim: int) -> void:
	_share()
	if _round_over:
		return
	if count(0, true) == 0:
		_round_over = true
		_say.rpc("The squad is down. Again in a moment...")
		_later(7.0, start_match)
	else:
		_later(10.0, func():
			if not _round_over:
				_respawn_one(victim))

func _check_droids() -> void:
	if not _round_over and not game.droids.is_empty() and game.droids_left() == 0:
		_round_over = true
		_say.rpc("AREA CLEAR. Well done, squad.")
		_later(9.0, start_match)

@rpc("authority", "unreliable_ordered")
func _droids(data: PackedFloat32Array) -> void:
	if is_instance_valid(game):
		game.apply_droids(data)

func droid_hit(index: int, damage: float, point: Vector3, dir: Vector3) -> void:
	if in_match:
		_droid_hit.rpc_id(1, index, damage, point, dir)

@rpc("any_peer", "reliable")
func _droid_hit(index: int, damage: float, point: Vector3, dir: Vector3) -> void:
	if multiplayer.is_server() and is_instance_valid(game) and index >= 0 and index < game.droids.size():
		game.droids[index].take_hit(damage, point, dir)

func droid_hurt(id: int, amount: float) -> void:
	if in_match and players.has(id) and players[id].alive:
		_droid_hurt.rpc_id(id, amount)

@rpc("authority", "reliable")
func _droid_hurt(amount: float) -> void:
	if is_instance_valid(game) and game.player.alive:
		game.last_attacker = 0
		game.player.take_damage(amount)

func droid_fired(from: Vector3, to: Vector3) -> void:
	if in_match and mode == "coop":
		_droid_fired.rpc(from, to)

@rpc("authority", "unreliable")
func _droid_fired(from: Vector3, to: Vector3) -> void:
	if is_instance_valid(game):
		Fx.tracer(from, to, Color(1.0, 0.2, 0.12))
		Fx.play("blaster", from, -3.0)
		Fx.flash(from, Color(1.0, 0.2, 0.1), 1.5, 3.0, 0.08)

## A joining player made a noise: the droids on the host should hear it too.
func heard(pos: Vector3, loudness: float, kind: String) -> void:
	if in_match and mode == "coop" and not multiplayer.is_server() and not applying:
		_heard.rpc_id(1, pos, loudness, kind)

@rpc("any_peer", "unreliable")
func _heard(pos: Vector3, loudness: float, kind: String) -> void:
	if multiplayer.is_server() and is_instance_valid(game):
		Fx.noise.emit(pos, loudness, kind)

## Run on the host after a pause, unless the match has changed meanwhile.
func _later(seconds: float, what: Callable) -> void:
	var id := _match_id
	get_tree().create_timer(seconds).timeout.connect(func():
		if id == _match_id and in_match:
			what.call())

func _respawn_one(id: int) -> void:
	if players.has(id):
		_respawn.rpc(id)

@rpc("authority", "call_local", "reliable")
func _respawn(id: int) -> void:
	if not players.has(id):
		return
	players[id].alive = true
	if is_instance_valid(game):
		if id == my_id():
			game.respawn()
		else:
			game.drop_avatar(id, false)

@rpc("authority", "call_local", "reliable")
func _say(text: String) -> void:
	say(text)

func say(text: String) -> void:
	banner = text
	banner_time = 3.5

func _on_left(id: int) -> void:
	if not multiplayer.is_server() or not players.has(id):
		return
	say("%s left" % players[id].name)
	players.erase(id)
	_gone.rpc(id)
	_share()
	_check_round()

@rpc("authority", "reliable")
func _gone(id: int) -> void:
	players.erase(id)
	if is_instance_valid(game):
		game.drop_avatar(id, false)

# --- shared world: walls, grenades, pickups ----------------------------------------------

func wall_changed(wall: Node, breach: bool, pos: Vector3, radius: float) -> void:
	if not in_match or applying or not is_instance_valid(game):
		return
	var op := [wall.get_meta("net_id", -1), breach, pos, radius]
	wall_log.append(op)
	_wall.rpc(op)

@rpc("any_peer", "reliable")
func _wall(op: Array) -> void:
	wall_log.append(op)
	if is_instance_valid(game):
		game.apply_wall(op)

func grenade(pos: Vector3, vel: Vector3) -> void:
	if in_match:
		_grenade.rpc(pos, vel)

@rpc("any_peer", "reliable")
func _grenade(pos: Vector3, vel: Vector3) -> void:
	if is_instance_valid(game):
		game.show_grenade(pos, vel)

func charge_blew(pos: Vector3) -> void:
	if in_match:
		_charge.rpc(pos)

@rpc("any_peer", "reliable")
func _charge(pos: Vector3) -> void:
	if is_instance_valid(game):
		preload("res://scripts/grenade.gd").explode(game, pos, 2.4, 0.0, false)

func took(index: int) -> void:
	if in_match:
		taken.append(index)
		_took.rpc(index)

@rpc("any_peer", "reliable")
func _took(index: int) -> void:
	taken.append(index)
	if is_instance_valid(game):
		game.remove_pickup(index)
