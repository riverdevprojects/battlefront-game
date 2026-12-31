extends RefCounted
## The modelled parts of the first-person player (built by tools/playergen.py): the carbine,
## the skinned gloved hand and the two sleeves, with their materials.

const GUNS := [preload("res://assets/models/player/carbine.glb"), preload("res://assets/models/player/heavy.glb"),
	preload("res://assets/models/player/sniper.glb"), preload("res://assets/models/player/pistol.glb")]
const HAND := preload("res://assets/models/player/hand.glb")
const DIR := "res://assets/textures/player/"

static var _mats := {}
static var _meshes := {}

## One skinned hand in the game's hand space: wrist at the origin, fingers toward -Z, back of
## the hand +Y. Curling turns a joint toward the palm about an axis given in that space.
class Hand extends RefCounted:
	var skel: Skeleton3D
	var rest := {}    # bone -> rest rotation relative to its parent
	var flex := {}    # bone -> flex axis in the bone's own frame
	var side := {}    # first finger joints -> splay axis
	var yaw := {}     # first finger joints -> angle that brings the finger parallel

	func setup(s: Skeleton3D) -> void:
		skel = s
		for f in 4:
			for k in 3:
				_add("f%d_%d" % [f, k], Vector3.RIGHT)
			var b := skel.find_bone("f%d_0" % f)
			var a := skel.get_bone_global_rest(b).origin
			var c := skel.get_bone_global_rest(skel.find_bone("f%d_2" % f)).origin
			side[b] = skel.get_bone_global_rest(b).basis.inverse() * Vector3.UP
			yaw[b] = atan2(c.x - a.x, -(c.z - a.z)) * 0.75
		var t0 := skel.get_bone_global_rest(skel.find_bone("t0")).origin
		var t2 := skel.get_bone_global_rest(skel.find_bone("t2")).origin
		var dir := (t2 - t0).normalized()
		var to := Vector3(0.8, -0.55, -0.1)
		to = (to - dir * to.dot(dir)).normalized()
		for k in 3:
			_add("t%d" % k, (-to).cross(-dir).normalized())

	## Poses the arm in hand space. elbow is the way the forearm should leave the wrist, back
	## the way the back of the forearm should face and shoulder where the upper arm heads.
	## The wrist never bends more than limit, and its twist is spread along the forearm.
	func aim_arm(elbow: Vector3, back: Vector3, shoulder: Vector3, limit := 0.6) -> void:
		var bind := skel.get_bone_global_rest(skel.find_bone("fore")).origin
		var from := bind.normalized()
		var f := elbow.normalized()
		var bend := from.angle_to(f)
		if bend > limit:
			f = from.slerp(f, limit / bend).normalized()
		var swing := Basis(Quaternion(from, f))
		var now := swing * Vector3.UP
		now -= f * now.dot(f)
		var want := back - f * back.dot(f)
		var twist := 0.0
		if now.length() > 0.05 and want.length() > 0.05:
			twist = clampf(now.signed_angle_to(want, f), -2.0, 2.0)
		for part in [["wr", 0.12], ["mid", 0.5], ["fore", 0.85]]:
			var b := skel.find_bone(part[0])
			skel.set_bone_pose(b, Transform3D(Basis(f, twist * part[1]) * swing) * skel.get_bone_global_rest(b))
		var u := skel.find_bone("upper")
		var turn := Basis(f, twist) * swing
		var joint := f * bind.length()
		var was := (turn * (skel.get_bone_global_rest(u).origin - bind)).normalized()
		var goes := (shoulder - joint).normalized()
		if was.angle_to(goes) < 3.0:
			turn = Basis(Quaternion(was, goes)) * turn
		skel.set_bone_pose(u, Transform3D(turn, joint - turn * bind) * skel.get_bone_global_rest(u))

	func _add(name: String, axis: Vector3) -> void:
		var b := skel.find_bone(name)
		rest[b] = skel.get_bone_rest(b).basis.get_rotation_quaternion()
		flex[b] = (skel.get_bone_global_rest(b).basis.inverse() * axis).normalized()

	func bend_finger(f: int, k: int, angle: float, curl: float) -> void:
		var b := skel.find_bone("f%d_%d" % [f, k])
		var q: Quaternion = rest[b]
		if k == 0:
			var y: float = yaw[b]
			q = q * Quaternion((side[b] as Vector3).normalized(), y * (0.4 + 0.6 * minf(curl, 1.0)))
		# The model rests slightly bent already, so ask for a little less.
		skel.set_bone_pose_rotation(b, q * Quaternion(flex[b] as Vector3, -angle * 0.9))

	func bend_thumb(k: int, angle: float) -> void:
		var b := skel.find_bone("t%d" % k)
		var q: Quaternion = rest[b]
		skel.set_bone_pose_rotation(b, q * Quaternion(flex[b] as Vector3, -angle))

static func _tex(name: String) -> Texture2D:
	return load(DIR + name + ".jpg")

static func material(name: String) -> StandardMaterial3D:
	if _mats.has(name):
		return _mats[name]
	var m := StandardMaterial3D.new()
	var spec: Array = {
		# colour, roughness, metallic
		"gun_metal": [Color(0.14, 0.147, 0.158), 0.72, 0.35],
		"gun_polymer": [Color(0.105, 0.108, 0.112), 0.72, 0.05],
		"gun_steel": [Color(0.27, 0.27, 0.28), 0.6, 0.75],
		"gun_rubber": [Color(0.035, 0.035, 0.037), 0.92, 0.0],
		"gun_glass": [Color(0.1, 0.24, 0.28), 0.05, 0.7],
		"gun_reticle": [Color(1.0, 0.12, 0.08), 0.5, 0.0],
		"gun_brass": [Color(0.75, 0.57, 0.26), 0.35, 0.95],
		"glove_fabric": [Color(0.21, 0.2, 0.155), 0.92, 0.0],
		"glove_leather": [Color(0.085, 0.08, 0.078), 0.86, 0.0],
		"glove_armor": [Color(0.095, 0.098, 0.105), 0.5, 0.25],
		"sleeve": [Color(0.95, 0.95, 0.95), 0.95, 0.0],
		"strap": [Color(0.075, 0.073, 0.07), 0.85, 0.0],
		"manny_shell": [Color(0.36, 0.37, 0.39), 0.42, 0.15],
		"manny_joint": [Color(0.045, 0.048, 0.052), 0.55, 0.3],
		"skin": [Color(0.36, 0.235, 0.175), 0.7, 0.0],
		"screen": [Color(0.09, 0.06, 0.045), 0.15, 0.0],
	}.get(name, [Color.MAGENTA, 0.5, 0.0])
	m.albedo_color = spec[0]
	m.roughness = spec[1]
	m.metallic = spec[2]
	if name.begins_with("gun_"):
		m.metallic_specular = 0.25   # the stock sits right by the eye and would flare to white
	match name:
		"gun_reticle":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		"screen":
			m.emission_enabled = true
			m.emission = spec[0]
			m.emission_energy_multiplier = 0.05
		"gun_metal", "gun_polymer", "gun_steel":
			# Blotchy roughness reads as handling wear and wet patches.
			m.roughness_texture = _tex("metal_rough")
			m.roughness = minf(1.0, spec[1] * 1.6)
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE * 5.0
		"glove_fabric", "sleeve", "strap":
			var fine := 16.0 if name != "sleeve" else 13.0
			m.vertex_color_use_as_albedo = name == "sleeve"   # the camouflage
			m.normal_scale = 0.7
			m.albedo_texture = _tex("fabric_color")
			m.albedo_color = (spec[0] as Color) * 1.25
			m.normal_enabled = true
			m.normal_texture = _tex("fabric_normal")
			m.uv1_scale = Vector3.ONE * fine
		"skin":
			m.normal_enabled = true
			m.normal_texture = _tex("leather_normal")
			m.normal_scale = 0.8
			m.metallic_specular = 0.3
			m.uv1_scale = Vector3.ONE * 14.0
		"glove_leather":
			m.normal_enabled = true
			m.normal_texture = _tex("leather_normal")
			m.metallic_specular = 0.25   # wet-looking leather read as bare skin
			m.uv1_scale = Vector3.ONE * 8.0
	_mats[name] = m
	return m

static func _dress(mesh: Mesh) -> Mesh:
	for i in mesh.get_surface_count():
		var name := mesh.surface_get_material(i).resource_name
		if name != "":   # empty once dressed: the mesh is shared between uses
			mesh.surface_set_material(i, material(name))
	return mesh

static func _find(scene: PackedScene, path: String) -> Mesh:
	var key := scene.resource_path + "/" + path
	if not _meshes.has(key):
		var root := scene.instantiate()
		var nodes := root.find_children("*", "MeshInstance3D", true, false)
		for n in nodes:
			if path == "" or n.name == path:
				_meshes[key] = _dress((n as MeshInstance3D).mesh)
				break
		root.free()
	return _meshes[key]

static func gun_part(gun: int, part: String) -> Mesh:
	return _find(GUNS[gun], part)

## Adds a hand under parent and returns the object that poses it.
static func make_hand(parent: Node3D) -> Hand:
	var root := HAND.instantiate()
	parent.add_child(root)
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		_dress(mi.mesh)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var h := Hand.new()
	h.setup(root.find_children("*", "Skeleton3D", true, false)[0])
	return h
