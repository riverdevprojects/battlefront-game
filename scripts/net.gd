extends Node
## Autoload: online team play. One player hosts, the others join by address. Everyone moves
## and takes damage on their own machine; the host keeps the roster, the score and the rounds.

signal changed

const Screens := preload("res://scripts/screens.gd")

const PORT := 24565
const BEACON_PORT := 24566  # hosts announce their room here on the local network
const VERSION := 7  # bump when two copies would no longer understand each other
const BOT_KILLS := 25
const TEAMS := ["BLUE", "ORANGE"]
const COLOURS := [Color(0.25, 0.6, 1.0), Color(1.0, 0.55, 0.1)]
const MODES := {"tdm": "Team vs Team", "duel": "1v1 Duel", "elim": "Elimination rounds", "bots": "Team vs Bots", "coop": "Co-op clear-out"}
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
var _resume := Callable()  # host: the next round or match, held while a team is empty
var _match_id := 0
var _droid_send := 0.0
var rooms := {}  # address -> what that host last announced, for the room list
var _beacon: PacketPeerUDP
var _listen: PacketPeerUDP
var _banned: Array = []  # addresses the host has removed from this room
var _beacon_wait := 0.0
var _hunt := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_disconnected.connect(_on_left)
	multiplayer.connected_to_server.connect(func(): _hello.rpc_id(1, Settings.get_value("name"), VERSION))
	multiplayer.connection_failed.connect(func(): leave("Could not connect. Check the address, and that the host is waiting."))
	multiplayer.server_disconnected.connect(func(): _drop("The host left."))

func host(port := PORT) -> bool:
	leave("")
	_banned = []
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(port, 15) != OK:
		status = "Could not host: is a game already running on this computer?"
		changed.emit()
		return false
	multiplayer.multiplayer_peer = peer
	active = true
	players = {1: _entry(Settings.get_value("name"), 0)}
	status = "Waiting for players"
	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	_beacon_wait = 0.0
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
	_beacon = null
	in_match = false
	game = null
	players = {}
	score = [0, 0]
	wall_log = []
	taken = []
	banner_time = 0.0
	status = why
	_resume = Callable()
	_match_id += 1
	changed.emit()

func _drop(why: String) -> void:
	var was_playing := in_match
	leave(why)
	if was_playing:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		Screens.go(get_tree(), "res://menu.tscn", "BATTLEFRONT", "Back to the menu...")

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

## Droids are in the match: the host runs them and everyone is on one side.
func vs_droids() -> bool:
	return mode == "coop" or mode == "bots"

# --- finding rooms on the local network ----------------------------------------------------

## Start or stop listening for rooms. Only the multiplayer page needs it.
func browse(on: bool) -> void:
	if not on:
		_listen = null
		rooms = {}
	elif _listen == null:
		_listen = PacketPeerUDP.new()
		if _listen.bind(BEACON_PORT) != OK:
			_listen = null

func _announce() -> void:
	var data := JSON.stringify({"game": "battlefront", "v": VERSION, "name": players[1].name, "mode": mode,
		"map": map, "players": players.size(), "playing": in_match}).to_utf8_buffer()
	var to := ["255.255.255.255", "127.0.0.1"]
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			to.append(a.get_slice(".", 0) + "." + a.get_slice(".", 1) + "." + a.get_slice(".", 2) + ".255")
	for address in to:
		_beacon.set_dest_address(address, BEACON_PORT)
		_beacon.put_packet(data)

func _hear() -> void:
	var changed_rooms := false
	var now := Time.get_ticks_msec()
	while _listen.get_available_packet_count() > 0:
		var packet := _listen.get_packet()
		var from := _listen.get_packet_ip()
		var info = JSON.parse_string(packet.get_string_from_utf8()) if packet.size() < 600 else null
		if not (info is Dictionary and info.get("game") == "battlefront" and MODES.has(info.get("mode"))):
			continue
		var room := {"name": str(info.get("name", "Player")).left(16), "mode": info.mode, "map": str(info.get("map", "")),
			"players": int(info.get("players", 1)), "playing": bool(info.get("playing", false)), "v": int(info.get("v", 0))}
		# One machine can answer on several addresses: keep one row, on the network address.
		var twin := ""
		for other in rooms:
			if other != from and rooms[other].name == room.name and rooms[other].mode == room.mode and (other == "127.0.0.1" or from == "127.0.0.1"):
				twin = other
		if twin != "" and from == "127.0.0.1":
			rooms[twin].seen = now
			continue
		rooms.erase(twin)
		var known: Dictionary = rooms.get(from, {}).duplicate()
		known.erase("seen")
		if known != room:
			changed_rooms = true
		room["seen"] = now
		rooms[from] = room
	for address in rooms.keys():
		if now - rooms[address].seen > 3500:
			rooms.erase(address)
			changed_rooms = true
	if changed_rooms:
		changed.emit()

func _process(delta: float) -> void:
	if _listen != null and not active:
		_hear()
	if _beacon != null and is_host():
		_beacon_wait -= delta
		if _beacon_wait <= 0.0:
			_beacon_wait = 1.0
			_announce()

# --- kicking -----------------------------------------------------------------------------

## The host removes a player.
func kick(id: int) -> void:
	if not is_host() or id == 1 or not players.has(id):
		return
	say("%s was removed by the host" % players[id].name)
	_banned.append(_address(id))
	_turn_away(id, "The host removed you from the game.")

func _address(id: int) -> String:
	var peer = multiplayer.multiplayer_peer
	return peer.get_peer(id).get_remote_address() if peer is ENetMultiplayerPeer and id in multiplayer.get_peers() else ""

func _turn_away(id: int, why: String) -> void:
	_kicked.rpc_id(id, why)
	get_tree().create_timer(0.5).timeout.connect(func():
		if is_host() and id in multiplayer.get_peers():
			multiplayer.multiplayer_peer.disconnect_peer(id))
	if players.has(id):
		players.erase(id)
		_gone.rpc(id)
		if is_instance_valid(game):
			game.drop_avatar(id, false)
		_share()
		_check_round()

@rpc("authority", "reliable")
func _kicked(why: String) -> void:
	_drop(why)

# --- lobby -------------------------------------------------------------------------------

@rpc("any_peer", "reliable")
func _hello(who: String, version := 0) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if version != VERSION:
		_turn_away(id, "That host has a different version of the game. Update both copies.")
		return
	if _address(id) in _banned:
		_turn_away(id, "The host removed you from that room.")
		return
	if mode == "duel" and players.size() >= 2:
		_turn_away(id, "That 1v1 is already full.")
		return
	players[id] = _entry(who, 0 if vs_droids() or count(0) <= count(1) else 1)
	if in_match and mode in ["elim", "duel"]:
		players[id].alive = false  # join at the next round
	_share()
	if in_match:
		_start.rpc_id(id, map, mode, match_seed, players, score, wall_log, taken)
		_try_resume()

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
				p.team = 0 if vs_droids() else i % 2
				i += 1
		_share()

## Pick a side in the lobby. Either player may join either team.
func join_team(team: int) -> void:
	if multiplayer.is_server():
		_switch(1, team)
	else:
		_ask_switch.rpc_id(1, team)

@rpc("any_peer", "reliable")
func _ask_switch(team: int) -> void:
	if multiplayer.is_server():
		_switch(multiplayer.get_remote_sender_id(), team)

func _switch(id: int, team: int) -> void:
	if not in_match and not vs_droids() and players.has(id) and team in [0, 1]:
		players[id].team = team
		_share()

## Why the match cannot start yet, or "" when it can.
func blocker() -> String:
	if vs_droids():
		return ""
	if mode == "duel" and players.size() != 2:
		return "A 1v1 needs exactly two players."
	if count(0) == 0 or count(1) == 0:
		return "Put at least one player on each team, or pick Team vs Bots."
	return ""

func start_match() -> void:
	if not is_host():
		return
	if blocker() != "":
		status = blocker()
		changed.emit()
		return
	score = [0, 0]
	wall_log = []
	taken = []
	_round_over = false
	_resume = Callable()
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
	Screens.go(get_tree(), "res://main.tscn", "MATCH STARTING", "%s. Building the map..." % MODES[md])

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
	if vs_droids() and multiplayer.is_server():
		if mode == "bots":
			_hunt -= delta
			if _hunt <= 0.0:
				_hunt = 2.0
				game.hunt()
		_droid_send -= delta
		if _droid_send <= 0.0:
			_droid_send = 1.0 / 15.0
			_droids.rpc(game.droid_snapshot())
			if mode == "coop":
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
		if game.avatars.has(from):
			game.player.hit_from(game.avatars[from].global_position)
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
		if killer == my_id() and is_instance_valid(game):
			game.player.confirm_kill()
		say("%s took out %s" % [players[killer].name, players[victim].name])
	else:
		say("%s went down" % players[victim].name)
	if is_instance_valid(game):
		game.drop_avatar(victim)
	if not multiplayer.is_server():
		return
	if mode == "coop":
		_coop_down(victim)
	elif mode == "bots":
		bot_scored(1)
		if not _round_over:
			_later(4.0, func(): _respawn_one(victim))
	elif mode == "tdm":
		if _round_over:
			_share()   # already won: kills before the restart no longer count
			return
		if by_enemy:
			score[team_of(killer)] += 1
		_share()
		if score.max() >= KILLS_TO_WIN:
			_finish()
		else:
			_later(3.0, func(): _respawn_one(victim))
	else:
		_check_round()

## Host only: end the elimination round once a side is wiped out or has quit. Runs on every
## death, leave and kick; _round_over makes sure a round is scored once.
func _check_round() -> void:
	if _round_over or not in_match or not multiplayer.is_server() or not mode in ["elim", "duel"]:
		return
	var left := [count(0), count(1)]
	if left[0] == 0 and left[1] == 0:
		return  # nobody to award it to
	var up := [count(0, true), count(1, true)]
	var winner := -1
	var why := ""
	if left[0] == 0 or left[1] == 0:
		winner = 0 if left[0] > 0 else 1   # the other team quit: no one is left to fight
		why = ": %s left" % TEAMS[1 - winner]
	elif up[0] > 0 and up[1] > 0:
		return
	elif up[0] + up[1] > 0:
		winner = 0 if up[0] > 0 else 1
	_round_over = true
	if winner >= 0:
		score[winner] += 1
		_say.rpc("%s wins the round%s" % [TEAMS[winner], why])
	_share()
	if score.max() >= ROUNDS_TO_WIN:
		_finish()
	else:
		_later(4.0, _next_round)

## Host: everyone back up for the next elimination round, once both teams have someone.
func _next_round() -> void:
	if blocker() != "":
		_wait_for_players(_next_round)
		return
	_round_over = false
	for id in players:
		_respawn_one(id)

func _finish() -> void:
	_round_over = true
	_share()
	_say.rpc("%s TEAM WINS  %d - %d" % [TEAMS[0 if score[0] > score[1] else 1], score[0], score[1]])
	_later(8.0, _restart)

## Host: the next match after a win. With a side empty, start_match would refuse and leave
## everyone in the finished one, so hold it until someone joins.
func _restart() -> void:
	if blocker() != "":
		_wait_for_players(_restart)
	else:
		start_match()

## A team is empty: no round can be played. Hold here (still _round_over, so no damage or
## score) until a joining player fills it in (_hello -> _try_resume).
func _wait_for_players(then: Callable) -> void:
	_resume = then
	_say.rpc("Waiting for a player on each team")

func _try_resume() -> void:
	if not in_match or not _resume.is_valid() or blocker() != "":
		return
	var then := _resume
	_resume = Callable()
	_say.rpc("New match in a moment" if then == _restart else "Next round in a moment")
	_later(4.0, then)   # time for the newcomer to load; `then` checks the teams again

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

## Team vs Bots: one point to our side (0) or to the droids (1).
func bot_scored(side: int) -> void:
	if not is_host() or mode != "bots" or not in_match or _round_over:
		return
	score[side] += 1
	_share()
	if score[side] >= BOT_KILLS:
		_round_over = true
		_say.rpc("%s  %d - %d" % ["YOUR TEAM WINS" if side == 0 else "THE DROIDS WIN", score[0], score[1]])
		_later(8.0, start_match)

## A droid destroyed in Team vs Bots comes back a few seconds later.
func bot_down(index: int) -> void:
	if not is_host() or mode != "bots":
		return
	bot_scored(0)
	_later(7.0, func():
		if not _round_over:
			_revive.rpc(index))

@rpc("authority", "call_local", "reliable")
func _revive(index: int) -> void:
	if is_instance_valid(game):
		game.revive_droid(index)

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

func droid_fired(from: Vector3, to: Vector3, sniper := false) -> void:
	if in_match and vs_droids():
		_droid_fired.rpc(from, to, sniper)

@rpc("authority", "unreliable")
func _droid_fired(from: Vector3, to: Vector3, sniper: bool) -> void:
	if is_instance_valid(game):
		Fx.droid_shot(from, to, sniper)
		# A bolt that ends on us: show which side it came from.
		if game.player.alive and to.distance_to(game.player.global_position + Vector3.UP) < 1.3:
			game.player.hit_from(from)

## A joining player made a noise: the droids on the host should hear it too.
func heard(pos: Vector3, loudness: float, kind: String) -> void:
	if in_match and vs_droids() and not multiplayer.is_server() and not applying:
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
	# _gone only reaches the others: take the body out of the host's own world too.
	if is_instance_valid(game):
		game.drop_avatar(id, false)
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

func grenade(pos: Vector3, vel: Vector3, fuse := 1.8) -> void:
	if in_match:
		_grenade.rpc(pos, vel, fuse)

@rpc("any_peer", "reliable")
func _grenade(pos: Vector3, vel: Vector3, fuse: float) -> void:
	if is_instance_valid(game):
		# Bomber lobs go off just after landing: shortest is 0.65 s of flight plus 0.2 s.
		game.show_grenade(pos, vel, clampf(fuse, 0.8, 2.5) if is_finite(fuse) else 1.8)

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
