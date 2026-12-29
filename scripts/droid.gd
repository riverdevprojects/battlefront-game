extends CharacterBody3D
## Battle droid. Sees in a cone, hears noises, shares sightings, takes cover and flanks.

signal destroyed(droid)

enum S { PATROL, INVESTIGATE, ENGAGE, COVER, FLANK, SEARCH }

var nav
var squad
var player
var state := S.PATROL
var patrol: Array = []
var health := 100.0
var facing := Vector3(0, 0, 1)
var target := Vector3.ZERO
var path := PackedVector3Array()
var path_i := 0
var sees := false
var awareness := 0.0
var think := 0.0
var shoot_wait := 0.5
var burst_left := 0
var state_time := 0.0
var _patrol_i := 0
var _walk := 0.0
var _search_left := 0
var _body: Node3D
var _legs: Array[Node3D] = []
var _eye: MeshInstance3D
var _gun_tip: Node3D
var _flinch := 0.0

func _ready() -> void:
	add_to_group("droids")
	collision_layer = 4
	collision_mask = 1 | 2 | 4
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.8
	var col := CollisionShape3D.new()
	col.shape = cap
	col.position.y = 0.9
	add_child(col)
	_model()
	Fx.noise.connect(_on_noise)

func _model() -> void:
	_body = Node3D.new()
	add_child(_body)
	var shell := Fx.mat(Color(0.66, 0.55, 0.37), 0.45, 0.6, 0.0, 0.35)
	var joint := Fx.mat(Color(0.14, 0.13, 0.12), 0.5, 0.8)
	for side in [-0.13, 0.13]:
		var leg := Node3D.new()
		leg.position = Vector3(side, 0.92, 0)
		_body.add_child(leg)
		Fx.box(leg, Vector3(0.09, 0.44, 0.1), Vector3(0, -0.22, 0), shell)
		Fx.box(leg, Vector3(0.07, 0.07, 0.07), Vector3(0, -0.46, 0), joint)
		Fx.box(leg, Vector3(0.08, 0.4, 0.09), Vector3(0, -0.68, -0.02), shell)
		Fx.box(leg, Vector3(0.13, 0.06, 0.24), Vector3(0, -0.89, 0.05), joint)
		_legs.append(leg)
	Fx.box(_body, Vector3(0.3, 0.12, 0.18), Vector3(0, 0.95, 0), joint)
	Fx.box(_body, Vector3(0.08, 0.22, 0.08), Vector3(0, 1.1, 0), joint)
	Fx.box(_body, Vector3(0.44, 0.36, 0.24), Vector3(0, 1.36, 0), shell)
	Fx.box(_body, Vector3(0.3, 0.3, 0.14), Vector3(0, 1.36, -0.18), joint)
	Fx.box(_body, Vector3(0.06, 0.1, 0.06), Vector3(0, 1.57, 0), joint)
	Fx.box(_body, Vector3(0.2, 0.17, 0.3), Vector3(0, 1.69, 0.04), shell)
	_eye = Fx.box(_body, Vector3(0.15, 0.035, 0.02), Vector3(0, 1.7, 0.195), Fx.mat(Color(0.3, 0.7, 1.0), 0.3, 0.0, 4.0))
	for side in [-0.27, 0.27]:
		Fx.box(_body, Vector3(0.07, 0.3, 0.08), Vector3(side, 1.33, 0.05), shell).rotation.x = -0.5
		Fx.box(_body, Vector3(0.06, 0.06, 0.32), Vector3(side * 0.75, 1.21, 0.27), shell).rotation.y = -side * 0.9
	Fx.box(_body, Vector3(0.07, 0.1, 0.62), Vector3(0.05, 1.22, 0.46), joint)
	_gun_tip = Node3D.new()
	_gun_tip.position = Vector3(0.05, 1.23, 0.82)
	_body.add_child(_gun_tip)

func head() -> Vector3:
	return global_position + Vector3.UP * 1.68

func _set_eye(color: Color) -> void:
	_eye.material_override = Fx.mat(color, 0.3, 0.0, 4.0)

func go(p: Vector3, route := PackedVector3Array()) -> void:
	target = p
	path = route if not route.is_empty() else nav.path(global_position, p)
	path_i = 0

func set_state(s: S) -> void:
	state = s
	state_time = 0.0
	match s:
		S.PATROL: _set_eye(Color(0.3, 0.7, 1.0))
		S.INVESTIGATE, S.SEARCH: _set_eye(Color(1.0, 0.75, 0.15))
		_: _set_eye(Color(1.0, 0.12, 0.08))

func _on_noise(pos: Vector3, loudness: float, kind: String) -> void:
	if health <= 0.0 or state in [S.ENGAGE, S.COVER, S.FLANK]:
		return
	var d := global_position.distance_to(pos)
	# Walls muffle.
	var from := pos + Vector3.UP * (0.3 if pos.y < 0.3 else 0.0)
	if not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, head(), 1)).is_empty():
		loudness *= 0.6
	if d > loudness:
		return
	var guess := Vector3(pos.x, 0, pos.z)
	if kind == "shot" or kind == "boom":
		guess += Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * d * 0.08
	if state != S.INVESTIGATE:
		Fx.play("chirp", head(), -10.0)
	set_state(S.INVESTIGATE)
	go(guess)

func can_see() -> bool:
	if not player.alive:
		return false
	var to: Vector3 = player.eye() - head()
	var d := to.length()
	if d > 24.0:
		return false
	var alert := state != S.PATROL
	var flat := Vector3(to.x, 0, to.z).normalized()
	if d > 2.0 and flat.dot(facing) < (0.1 if alert else 0.42):
		return false
	var space := get_world_3d().direct_space_state
	for point in [player.eye(), player.eye() - Vector3.UP * 0.55]:
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(head(), point, 1)).is_empty():
			return true
	return false

func _physics_process(delta: float) -> void:
	if health <= 0.0:
		return
	state_time += delta
	think -= delta
	_flinch = maxf(0.0, _flinch - delta * 4.0)
	if think <= 0.0:
		think = 0.1
		_think()
	var moving := Vector3.ZERO
	if path_i < path.size():
		var to := path[path_i] - global_position
		to.y = 0
		if to.length() < 0.2:
			path_i += 1
		else:
			var spd := 1.4 if state == S.PATROL else (2.4 if state == S.INVESTIGATE else 3.1)
			moving = to.normalized() * spd
	velocity.x = moving.x
	velocity.z = moving.z
	velocity.y = velocity.y - 14.0 * delta if not is_on_floor() else 0.0
	move_and_slide()
	var look_dir := facing
	if sees or (state in [S.ENGAGE, S.COVER] and squad.has_contact()):
		look_dir = (player.global_position if sees else squad.last_known) - global_position
	elif moving.length() > 0.1:
		look_dir = moving
	elif state == S.INVESTIGATE or state == S.SEARCH:
		look_dir = facing.rotated(Vector3.UP, delta * 1.8)
	look_dir.y = 0
	if look_dir.length() > 0.01:
		var turn := facing.signed_angle_to(look_dir.normalized(), Vector3.UP)
		facing = facing.rotated(Vector3.UP, clampf(turn, -delta * 6.0, delta * 6.0))
	_body.rotation.y = atan2(facing.x, facing.z)
	_body.rotation.x = -_flinch * 0.25
	_walk += moving.length() * delta * 4.2
	var swing := sin(_walk) * 0.55 if moving.length() > 0.1 else 0.0
	_legs[0].rotation.x = swing
	_legs[1].rotation.x = -swing
	_body.position.y = absf(cos(_walk)) * 0.03 if moving.length() > 0.1 else 0.0
	if sees and awareness >= 1.0:
		_shoot(delta)

func _think() -> void:
	sees = can_see()
	if sees:
		var d := global_position.distance_to(player.global_position)
		awareness = minf(1.0, awareness + clampf(1.6 / maxf(d, 1.0), 0.14, 0.5))
		if awareness >= 1.0:
			squad.report(player.global_position, self)
			if state in [S.PATROL, S.INVESTIGATE, S.SEARCH]:
				Fx.play("chirp", head(), -4.0)
				set_state(S.ENGAGE)
				path = PackedVector3Array()
	else:
		awareness = maxf(0.0, awareness - 0.04)
	var arrived := path_i >= path.size()
	match state:
		S.PATROL:
			if arrived and state_time > 1.5 and not patrol.is_empty():
				_patrol_i = (_patrol_i + 1) % patrol.size()
				go(patrol[_patrol_i])
				state_time = 0.0
		S.INVESTIGATE:
			if arrived and state_time > 1.0:
				_search_left = 3
				set_state(S.SEARCH)
		S.ENGAGE:
			if not sees and state_time > 1.2:
				set_state(S.SEARCH)
				_search_left = 4
				go(squad.last_known)
			elif sees and (health < 55.0 and state_time > 0.8 or state_time > 3.5):
				var spot := find_cover()
				if spot != Vector3.INF:
					set_state(S.COVER)
					go(spot)
		S.COVER:
			if arrived and state_time > 1.6:
				# Come back out somewhere with a line on the last sighting.
				set_state(S.ENGAGE)
				go(squad.last_known if not sees else global_position)
		S.FLANK:
			if sees and global_position.distance_to(player.global_position) < 8.0 and awareness >= 1.0:
				set_state(S.ENGAGE)
				path = PackedVector3Array()
			elif arrived or state_time > 12.0:
				set_state(S.SEARCH)
				_search_left = 2
		S.SEARCH:
			if arrived and state_time > 1.8:
				if _search_left <= 0:
					set_state(S.PATROL)
				else:
					_search_left -= 1
					go(global_position + Vector3(randf_range(-3.5, 3.5), 0, randf_range(-3.5, 3.5)))
					state_time = 0.0

func find_cover() -> Vector3:
	var space := get_world_3d().direct_space_state
	var threat: Vector3 = squad.last_known + Vector3.UP * 1.5
	var best := Vector3.INF
	var best_cost := INF
	for i in 24:
		var p := global_position + Vector3(randf_range(1.0, 4.5), 0, 0).rotated(Vector3.UP, randf() * TAU)
		if p.x < 0.5 or p.z < 0.5 or p.x > 23.5 or p.z > 17.5 or nav.grid.is_point_solid(nav.cell(p)):
			continue
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(threat, p + Vector3.UP * 1.3, 1)).is_empty():
			continue
		var route: PackedVector3Array = nav.path(global_position, p)
		if route.is_empty() or nav.cell(route[route.size() - 1]) != nav.cell(p):
			continue
		var cost := float(route.size())
		if cost < best_cost:
			best_cost = cost
			best = p
	return best

func _shoot(delta: float) -> void:
	shoot_wait -= delta
	if shoot_wait > 0.0:
		return
	if burst_left <= 0:
		burst_left = randi_range(2, 4)
	burst_left -= 1
	shoot_wait = 0.16 if burst_left > 0 else randf_range(0.6, 1.1)
	var from := _gun_tip.global_position
	var aim: Vector3 = player.eye() - Vector3.UP * 0.35
	var d := from.distance_to(aim)
	var moving := Vector2(player.velocity.x, player.velocity.z).length()
	var chance := clampf(0.85 - d * 0.03 - moving * 0.07 - player.crouch * 0.1 - absf(player.lean) * 0.15, 0.12, 0.8)
	var space := get_world_3d().direct_space_state
	# No shooting through a muzzle that has poked into cover.
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(head(), from, 1)).is_empty():
		return
	if randf() >= chance:
		aim += Vector3(randf_range(-0.8, 0.8), randf_range(-0.3, 0.6), randf_range(-0.8, 0.8))
	var q := PhysicsRayQueryParameters3D.create(from, from + (aim - from) * 1.3, 1 | 2 | 4, [get_rid()])
	var hit := space.intersect_ray(q)
	if hit.get("collider") == player:
		player.take_damage(7.0)
	Fx.tracer(from, hit.position if hit else aim, Color(1.0, 0.2, 0.12))
	Fx.play("blaster", from, -3.0)
	Fx.flash(from, Color(1.0, 0.2, 0.1), 1.5, 3.0, 0.08)

func take_hit(damage: float, point: Vector3, dir: Vector3) -> void:
	if health <= 0.0:
		return
	var headshot := point.y - global_position.y > 1.55
	health -= damage * (3.0 if headshot else 1.0)
	_flinch = 1.0
	Fx.burst(point, Color(1.0, 0.75, 0.25), 14, 3.5, 0.025, 0.35)
	if health <= 0.0:
		_die(dir)
		return
	# Turn toward the hit, but only call it in if the shooter is really visible.
	facing = Vector3(-dir.x, 0, -dir.z).normalized() if Vector2(dir.x, dir.z).length() > 0.1 else facing
	awareness = 1.0
	if can_see():
		squad.report(player.global_position, self)

func _die(dir: Vector3) -> void:
	remove_from_group("droids")
	destroyed.emit(self)
	Fx.play("thunk", head(), 4.0)
	Fx.burst(global_position + Vector3.UP * 1.3, Color(0.66, 0.55, 0.37), 18, 4.0, 0.09, 1.0)
	collision_layer = 0
	collision_mask = 0
	var tw := create_tween()
	var axis := Vector3(dir.z, 0, -dir.x).normalized()
	if axis.length() < 0.5:
		axis = Vector3.RIGHT
	tw.tween_property(_body, "quaternion", Quaternion(axis, 1.45) * _body.quaternion, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_eye.material_override = Fx.mat(Color(0.05, 0.05, 0.05))
