extends RefCounted
## Modelled stone: dressed blocks, coursed walls, columns, foliage and the dropship come from
## GLBs made by tools/archgen.py. Node names start with a material key (stone, dark, leaf, ...).

const FORT := "res://assets/models/modular_fort_01/modular_fort_01.gltf"
const ARCH := "res://assets/models/arch/%s.glb"
const BLOCKS := [Vector3(1, 1, 1), Vector3(1.6, 1, 1), Vector3(2.4, 1, 1), Vector3(1, 0.5, 1), Vector3(1.6, 0.6, 1), Vector3(3.5, 1, 1), Vector3(1, 1, 0.6), Vector3(0.6, 1.6, 0.6)]

var rng := RandomNumberGenerator.new()
var _fort := {}
var _tinted := {}
var _meshes := {}
var _mats := {}

func _init() -> void:
	rng.seed = 11
	var src: Node = load(FORT).instantiate()
	for m in src.find_children("*", "MeshInstance3D", true, false):
		_fort[String(m.name).trim_prefix("modular_fort_01_")] = (m as MeshInstance3D).mesh
	src.free()

## Every mesh in one of the arch GLBs, by node name.
func meshes(file: String) -> Dictionary:
	if not _meshes.has(file):
		var found := {}
		var src: Node = load(ARCH % file).instantiate()
		for m in src.find_children("*", "MeshInstance3D", true, false):
			found[String(m.name)] = (m as MeshInstance3D).mesh
		src.free()
		_meshes[file] = found
	return _meshes[file]

## Material for a node, chosen by the start of its name. Vertex colours carry the per-stone variation.
func material(node_name: String, tint := Color.WHITE) -> Material:
	var kind := node_name.get_slice("_", 0)
	var key := "%s|%s" % [kind, str(tint)] # preserve overbright foliage tints
	if _mats.has(key):
		return _mats[key]
	if kind == "ashlar":
		var ashlar := ShaderMaterial.new()
		ashlar.shader = preload("res://scripts/ashlar.gdshader")
		ashlar.set_shader_parameter("grain", load("res://assets/textures/rockface_color.jpg"))
		ashlar.set_shader_parameter("relief", load("res://assets/textures/rockface_normal.jpg"))
		ashlar.set_shader_parameter("tint", tint)
		_mats[key] = ashlar
		return ashlar
	var m: StandardMaterial3D
	match kind:
		"carved":
			m = (Fx.pbr("rockface", tint, 0.7, 0.97) as StandardMaterial3D).duplicate()
			m.vertex_color_use_as_albedo = true
			m.normal_scale = 0.82
		"stone", "dark":
			m = (Fx.pbr("rock", tint, 0.55, 0.62) as StandardMaterial3D).duplicate()
			m.vertex_color_use_as_albedo = true
			m.normal_scale = 1.0
		"ruin":
			# Broken stonework from tools/ruingen.py: plain rock grain, colour per stone in the vertices.
			m = (Fx.pbr("rockface", tint, 1.1, 0.9) as StandardMaterial3D).duplicate()
			m.vertex_color_use_as_albedo = true
			m.normal_scale = 1.8
		"rubble":
			# Big masses faced with small rubble stones (scanned ruin wall).
			m = (Fx.pbr("ruin", tint, 0.42, 0.6) as StandardMaterial3D).duplicate()
			m.vertex_color_use_as_albedo = true
			m.normal_scale = 1.5
		"floor":
			m = (Fx.pbr("rock", tint, 0.7, 0.42) as StandardMaterial3D).duplicate()
			m.vertex_color_use_as_albedo = true
			m.normal_scale = 0.8
		"leaf", "bark":
			m = StandardMaterial3D.new()
			m.vertex_color_use_as_albedo = true
			m.albedo_color = tint
			m.roughness = 0.77 if kind == "leaf" else 0.85
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			if kind == "leaf":
				# Mottle the flat vertex colour so leaves don't read as paper cut-outs.
				m.albedo_texture = load("res://assets/textures/rock_color.jpg")
				m.albedo_color = tint * Color(1.25, 1.3, 1.1)
				m.uv1_triplanar = true
				m.uv1_world_triplanar = true
				m.uv1_scale = Vector3.ONE * 2.2
				m.backlight_enabled = true
				m.backlight = Color(0.12, 0.2, 0.08)
		"hull", "metal":
			m = StandardMaterial3D.new()
			m.vertex_color_use_as_albedo = true
			m.albedo_color = tint
			m.metallic = 0.75
			m.roughness = 0.38
		_:
			m = StandardMaterial3D.new()
			m.albedo_color = tint
			m.emission_enabled = true
			m.emission = tint
			m.emission_energy_multiplier = 3.0
	_mats[key] = m
	return m

## Place one named mesh from a GLB.
func put(parent: Node, file: String, node_name: String, xf: Transform3D, tint := Color.WHITE, shadows := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = meshes(file)[node_name]
	mi.material_override = material(node_name, tint)
	mi.transform = xf
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

## Place every mesh of a GLB (models already laid out in world space).
func put_all(parent: Node, file: String, xf := Transform3D.IDENTITY, tints := {}) -> void:
	for n in meshes(file):
		var kind: String = String(n).get_slice("_", 0)
		put(parent, file, n, xf, tints.get(kind, tints.get(n, Color.WHITE)))

## A run of dressed stones filling `size`.
func blocks(parent: Node, size: Vector3, pos: Vector3, mat: Material) -> void:
	var tint := Color.WHITE
	if mat is BaseMaterial3D:
		tint = (mat as BaseMaterial3D).albedo_color.lightened(0.35)
	# Cut along the longest side, so tall posts become stacked stones too.
	var axis := size.max_axis_index()
	var run: float = size[axis]
	var cross := minf(size[(axis + 1) % 3], size[(axis + 2) % 3])
	var unit := maxf(cross * 1.7, 0.6)
	var count := maxi(1, int(round(run / unit)))
	var each := run / count
	for i in count:
		var s := size
		s[axis] = each - 0.02
		var p := pos
		p[axis] += -run * 0.5 + each * (i + 0.5)
		# Pick the block whose proportions are closest, laid along the right axis.
		var want := s
		var turn := Basis.IDENTITY
		if s.z > s.x * 1.3:
			want = Vector3(s.z, s.y, s.x)
			turn = Basis(Vector3.UP, PI * 0.5)
		elif s.y > maxf(s.x, s.z) * 1.3:
			want = s
		var best := 0
		var best_err := INF
		for b in BLOCKS.size():
			var r: Vector3 = BLOCKS[b] / BLOCKS[b].y
			var w := want / want.y
			var err := absf(log(r.x / w.x)) + absf(log(r.z / w.z))
			if err < best_err:
				best_err = err
				best = b
		var name := "stone_block_%d_%d" % [best, rng.randi() % 2]
		var mesh: Mesh = meshes("blocks")[name]
		var k := want / mesh.get_aabb().size
		var mi := put(parent, "blocks", name, Transform3D(turn * Basis.from_scale(k) * Basis(Vector3.UP, PI if rng.randf() < 0.5 else 0.0), p), tint)
		mi.rotation.y += rng.randf_range(-0.03, 0.03)

func _wall_material(mesh: Mesh, tint: Color) -> Material:
	var src := mesh.surface_get_material(0) as BaseMaterial3D
	var key := "%s|%s" % [src.get_instance_id(), tint.to_html()]
	if not _tinted.has(key):
		var m: BaseMaterial3D = src.duplicate()
		m.albedo_color = tint
		m.roughness = 0.75  # rain-wet
		_tinted[key] = m
	return _tinted[key]

## A named piece of the scanned fort (the round towers), stretched to fill `size`.
func piece(parent: Node, name: String, size: Vector3, centre: Vector3, tint: Color, yaw := 0.0) -> void:
	var mesh: Mesh = _fort[name]
	var box := mesh.get_aabb()
	var basis := Basis(Vector3.UP, yaw) * Basis.from_scale(size / box.size)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _wall_material(mesh, tint)
	mi.transform = Transform3D(basis, centre - basis * box.get_center())
	parent.add_child(mi)

## A coursed masonry wall filling `size`, built from 4 m modelled modules that face `facing`
## (by default, towards the middle of the court).
func wall(parent: Node, size: Vector3, pos: Vector3, tint: Color, facing := Vector3.ZERO) -> void:
	var along_x := size.x >= size.z
	var run := size.x if along_x else size.z
	var thick := size.z if along_x else size.x
	if facing == Vector3.ZERO:
		var to_mid := Vector3(16, 0, 16) - pos
		facing = Vector3(0, 0, signf(to_mid.z)) if along_x else Vector3(signf(to_mid.x), 0, 0)
	var count := maxi(1, int(round(run / 4.0)))
	var each := run / count
	var yaw := atan2(facing.x, facing.z)
	for i in count:
		var off := -run * 0.5 + each * (i + 0.5)
		var centre := pos + (Vector3(off, 0, 0) if along_x else Vector3(0, 0, off))
		var b := Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(each / 4.0, size.y / 6.4, thick / 1.2))
		var mi := put(parent, "walls", "stone_wall_%d" % (rng.randi() % 3), Transform3D(b, centre - Vector3(0, size.y * 0.5, 0)), tint)
		mi.lod_bias = 0.6
