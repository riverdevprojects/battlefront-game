extends RefCounted
## Shared knowledge and tactics. On first contact the nearby droids split up: one keeps the
## angle, two come round from opposite sides, two cover the last sighting and the rest close in.
## They remember where fights happened, check those places again and flush hidden players.

const RADIO := 18.0
const NOISE_CAP := 3  # in a crowd, only the closest few go to look at a noise
const RADIO_CAP := 4  # and only this many are called in on a sighting
const SHOOTERS := 4  # most that may fire at once when there is a crowd
const Droid := preload("res://scripts/droid.gd")
const Grenade := preload("res://scripts/grenade.gd")

var droids: Array = []
var targets: Array = []  # co-op: every player, on the host
var nav
var specialists := false
var last_known := Vector3.ZERO
var last_seen_at := -100.0
var hot_spots: Array[Vector3] = []
var _firing := {}  # droid -> time its turn ends
var _next_grenade := 0.0
var _next_rush := 0.0

## Crowd rules (longer radio, taking turns to fire, grenades) only apply to big maps, so the
## temple and the ramen bar keep the difficulty they had.
func crowd() -> bool:
	return droids.size() > 8

## Only one droid at a time charges you while you reload.
func may_rush() -> bool:
	if Fx.clock < _next_rush:
		return false
	_next_rush = Fx.clock + 6.0
	return true

func has_contact() -> bool:
	return Fx.clock - last_seen_at < 8.0

func report(pos: Vector3, spotter) -> void:
	var fresh := not has_contact()
	last_known = nav.ground(pos)
	last_seen_at = Fx.clock
	if spotter.role != Droid.Role.STANDARD:
		spotter.note_contact(last_known)
		for d in droids:
			if d != spotter and d.health > 0.0 and d.pair_id == spotter.pair_id and d.global_position.distance_to(spotter.global_position) <= RADIO + 4.0 and not (d.sees and d.awareness >= 1.0):
				d.note_contact(last_known)
	if not fresh:
		return
	_remember(last_known)
	var near: Array = droids.filter(func(d): return d != spotter and d.role == Droid.Role.STANDARD and d.health > 0.0 and not d.sees and d.global_position.distance_to(spotter.global_position) <= (RADIO if crowd() else 16.0))
	near.sort_custom(func(a, b): return a.global_position.distance_to(last_known) < b.global_position.distance_to(last_known))
	if crowd():
		near = near.slice(0, RADIO_CAP)
	var line: Vector3 = last_known - spotter.global_position
	var side := Vector3(-line.z, 0, line.x).normalized()
	var flankers := 0
	var holders := 0
	for d in near:
		if flankers < 2:
			# One goes left, the other right.
			d.set_state(d.S.FLANK)
			d.go(last_known, _round_the_side(d.global_position, side * (1.0 if flankers == 0 else -1.0), spotter.global_position))
			flankers += 1
		elif holders < 2:
			var spot: Vector3 = d.find_cover(true)
			d.set_state(d.S.COVER)
			d.go(spot if spot != Vector3.INF else last_known)
			holders += 1
		else:
			d.set_state(d.S.INVESTIGATE)
			var around := last_known + Vector3(randf_range(3.0, 6.0), 0, 0).rotated(Vector3.UP, randf() * TAU)
			d.go(around if nav.walkable(around) else last_known)

func _round_the_side(from: Vector3, side: Vector3, pinned_from: Vector3) -> PackedVector3Array:
	for reach in [8.0, 5.0, 3.0]:
		var via: Vector3 = last_known + side * reach
		if nav.walkable(via):
			var out: PackedVector3Array = nav.path(from, via)
			out.append_array(nav.path(via, last_known))
			return out
	return nav.flank_path(from, last_known, pinned_from)

func _remember(p: Vector3) -> void:
	for spot in hot_spots:
		if spot.distance_to(p) < 5.0:
			return
	hot_spots.append(p)
	if hot_spots.size() > 6:
		hot_spots.pop_front()

## A patrol sometimes goes to look where you were found before.
func old_haunt(from: Vector3) -> Vector3:
	for spot in hot_spots:
		if spot.distance_to(from) < 20.0 and randf() < (0.08 if crowd() else 0.25):
			return spot
	return Vector3.INF

## A droid went down: friends nearby turn out to look where the shot came from.
func fallen(victim, dir: Vector3) -> void:
	var source: Vector3 = nav.ground(victim.global_position - Vector3(dir.x, 0, dir.z).normalized() * 8.0)
	var sent := 0
	for d in droids:
		if d != victim and d.role in [Droid.Role.STANDARD, Droid.Role.LIGHT] and d.health > 0.0 and d.state == d.S.PATROL and d.global_position.distance_to(victim.global_position) < 10.0:
			if crowd() and sent >= 2:
				break
			sent += 1
			d.set_state(d.S.INVESTIGATE)
			d.go(source if nav.walkable(source) else nav.ground(victim.global_position))

## In a crowd a noise only draws the droids closest to it, so it never pulls a whole block.
func may_hear(d, pos: Vector3) -> bool:
	if not crowd():
		return true
	var mine: float = d.global_position.distance_to(pos)
	var closer := 0
	for o in droids:
		if o != d and o.health > 0.0 and o.global_position.distance_to(pos) < mine:
			closer += 1
	return closer < NOISE_CAP

func may_fire(d) -> bool:
	if not crowd():
		return true
	for k in _firing.keys():
		if not is_instance_valid(k) or _firing[k] < Fx.clock or k.health <= 0.0:
			_firing.erase(k)
	if not _firing.has(d) and _firing.size() >= SHOOTERS:
		return false
	_firing[d] = Fx.clock + 1.0
	return true

const LOB_MIN := 4.5
const LOB_MAX := 17.0
const LEASH := 7.0   # how far a bomber strays from its post to find a throw
# A lob lands at 9 to 12 m/s and would roll and hop several metres before a long fuse ran out.
# Going off just after landing keeps the blast on the sighting.
const AFTER_LANDING := 0.2

## A bomber uses its pair's last confirmed location, not the hidden player's live position.
func flush(d) -> bool:
	if not specialists or d.role != Droid.Role.BOMBER or Fx.clock < _next_grenade:
		return false
	var hidden: float = Fx.clock - d.contact_at
	if d.sees or hidden < 1.1 or hidden > 7.5:
		return false
	var from: Vector3 = d.head() + d.facing * 0.16
	var to: Vector3 = d.contact_pos + Vector3.UP * 0.26
	var arc := lob(d.get_world_3d().direct_space_state, from, to)
	if arc.is_empty():
		return false
	_next_grenade = Fx.clock + 4.8
	var g := Grenade.new()
	g.fuse = arc[1] + AFTER_LANDING
	g.hostile = true
	# The level root keeps running under the briefing and pause menu; the lob must not.
	g.process_mode = Node.PROCESS_MODE_PAUSABLE
	d.get_parent().add_child(g)
	g.global_position = from
	g.linear_velocity = arc[0]
	Net.grenade(from, arc[0], g.fuse)
	Fx.play("chirp", from, 2.0)
	return true

## [launch velocity, flight time] of a lob from `from` that lands on `to`: a low in-game arc
## before a high one. Empty when out of throwing range or something solid is in the way of both.
func lob(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Array:
	var reach := from.distance_to(to)
	if reach < LOB_MIN or reach > LOB_MAX:
		return []
	var gravity := Vector3.DOWN * float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	for air in [clampf(reach / 12.0, 0.65, 1.35), clampf(reach / 9.0, 0.95, 1.7)]:
		var travel: Vector3 = (to - from) / air - gravity * (0.5 * air)
		var prev := from
		var blocked := false
		for i in range(1, 13):
			var t: float = air * i / 12.0
			var next := from + travel * t + gravity * (0.5 * t * t)
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(prev, next, 1)).is_empty():
				blocked = true
				break
			prev = next
		if not blocked:
			return [travel, air]
	return []

## Where a lob from a droid standing at p would leave its hand, aimed at `to`.
static func hand_at(p: Vector3, to: Vector3) -> Vector3:
	var flat := Vector3(to.x - p.x, 0, to.z - p.z)
	return p + Vector3.UP * 1.68 + (flat.normalized() * 0.16 if flat.length_squared() > 0.0001 else Vector3.ZERO)

## Whether the bomber has an arc to its pair's sighting from where it stands, cooldown aside.
func can_lob(d) -> bool:
	var to: Vector3 = d.contact_pos + Vector3.UP * 0.26
	return not lob(d.get_world_3d().direct_space_state, hand_at(d.global_position, to), to).is_empty()

## The nearest spot on the bomber's own floor, within LEASH of its post and reachable, that has a
## clear lob to its pair's sighting. Fixed candidates, no randomness. Vector3.INF if there is none.
func throw_spot(d) -> Vector3:
	var space: PhysicsDirectSpaceState3D = d.get_world_3d().direct_space_state
	var to: Vector3 = d.contact_pos + Vector3.UP * 0.26
	var here: Vector3 = d.global_position
	var post: Vector3 = d.post
	var spots: Array = []
	for p in d.patrol:
		spots.append(p)
	for ring in [2.0, 4.0, 6.0]:
		for i in 8:
			spots.append(post + Vector3(ring, 0, 0).rotated(Vector3.UP, i * TAU / 8.0))
	spots.sort_custom(func(a, b): return a.distance_squared_to(here) < b.distance_squared_to(here))
	for p: Vector3 in spots:
		if p.distance_to(here) < 0.75 or p.distance_to(post) > LEASH or absf(p.y - post.y) > 0.35 or not nav.walkable(p):
			continue
		if lob(space, hand_at(p, to), to).is_empty():
			continue
		var route: PackedVector3Array = nav.path(here, p)
		if route.is_empty() or route[route.size() - 1].distance_to(p) > 0.6 or not Array(route).all(func(q): return absf(q.y - post.y) < 0.35):
			continue
		return p
	return Vector3.INF
