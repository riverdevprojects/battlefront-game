extends RigidBody3D
## Frag grenade. The static explode() is shared with breach charges.

var fuse := 1.8
var hostile := false   # thrown by a droid
var harmless := false   # someone else's grenade: their machine deals the damage

func _ready() -> void:
	mass = 0.4
	collision_layer = 0
	collision_mask = 1
	continuous_cd = true
	var m := PhysicsMaterial.new()
	m.bounce = 0.35
	m.friction = 0.8
	physics_material_override = m
	var shape := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = 0.08
	shape.shape = s
	add_child(shape)
	Fx.box(self, Vector3(0.11, 0.13, 0.11), Vector3.ZERO, Fx.mat(Color(0.18, 0.24, 0.14), 0.5, 0.5))
	Fx.box(self, Vector3(0.12, 0.02, 0.12), Vector3.ZERO, Fx.mat(Color(1.0, 0.35, 0.1), 0.4, 0.0, 3.0))

func _physics_process(delta: float) -> void:
	fuse -= delta
	if fuse <= 0.0:
		explode(get_parent(), global_position, 3.6, 0.0 if harmless else (85.0 if hostile else 130.0), not harmless, hostile)
		queue_free()

static func explode(parent: Node, pos: Vector3, radius: float, damage: float, break_walls: bool, from_droid := false) -> void:
	var tree := parent.get_tree()
	var space: PhysicsDirectSpaceState3D = parent.get_world_3d().direct_space_state
	# Work out who is in the open before the walls come down.
	var victims: Array = []
	var mates: Array = tree.get_nodes_in_group("mates") if from_droid else []
	for n in tree.get_nodes_in_group("droids") + tree.get_nodes_in_group("player"):
		if from_droid and n in mates:
			continue
		var chest: Vector3 = n.global_position + Vector3.UP
		var d := chest.distance_to(pos)
		if d < radius and space.intersect_ray(PhysicsRayQueryParameters3D.create(pos, chest, 1)).is_empty():
			victims.append([n, damage * (1.0 - d / radius * 0.7), (chest - pos).normalized()])
	for n in mates:
		var chest: Vector3 = n.global_position + Vector3.UP
		var d := chest.distance_to(pos)
		if d < radius and damage > 0.0 and space.intersect_ray(PhysicsRayQueryParameters3D.create(pos, chest, 1)).is_empty():
			n.take_damage(damage * (1.0 - d / radius * 0.7) * 0.6)
	if break_walls:
		for w in tree.get_nodes_in_group("walls"):
			var l: Vector3 = w.to_local(pos)
			if absf(l.z) < 0.8:
				w.damage(pos, 1.0 if w.kind == "drywall" else 0.65)
	for v in victims:
		if damage <= 0.0:
			break
		if v[0].is_in_group("player"):
			v[0].hit_from(pos)
			v[0].take_damage(v[1] * 0.6)
		else:
			v[0].take_hit(v[1], v[0].global_position + Vector3.UP, v[2])
			if not from_droid and "health" in v[0] and v[0].health <= 0.0:
				for p in tree.get_nodes_in_group("player"):
					p.confirm_kill()
	Fx.flash(pos, Color(1.0, 0.6, 0.25), 8.0, 10.0, 0.45)
	Fx.burst(pos, Color(1.0, 0.55, 0.15), 40, 9.0, 0.07, 0.35)
	Fx.burst(pos, Color(0.55, 0.5, 0.45), 70, 6.0, 0.11, 1.1)
	Fx.play("boom", pos, 6.0)
	Fx.make_noise(pos, 45.0, "boom")
