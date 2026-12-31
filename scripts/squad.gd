extends RefCounted
## Shared knowledge and tactics. On first contact the nearby droids split up: one keeps the
## angle, two come round from opposite sides, two cover the last sighting and the rest close in.
## They remember where fights happened, check those places again and flush hidden players.

const RADIO := 18.0
const NOISE_CAP := 3  # in a crowd, only the closest few go to look at a noise
const RADIO_CAP := 4  # and only this many are called in on a sighting
const SHOOTERS := 4  # most that may fire at once when there is a crowd
const Grenade := preload("res://scripts/grenade.gd")

var droids: Array = []
var targets: Array = []  # co-op: every player, on the host
var nav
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
	if not fresh:
		return
	_remember(last_known)
	_next_grenade = maxf(_next_grenade, Fx.clock + 6.0)
	var near: Array = droids.filter(func(d): return d != spotter and d.health > 0.0 and not d.sees and d.global_position.distance_to(spotter.global_position) <= (RADIO if crowd() else 16.0))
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
		if d != victim and d.health > 0.0 and d.state == d.S.PATROL and d.global_position.distance_to(victim.global_position) < 10.0:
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
		if _firing[k] < Fx.clock or k.health <= 0.0:
			_firing.erase(k)
	if not _firing.has(d) and _firing.size() >= SHOOTERS:
		return false
	_firing[d] = Fx.clock + 1.0
	return true

## When you have ducked out of sight, one droid lobs a grenade after you. Big fights only.
func flush(d) -> void:
	var hidden := Fx.clock - last_seen_at
	if not crowd() or Fx.clock < _next_grenade or hidden < 3.0 or hidden > 8.0:
		return
	var from: Vector3 = d.head()
	var to := last_known + Vector3.UP * 0.2
	var reach := from.distance_to(to)
	if reach < 6.0 or reach > 14.0:
		return
	# The throw has to clear walls and ceilings: check up, over and down.
	var top := (from + to) * 0.5 + Vector3.UP * 2.2
	var space: PhysicsDirectSpaceState3D = d.get_world_3d().direct_space_state
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(from, top, 1)).is_empty():
		return
	_next_grenade = Fx.clock + 18.0
	var g := Grenade.new()
	g.fuse = 2.4
	d.get_parent().add_child(g)
	g.global_position = from
	var air := clampf(reach / 9.0, 0.8, 1.5)
	g.linear_velocity = (to - from) / air + Vector3.UP * 0.5 * 9.8 * air
	g.hostile = true
	Net.grenade(from, g.linear_velocity)
	Fx.play("chirp", from, 2.0)
