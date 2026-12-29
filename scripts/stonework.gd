extends RefCounted
## Stone that doesn't look like boxes: photoscanned castle walls for anything big,
## and chipped, uneven blocks for everything small.

const FORT := "res://assets/models/modular_fort_01/modular_fort_01.gltf"
const STRAIGHTS := ["wall_thick_straight_01", "wall_thin_straight_01", "wall_thin_straight_02", "wall_thin_straight_04"]

var rng := RandomNumberGenerator.new()
var _rough: Array = []
var _fort := {}
var _tinted := {}

func _init() -> void:
	rng.seed = 11
	var noise := FastNoiseLite.new()
	noise.frequency = 2.3
	noise.fractal_octaves = 4
	for i in 8:
		noise.seed = 20 + i
		_rough.append(_make_rough(noise))
	var src: Node = load(FORT).instantiate()
	for m in src.find_children("*", "MeshInstance3D", true, false):
		_fort[String(m.name).trim_prefix("modular_fort_01_")] = (m as MeshInstance3D).mesh
	src.free()

func _make_rough(noise: FastNoiseLite) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seen := {}
	var n := 5
	var r := 0.055
	var vert := func(p: Vector3) -> int:
		var key := Vector3i((p * 1000.0).round())
		if not seen.has(key):
			var q := p.clamp(Vector3.ONE * (-0.5 + r), Vector3.ONE * (0.5 - r))
			var out := (p - q).normalized()
			var v := q + out * r
			v += out * (noise.get_noise_3dv(v) * 0.085 - 0.012)
			st.add_vertex(v)
			seen[key] = seen.size()
		return seen[key]
	for axis in 3:
		for side in [-0.5, 0.5]:
			for i in n:
				for j in n:
					var c: Array = []
					for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
						var p := Vector3.ZERO
						p[axis] = side
						p[(axis + 1) % 3] = -0.5 + float(i + d.x) / n
						p[(axis + 2) % 3] = -0.5 + float(j + d.y) / n
						c.append(vert.call(p))
					# Godot's front faces wind clockwise.
					var order := [0, 2, 1, 0, 3, 2] if side > 0 else [0, 1, 2, 0, 2, 3]
					for k in order:
						st.add_index(c[k])
	st.generate_normals()
	return st.commit()

func _add(parent: Node, mesh: Mesh, xf: Transform3D, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xf
	parent.add_child(mi)

## A run of uneven blocks filling `size`.
func blocks(parent: Node, size: Vector3, pos: Vector3, mat: Material) -> void:
	# Cut along the longest side, so tall posts become stacked stones too.
	var axis := size.max_axis_index()
	var run: float = size[axis]
	var cross := minf(size[(axis + 1) % 3], size[(axis + 2) % 3])
	var unit := maxf(cross * 1.7, 0.6)
	var count := maxi(1, int(round(run / unit)))
	var each := run / count
	for i in count:
		var s := size
		s[axis] = each * 1.02
		var p := pos
		p[axis] += -run * 0.5 + each * (i + 0.5)
		if count > 1:
			s *= Vector3(rng.randf_range(0.97, 1.03), rng.randf_range(0.95, 1.05), rng.randf_range(0.97, 1.03))
		_add(parent, _rough[rng.randi() % _rough.size()], Transform3D(Basis.from_scale(s), p), mat)

func _wall_material(mesh: Mesh, tint: Color) -> Material:
	var src := mesh.surface_get_material(0) as BaseMaterial3D
	var key := "%s|%s" % [src.get_instance_id(), tint.to_html()]
	if not _tinted.has(key):
		var m: BaseMaterial3D = src.duplicate()
		m.albedo_color = tint
		m.roughness = 0.75  # rain-wet
		_tinted[key] = m
	return _tinted[key]

## A named piece of the scanned fort, stretched to fill `size` around `centre`.
## `yaw` turns the finished box; the piece's long side lies along z before turning.
func piece(parent: Node, name: String, size: Vector3, centre: Vector3, tint: Color, yaw := 0.0) -> void:
	var mesh: Mesh = _fort[name]
	var box := mesh.get_aabb()
	var basis := Basis(Vector3.UP, yaw) * Basis.from_scale(size / box.size)
	_add(parent, mesh, Transform3D(basis, centre - basis * box.get_center()), _wall_material(mesh, tint))

## A scanned masonry wall filling `size`, repeating pieces so the stones keep their shape.
func wall(parent: Node, size: Vector3, pos: Vector3, tint: Color) -> void:
	var along_x := size.x >= size.z
	var run := size.x if along_x else size.z
	var thick := size.z if along_x else size.x
	var count := maxi(1, int(round(run / (size.y * 1.9))))
	var each := run / count
	for i in count:
		var off := -run * 0.5 + each * (i + 0.5)
		var centre := pos + (Vector3(off, 0, 0) if along_x else Vector3(0, 0, off))
		var turn := (PI * 0.5 if along_x else 0.0) + (PI if rng.randf() < 0.5 else 0.0)
		piece(parent, STRAIGHTS[rng.randi() % STRAIGHTS.size()], Vector3(thick, size.y, each * 1.01), centre, tint, turn)
