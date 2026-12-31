extends StaticBody3D
## A wall made of small cells. Bullets chip drywall, explosives blow holes in anything.

signal changed(wall)

const CELL := 0.2

var kind := "drywall"  # "drywall" or "brick"
var a := Vector2.ZERO
var b := Vector2.ZERO
var height := 3.0
var thickness := 0.16
var cols := 0
var rows := 0
var cells := PackedByteArray()
var color := Color.WHITE
var surface := "bar"
var _frames: Array = []

const Style := preload("res://scripts/style.gd")
## Unit stones, chips, planks, beams and frame stones made by tools/ruingen.py.
const UNITS := "res://assets/models/arch/units.glb"
static var _units := {}
var _stones: Array[Rect2i] = []  # stone or plank layout in cells (stone and wood surfaces)
var _mesh: MeshInstance3D
var _shapes: Array[CollisionShape3D] = []
var _dirty := false

func setup(p_a: Vector2, p_b: Vector2, p_kind: String, p_color: Color, p_surface := "bar") -> void:
	surface = p_surface
	a = p_a
	b = p_b
	kind = p_kind
	color = p_color
	thickness = 0.16 if kind == "drywall" else 0.28
	var length := a.distance_to(b)
	cols = int(round(length / CELL))
	rows = int(round(height / CELL))
	cells.resize(cols * rows)
	cells.fill(1)
	position = Vector3((a.x + b.x) * 0.5, 0, (a.y + b.y) * 0.5)
	rotation.y = -(b - a).angle()
	add_to_group("walls")
	_mesh = MeshInstance3D.new()
	add_child(_mesh)
	if surface == "stone" or surface == "wood":
		_layout()

static func _unit(name: String) -> Mesh:
	if _units.is_empty():
		var src: Node = load(UNITS).instantiate()
		for m in src.find_children("*", "MeshInstance3D", true, false):
			_units[String(m.name)] = (m as MeshInstance3D).mesh
		src.free()
	return _units[name]

## Coursed stones (courses of two or three cells, stones two to six cells long, joints staggered)
## or upright planks of mixed width and length. The same wall always gets the same layout.
func _layout() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector4i(int(a.x * 10), int(a.y * 10), int(b.x * 10), int(b.y * 10)))
	_stones.clear()
	if surface == "stone":
		var r := 0
		while r < rows:
			var h := mini(rows - r, 2 if rng.randf() < 0.6 else 3)
			if rows - (r + h) == 1:
				h += 1
			var c := 0
			var first := true
			while c < cols:
				var w := rng.randi_range(1, 4) if first else rng.randi_range(2, 6)
				first = false
				if cols - (c + w) < 2:
					w = cols - c
				_stones.append(Rect2i(c, r, w, h))
				c += w
			r += h
	else:
		var c := 0
		while c < cols:
			var w := mini(1 if rng.randf() < 0.65 else 2, cols - c)
			var rr := -rng.randi_range(0, 7)
			while rr < rows:
				var h := rng.randi_range(7, 14)
				if mini(rr + h, rows) > maxi(rr, 0):
					_stones.append(Rect2i(c, maxi(rr, 0), w, mini(rr + h, rows) - maxi(rr, 0)))
				rr += h
			c += w

func _ready() -> void:
	rebuild()

## Remove a rectangle of cells, in metres along the wall and above the floor. Used for doors and windows.
func cut(from_u: float, to_u: float, from_y: float, to_y: float) -> int:
	var removed := 0
	for c in range(maxi(0, int(round(from_u / CELL))), mini(cols, int(round(to_u / CELL)))):
		for r in range(maxi(0, int(round(from_y / CELL))), mini(rows, int(round(to_y / CELL)))):
			if cells[r * cols + c] == 1:
				cells[r * cols + c] = 0
				removed += 1
	if removed > 0:
		_queue_rebuild()
	return removed

## Local coordinates: u runs along the wall from point a, y is height.
func local_uy(world_pos: Vector3) -> Vector2:
	var l := to_local(world_pos)
	return Vector2(l.x + cols * CELL * 0.5, l.y)

func damage(world_pos: Vector3, radius: float) -> int:
	Net.wall_changed(self, false, world_pos, radius)
	var p := local_uy(world_pos)
	var removed := 0
	for c in range(maxi(0, int((p.x - radius) / CELL)), mini(cols, int((p.x + radius) / CELL) + 1)):
		for r in range(maxi(0, int((p.y - radius) / CELL)), mini(rows, int((p.y + radius) / CELL) + 1)):
			var d := Vector2((c + 0.5) * CELL, (r + 0.5) * CELL).distance_to(p)
			if d <= maxf(radius, CELL * 0.72) and cells[r * cols + c] == 1:
				cells[r * cols + c] = 0
				removed += 1
	if removed > 0:
		_queue_rebuild()
	return removed

## A breach charge leaves a doorway you can walk through.
func breach(world_pos: Vector3) -> void:
	Net.wall_changed(self, true, world_pos, 0.0)
	var u := local_uy(world_pos).x
	var centre := clampf(u, 0.8, maxf(0.8, cols * CELL - 0.8))
	cut(centre - 0.7, centre + 0.7, 0.0, 2.2)

func blocks_column(c: int) -> bool:
	for r in range(0, mini(rows, 9)):
		if cells[r * cols + c] == 1:
			return true
	return false

func _queue_rebuild() -> void:
	if _dirty:
		return
	_dirty = true
	rebuild.call_deferred()

func rebuild() -> void:
	_dirty = false
	for s in _shapes:
		s.disabled = true
		s.queue_free()
	_shapes.clear()
	var used := PackedByteArray()
	used.resize(cells.size())
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for r in rows:
		for c in cols:
			var i := r * cols + c
			if cells[i] == 0 or used[i] == 1:
				continue
			var w := 1
			while c + w < cols and cells[i + w] == 1 and used[i + w] == 0:
				w += 1
			var h := 1
			var grow := true
			while grow and r + h < rows:
				for k in w:
					var j := (r + h) * cols + c + k
					if cells[j] == 0 or used[j] == 1:
						grow = false
						break
				if grow:
					h += 1
			for dy in h:
				for dx in w:
					used[(r + dy) * cols + c + dx] = 1
			var size := Vector3(w * CELL, h * CELL, thickness)
			var centre := Vector3((c + w * 0.5) * CELL - cols * CELL * 0.5, (r + h * 0.5) * CELL, 0)
			var bm := BoxMesh.new()
			bm.size = size
			st.append_from(bm, 0, Transform3D(Basis.IDENTITY, centre))
			var shape := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = size
			shape.shape = bs
			shape.position = centre
			add_child(shape)
			_shapes.append(shape)
			any = true
	_mesh.mesh = st.commit() if any else null
	if any and (surface == "stone" or surface == "wood"):
		var faces := SurfaceTool.new()
		faces.begin(Mesh.PRIMITIVE_TRIANGLES)
		if _add_faces(faces):
			faces.commit(_mesh.mesh)
		# The core shows only in joints and broken edges: dark. The faces carry the stone or timber.
		_mesh.material_override = null
		_mesh.mesh.surface_set_material(0, _core_material())
		if _mesh.mesh.get_surface_count() > 1:
			_mesh.mesh.surface_set_material(1, _face_material())
	elif not any:
		pass
	else:
		_mesh.material_override = Style.wall(surface, global_transform.basis.z.normalized() if is_inside_tree() else transform.basis.z.normalized())
	_update_frames()
	changed.emit(self)

func _core_material() -> Material:
	return Fx.pbr("rock", Color(0.2, 0.19, 0.17), 0.6, 0.9) if surface == "stone" else Fx.pbr("timber", Color(0.22, 0.17, 0.13), 0.6, 0.9)

func _face_material() -> Material:
	var key := "wallface|" + surface
	if Fx._mats.has(key):
		return Fx._mats[key]
	if surface != "stone":
		# Upright planks: the grain runs up the wall and the texture's own board seams are spread
		# wider than a plank, so the boards are ours and not a grid printed across them.
		var sm := ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = TIMBER_SHADER
		sm.shader = sh
		for k in ["color", "normal", "rough"]:
			sm.set_shader_parameter(k + "_tex", load("res://assets/textures/timber_%s.jpg" % k))
		Fx._mats[key] = sm
		return sm
	var m := (Fx.pbr("rockface", Color(0.6, 0.56, 0.5), 1.1, 0.9) as StandardMaterial3D).duplicate()
	m.normal_scale = 1.8
	m.vertex_color_use_as_albedo = true
	Fx._mats[key] = m
	return m

const TIMBER_SHADER := """
shader_type spatial;
uniform sampler2D color_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_gray, filter_linear_mipmap, repeat_enable;
uniform vec3 tint = vec3(1.0, 0.92, 0.85);
varying vec3 wp;
varying vec3 wn;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// Tangent along the grain (up), binormal along the wall.
	vec3 up = normalize((inverse(MODEL_MATRIX) * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	TANGENT = normalize(up - NORMAL * dot(up, NORMAL));
	BINORMAL = normalize(cross(NORMAL, TANGENT));
}
void fragment() {
	float along = abs(wn.x) > abs(wn.z) ? wp.z : wp.x;
	float shift = COLOR.r * 37.0 + COLOR.g * 11.0;
	vec2 uv = vec2(wp.y * 0.55 + shift, along * 0.22 + shift * 0.3);
	ALBEDO = texture(color_tex, uv).rgb * COLOR.rgb * tint;
	ROUGHNESS = 0.8 * texture(rough_tex, uv).r;
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = 1.2;
}
"""

## Faces on both sides: whole stones (or planks) are bevelled, chipped unit pieces scaled to fit and
## standing a little proud of the core, so the joints read as real recesses. A stone that has lost
## cells breaks into rough chips, one per remaining cell; a plank into splinters.
func _add_faces(st: SurfaceTool) -> bool:
	var half := cols * CELL * 0.5
	var stone := surface == "stone"
	var joint := 0.016 if stone else 0.008
	var unit := Vector3(0.6, 0.4, 0.08) if stone else Vector3(0.2, 1.6, 0.03)
	var added := false
	for s in _stones:
		var whole := true
		var some := false
		for rr in range(s.position.y, s.end.y):
			for cc in range(s.position.x, s.end.x):
				if cells[rr * cols + cc] == 1:
					some = true
				else:
					whole = false
		if not some:
			continue
		if whole:
			_add_piece(st, s, joint, unit, half, stone, false)
			added = true
			continue
		# Broken stone or plank: what is left splits into smaller cut pieces (a plank along its
		# grain, a stone into rectangles); only a lone cell becomes a rough chip.
		var taken := {}
		for rr in range(s.position.y, s.end.y):
			for cc in range(s.position.x, s.end.x):
				if cells[rr * cols + cc] == 0 or taken.has(Vector2i(cc, rr)):
					continue
				var w := 1
				if stone:
					while cc + w < s.end.x and cells[rr * cols + cc + w] == 1 and not taken.has(Vector2i(cc + w, rr)):
						w += 1
				var hh := 1
				var grow := true
				while grow and rr + hh < s.end.y:
					for k in w:
						if cells[(rr + hh) * cols + cc + k] == 0 or taken.has(Vector2i(cc + k, rr + hh)):
							grow = false
							break
					if grow:
						hh += 1
				for dy in hh:
					for dx in w:
						taken[Vector2i(cc + dx, rr + dy)] = true
				_add_piece(st, Rect2i(cc, rr, w, hh), joint, unit, half, stone, w * hh == 1 and stone)
				added = true
	return added

## One face piece on both sides of the wall over the cell rectangle r: a scaled slab or plank,
## or (chip) a rough broken chip turned only in the wall's plane.
func _add_piece(st: SurfaceTool, r: Rect2i, joint: float, unit: Vector3, half: float, stone: bool, chip: bool) -> void:
	var h := absi(hash(r.position + Vector2i(int(a.x * 10), int(a.y * 10))))
	var size := Vector2(r.size.x * CELL - joint, r.size.y * CELL - joint)
	var centre := Vector3((r.position.x + r.size.x * 0.5) * CELL - half, (r.position.y + r.size.y * 0.5) * CELL, 0)
	var mesh: Mesh
	var basis: Basis
	var depth := thickness * 0.5 - 0.002
	if chip:
		mesh = _unit("unit_chip_%d" % (h % 4))
		basis = Basis(Vector3.BACK, (h % 4) * PI * 0.5 + (h % 5 - 2) * 0.08).scaled(Vector3(0.95, 0.95, 0.5 + (h % 3) * 0.12))
		depth = thickness * 0.5 - 0.012
	else:
		mesh = _unit(("unit_slab_%d" % (h % 6)) if stone else ("unit_plank_%d" % (h % 4)))
		var proud := (0.026 + (h % 7) * 0.005) if stone else (0.016 + (h % 3) * 0.003)
		basis = Basis.from_scale(Vector3(size.x / unit.x, size.y / unit.y, proud * 2.0 / unit.z))
	for side in [1.0, -1.0]:
		var b := basis if side > 0 else Basis(Vector3.UP, PI) * basis
		st.append_from(mesh, 0, Transform3D(b, centre + Vector3(0, 0, side * depth)))

## Trim around a door or window. It drops off when the wall beside it is blown away.
func add_frame(from_u: float, to_u: float, from_y: float, to_y: float, trim: Material) -> void:
	if surface == "stone" or surface == "wood":
		_add_built_frame(from_u, to_u, from_y, to_y)
		return
	var half := cols * CELL * 0.5
	var pieces := [
		[from_u - 0.07, from_u, from_y, to_y], [to_u, to_u + 0.07, from_y, to_y], [from_u - 0.07, to_u + 0.07, to_y, to_y + 0.08]]
	if from_y > 0.0:
		pieces.append([from_u - 0.07, to_u + 0.07, from_y - 0.08, from_y])
	for p in pieces:
		var size := Vector3(p[1] - p[0], p[3] - p[2], thickness + 0.07)
		var mi: MeshInstance3D = Fx.box(self, size, Vector3((p[0] + p[1]) * 0.5 - half, (p[2] + p[3]) * 0.5, 0), trim)
		# The wall cells this piece is fixed to.
		var held: Array[int] = []
		for c in range(maxi(0, int(floor(p[0] / CELL + 0.01))), mini(cols, int(ceil(p[1] / CELL - 0.01)))):
			for r in range(maxi(0, int(floor(p[2] / CELL + 0.01))), mini(rows, int(ceil(p[3] / CELL - 0.01)))):
				if cells[r * cols + c] == 1:
					held.append(r * cols + c)
		_frames.append([mi, held])

## Stone openings: stacked quoins, alternately wide and narrow, under a long lintel, with a sill for
## windows. Timber openings: rough-hewn posts, a beam over and a sill beam.
func _add_built_frame(from_u: float, to_u: float, from_y: float, to_y: float) -> void:
	var half := cols * CELL * 0.5
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector4(from_u, to_y, a.x, b.y))
	var stone := surface == "stone"
	var depth := thickness + (0.1 if stone else 0.06)
	var pieces := []  # [u0, u1, y0, y1, depth, upright]
	for side in [-1.0, 1.0]:
		var u: float = from_u if side < 0 else to_u
		if stone:
			var y := from_y
			var k := rng.randi() % 2
			while y < to_y - 0.04:
				var h := minf(rng.randf_range(0.3, 0.46), to_y - y)
				if to_y - (y + h) < 0.18:
					h = to_y - y
				var w := 0.3 if k % 2 == 0 else 0.2
				pieces.append([u if side > 0 else u - w, u + w if side > 0 else u, y, y + h, depth + rng.randf_range(-0.02, 0.02), false])
				y += h
				k += 1
		else:
			pieces.append([u if side > 0 else u - 0.14, u + 0.14 if side > 0 else u, from_y, to_y, depth, true])
	var over := 0.26 if stone else 0.2
	pieces.append([from_u - over, to_u + over, to_y, to_y + (0.3 if stone else 0.18), depth + 0.02, false])
	if from_y > 0.0:
		pieces.append([from_u - 0.14, to_u + 0.14, from_y - 0.13, from_y, depth + 0.06, false])
	var mat := _frame_material()
	for p in pieces:
		var size := Vector3(p[1] - p[0], p[3] - p[2], p[4])
		var mi := MeshInstance3D.new()
		var basis: Basis
		if stone:
			mi.mesh = _unit("unit_dressed_%d" % (rng.randi() % 4))
			basis = Basis.from_scale(Vector3(size.x / 0.3, size.y / 0.4, size.z / 0.4))
		else:
			mi.mesh = _unit("unit_beam_%d" % (rng.randi() % 3))
			if p[5]:
				basis = Basis(Vector3.BACK, PI * 0.5) * Basis.from_scale(Vector3(size.y / 1.0, size.x / 0.2, size.z / 0.2))
			else:
				basis = Basis.from_scale(Vector3(size.x / 1.0, size.y / 0.2, size.z / 0.2))
		mi.transform = Transform3D(basis, Vector3((p[0] + p[1]) * 0.5 - half, (p[2] + p[3]) * 0.5, 0))
		mi.material_override = mat
		add_child(mi)
		var held: Array[int] = []
		for c in range(maxi(0, int(floor(p[0] / CELL + 0.01))), mini(cols, int(ceil(p[1] / CELL - 0.01)))):
			for r in range(maxi(0, int(floor(p[2] / CELL + 0.01))), mini(rows, int(ceil(p[3] / CELL - 0.01)))):
				if cells[r * cols + c] == 1:
					held.append(r * cols + c)
		_frames.append([mi, held])

func _frame_material() -> Material:
	var key := "wallframe|" + surface
	if not Fx._mats.has(key):
		var m: StandardMaterial3D
		if surface == "stone":
			m = (Fx.pbr("rockface", Color(0.66, 0.62, 0.56), 1.1, 0.85) as StandardMaterial3D).duplicate()
			m.normal_scale = 1.6
		else:
			m = (Fx.pbr("timber", Color(1.0, 0.9, 0.8), 0.8, 0.8) as StandardMaterial3D).duplicate()
		m.vertex_color_use_as_albedo = true
		Fx._mats[key] = m
	return Fx._mats[key]

func _update_frames() -> void:
	for f in _frames:
		for i in f[1]:
			if cells[i] == 0:
				f[0].visible = false
				break
