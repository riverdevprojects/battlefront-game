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
	Droid = load("res://scripts/droid.gd")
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
	await bodies(game, r)
	var kept: Array = [bomber.post, bomber.patrol]
	await lob_in_streets(game, bomber, fx)
	bomber.post = kept[0]
	bomber.patrol = kept[1]
	report_posts(game, r)
	for bot in droids:
		if bot.role == r.SNIPER and bot.health > 0.0:
			check(absf(bot.global_position.y - bot.post.y) < 0.4, "sniper at %s still holds its roof" % bot.post)
	print("FAILURES: %d" % fails)
	quit(1 if fails else 0)

const MK := preload("res://scripts/meshkit.gd")
var Droid: GDScript  # loaded after autoloads exist
const BODY := ["pelvis", "spine", "chest", "neck", "head", "eye", "thigh", "shin", "foot", "upper", "fore"]

## The full-detail mesh on one bone (a far droid in a crowd draws a merged copy instead).
func full_mesh(bot, node: MeshInstance3D) -> Mesh:
	var i: int = bot._meshes.find(node)
	return bot._full[i] if i >= 0 else node.mesh

func wears_role(bot) -> bool:
	var nodes := {"pelvis": bot._hips, "spine": bot._spine, "chest": bot._chest, "neck": bot._neck, "head": bot._head, "eye": bot._eye,
		"thigh": bot._legs[0], "shin": bot._shins[1], "foot": bot._feet[0], "upper": bot._upper[1], "fore": bot._fore[0]}
	for part in nodes:
		var want := MK.cached(Droid.body_key(part, bot.role))
		if want == null or full_mesh(bot, nodes[part]) != want:
			return false
	return true

## A droid at rest, frozen: no thinking, no walking, idle clock at zero.
func probe(game, role: int, at: Vector3):
	var d = Droid.new()
	d.role = role
	d.process_mode = Node.PROCESS_MODE_DISABLED
	d.nav = game.nav
	d.squad = game.squad
	d.player = game.player
	d.position = at
	game.add_child(d)
	d._idle = 0.0
	d._animate(0.0)
	return d

## The four specialists differ by outline on the same skeleton, pose and hit capsule.
func bodies(game, r: Dictionary) -> void:
	check(game.droids.all(func(bot): return wears_role(bot)), "every Tehran droid wears its own role's body (stock droids the stock one)")
	var probes := {}
	for role in [r.STANDARD, r.SNIPER, r.HEAVY, r.LIGHT, r.BOMBER]:
		probes[role] = probe(game, role, Vector3(4.0 + role * 3.0, 40.0, 4.0))
	var std = probes[r.STANDARD]
	var body := {}
	var chest := {}
	for role in probes:
		var p = probes[role]
		body[role] = p.silhouette_bounds()
		chest[role] = MK.cached(Droid.body_key("chest", role)).get_aabb()
		print("INFO  role %d  body w %.3f d %.3f top %.3f   chest w %.3f d %.3f" % [role, body[role].size.x, body[role].size.z, body[role].end.y, chest[role].size.x, chest[role].size.z])
		var shapes: Array = p.find_children("*", "CollisionShape3D", false, false)
		var cap = shapes[0].shape if shapes.size() == 1 else null
		check(cap is CapsuleShape3D and is_equal_approx(cap.radius, 0.28) and is_equal_approx(cap.height, 1.8) and is_equal_approx(shapes[0].position.y, 0.9), "role %d keeps the stock hit capsule" % role)
		check(body[role].end.y <= 1.84, "role %d stays inside the capsule's height (top %.2f)" % [role, body[role].end.y])
		if role == r.STANDARD:
			continue
		check(BODY.all(func(part): return MK.cached(Droid.body_key(part, role)) != MK.cached(Droid.body_key(part, r.STANDARD))), "role %d has its own body parts" % role)
		var same: bool = p._hips.transform.is_equal_approx(std._hips.transform) and p._head.transform.is_equal_approx(std._head.transform) \
			and p._gun.transform.is_equal_approx(std._gun.transform) and p._gun_tip.position.y == std._gun_tip.position.y
		for i in 2:
			same = same and p._hands[i].transform.is_equal_approx(std._hands[i].transform) and p._feet[i].transform.is_equal_approx(std._feet[i].transform) \
				and p._upper[i].transform.is_equal_approx(std._upper[i].transform) and p._shins[i].transform.is_equal_approx(std._shins[i].transform)
		check(same, "role %d keeps the stock joints, pose and grips" % role)
	var top := func(role): return body[role].end.y
	check(chest[r.HEAVY].size.x >= chest[r.STANDARD].size.x + 0.06, "heavy shoulders are wider than stock")
	check(chest[r.SNIPER].size.x <= chest[r.STANDARD].size.x - 0.08 and body[r.SNIPER].size.x <= body[r.STANDARD].size.x - 0.025, "sniper is narrow")
	check([r.HEAVY, r.LIGHT, r.BOMBER].all(func(role): return top.call(r.SNIPER) >= top.call(role) + 0.04), "sniper stands tallest of the four")
	check(chest[r.LIGHT].size.x <= chest[r.STANDARD].size.x - 0.06 and top.call(r.LIGHT) <= top.call(r.SNIPER) - 0.05, "light is lean and compact")
	check(chest[r.BOMBER].size.z >= chest[r.STANDARD].size.z + 0.08, "bomber carries a deep torso and canister rack")
	check(body[r.BOMBER].size.x / top.call(r.BOMBER) >= body[r.STANDARD].size.x / top.call(r.STANDARD) + 0.03, "bomber is squat: wide for its height")
	for p in probes.values():
		p.queue_free()
	await process_frame

## A lob in real Tehran streets: the solid B6 block stands between a yard and a street corner.
func lob_in_streets(game, bomber, fx) -> void:
	var squad = game.squad
	squad._next_grenade = 0.0
	bomber.post = Vector3(48, 0, 17)
	bomber.patrol = [Vector3(48, 0, 14), Vector3(48, 0, 20)]
	bomber.global_position = bomber.post
	bomber.velocity = Vector3.ZERO
	bomber.contact_pos = Vector3(58.5, 0, 24)
	bomber.contact_at = fx.clock - 2.0
	bomber.facing = Vector3(1, 0, 0.67).normalized()
	check(not squad.can_lob(bomber) and not squad.flush(bomber), "no lob through the B6 block")
	var spot: Vector3 = squad.throw_spot(bomber)
	print("INFO  B6 throw spot %s" % spot)
	check(spot != Vector3.INF and spot.distance_to(bomber.post) <= load("res://scripts/squad.gd").LEASH, "a blocked bomber finds a spot near its post with a clear lob")
	if spot == Vector3.INF:
		return
	bomber.global_position = spot
	var to: Vector3 = bomber.contact_pos
	bomber.facing = Vector3(to.x - spot.x, 0, to.z - spot.z).normalized()
	bomber.contact_at = fx.clock - 2.0
	check(squad.can_lob(bomber), "the spot it picked has the lob")
	var Grenade = load("res://scripts/grenade.gd")
	var before: Array = game.get_children().filter(func(n): return n.get_script() == Grenade)
	check(squad.flush(bomber), "and it throws from there")
	var thrown: Array = game.get_children().filter(func(n): return n.get_script() == Grenade and n not in before)
	check(thrown.size() == 1, "one grenade in the air")
	if thrown.size() != 1:
		return
	game.show_help = false  # the briefing pauses the tree, which stops rigid bodies from moving
	paused = false
	var g = thrown[0]
	var last: Vector3 = g.global_position
	var frames := 0
	while is_instance_valid(g) and frames < 240:
		last = g.global_position
		await physics_frame
		frames += 1
	var miss := Vector2(last.x - to.x, last.z - to.z).length()
	print("INFO  lob went off %.2f m from the sighting, %.2f m up, after %d frames" % [miss, last.y - to.y, frames])
	check(not is_instance_valid(g), "the lob went off")
	check(miss < 3.0, "it goes off on the sighting, not rolling on past (%.2f m off)" % miss)

## Street points (2 m grid) a rooftop sniper must see from its post and from every patrol point it
## can walk to. Behind a 1 m parapet the alley right below is always hidden; this is what a parapet
## corner over open ground manages (the old posts in the middle of the roofs saw 0 to 2).
const MIN_STREET := 10

## What the hand-placed Tehran posts can do on the real map. Snipers: asserted street sightlines.
## Bombers: INFO on whether they can lob to their heavy's post.
func report_posts(game, r: Dictionary) -> void:
	var squad = game.squad
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	var pairs := {}
	for bot in game.droids:
		if bot.pair_id >= 0:
			pairs[bot.pair_id] = pairs.get(bot.pair_id, []) + [bot]
	for id in pairs:
		var two: Array = pairs[id]
		two.sort_custom(func(a, b): return a.role < b.role)
		var roster: String = "bots roster" if id < 4 else "solo/co-op only"
		if two[0].role == r.HEAVY:
			var bomber = two[1]
			var to: Vector3 = two[0].post + Vector3.UP * 0.26
			var direct: bool = not squad.lob(space, squad.hand_at(bomber.post, to), to).is_empty()
			bomber.global_position = bomber.post
			bomber.contact_pos = two[0].post
			var spot: Vector3 = squad.throw_spot(bomber)
			print("INFO  pair %d (%s) bomber %s -> heavy %s: %.1f m, lob from post %s, spot %s" % [id, roster, bomber.post, two[0].post, bomber.post.distance_to(two[0].post), direct, spot])
			if id == 3:
				# This bomber used to stand inside B11's west door, under a 3.2 m ceiling.
				check(direct, "pair 3 bomber lobs straight down the alley to its heavy's post")
		else:
			var sniper = two[0]
			var spots: Array = [sniper.post]
			for p: Vector3 in sniper.patrol:
				if spots.all(func(q): return q.distance_to(p) > 0.01):
					spots.append(p)
			var lacking := false
			for at: Vector3 in spots:
				var v := view_counts(game, space, at)
				print("INFO  pair %d (%s) sniper at %s sees %d/%d street and %d/%d upper-floor/roof points within 46 m" % [id, roster, at, v[0], v[1], v[2], v[3]])
				check(v[0] >= MIN_STREET, "pair %d sniper at %s watches the street: %d points in sight (needs %d)" % [id, at, v[0], MIN_STREET])
				lacking = lacking or v[0] < MIN_STREET
				if at != sniper.post:
					var route: PackedVector3Array = game.nav.path(sniper.post, at)
					check(absf(at.y - sniper.post.y) < 0.35 and game.nav.walkable(at) and not route.is_empty() and route[route.size() - 1].distance_to(at) < 0.6 \
						and Array(route).all(func(q): return absf(q.y - sniper.post.y) < 0.35), "pair %d sniper can walk to %s on its own roof" % [id, at])
			if lacking:
				suggest(game, space, sniper.post)

## [street seen, street total, upper seen, upper total]: walkable points on a 2 m grid within the
## sniper's 46 m that an eye at `at` sees, with the rays Droid.can_see uses (eye 1.68 m up, to a
## standing target's head or chest). Its own roof is left out.
func view_counts(game, space: PhysicsDirectSpaceState3D, at: Vector3) -> Array:
	var seen := [0, 0]
	var total := [0, 0]
	for x in range(1, int(game.level.extent.x), 2):
		for z in range(1, int(game.level.extent.y), 2):
			for y in [0.0, 3.2, 6.4, 9.6]:
				var p := Vector3(x, y, z)
				if not game.nav.walkable(p) or absf(p.y - at.y) < 0.5 and p.distance_to(at) < 8.0:
					continue
				if p.distance_to(at) > 46.0:
					continue
				var k := 0 if y == 0.0 else 1
				total[k] += 1
				for h in [1.6, 1.05]:
					if space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.68, p + Vector3.UP * h, 1)).is_empty():
						seen[k] += 1
						break
	return [seen[0], total[0], seen[1], total[1]]

## Only after a failure: the path-grid cells along the edges of this roof within 10 m of the post
## that see the most street, so the post can be moved in one go.
func suggest(game, space: PhysicsDirectSpaceState3D, post: Vector3) -> void:
	var nav = game.nav
	var cell := 0.4
	var x0 := (floorf(post.x / cell) + 0.5) * cell
	var z0 := (floorf(post.z / cell) + 0.5) * cell
	var found: Array = []
	for i in range(-25, 26):
		for j in range(-25, 26):
			var p := Vector3(x0 + i * cell, post.y, z0 + j * cell)
			if not nav.walkable(p):
				continue
			var edge := false
			for step in [Vector3(cell, 0, 0), Vector3(-cell, 0, 0), Vector3(0, 0, cell), Vector3(0, 0, -cell)]:
				edge = edge or not nav.walkable(p + step)
			if edge:
				found.append([view_counts(game, space, p)[0], p])
	found.sort_custom(func(a, b): return a[0] > b[0])
	for f in found.slice(0, 6):
		print("INFO    better cell near %s: %s sees %d street points" % [post, f[1], f[0]])
