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
		_add_faces(faces)
		faces.commit(_mesh.mesh)
	if surface == "stone":
		var m: StandardMaterial3D = (Fx.pbr("rock", Color(0.78, 0.8, 0.82), 0.55, 0.6) as StandardMaterial3D).duplicate()
		m.vertex_color_use_as_albedo = true
		_mesh.material_override = m
	elif surface == "wood":
		var m: StandardMaterial3D = (Fx.pbr("wood", Color(0.62, 0.48, 0.36), 0.6, 0.7) as StandardMaterial3D).duplicate()
		m.vertex_color_use_as_albedo = true
		_mesh.material_override = m
	else:
		_mesh.material_override = Style.wall(surface, global_transform.basis.z.normalized() if is_inside_tree() else transform.basis.z.normalized())
	_update_frames()
	changed.emit(self)

## Dressed faces on both sides: each stone (3 x 2 cells, running bond) or plank (1 x 5 cells)
## stands a little proud of the core, so the joints read as real recesses. Stones that have
## lost cells fall back to one face per remaining cell, so breaches show broken blocks.
func _add_faces(st: SurfaceTool) -> void:
	var sw := 3 if surface == "stone" else 1
	var sh := 2 if surface == "stone" else 5
	var joint := 0.014 if surface == "stone" else 0.006
	var half := cols * CELL * 0.5
	var seen := {}
	for r in rows:
		for c in cols:
			if cells[r * cols + c] == 0:
				continue
			var band := r / sh
			var shift := (band % 2) * 2 if sw > 1 else 0
			var sc := (c + shift) / sw
			var key := Vector2i(sc, band)
			var h := absi(hash(key + Vector2i(int(a.x * 10), int(a.y * 10)))) % 1000 / 1000.0
			var proud := 0.008 + h * 0.022
			var col := Color(0.8, 0.8, 0.8).lerp(Color(1.06, 1.04, 1.0), h) * (0.85 if (sc + band) % 3 == 0 else 1.0)
			# Range of this stone in cells.
			var c0 := maxi(0, sc * sw - shift)
			var c1 := mini(cols, sc * sw - shift + sw)
			var r0 := band * sh
			var r1 := mini(rows, r0 + sh)
			var whole := true
			for rr in range(r0, r1):
				for cc in range(c0, c1):
					if cells[rr * cols + cc] == 0:
						whole = false
			if whole:
				if seen.has(key):
					continue
				seen[key] = true
				_slab(st, c0 * CELL - half + joint, c1 * CELL - half - joint, r0 * CELL + joint, r1 * CELL - joint, proud, col)
			else:
				var x0 := c * CELL - half + (joint if c == c0 else 0.0)
				var x1 := (c + 1) * CELL - half - (joint if c == c1 - 1 else 0.0)
				var y0 := r * CELL + (joint if r == r0 else 0.0)
				var y1 := (r + 1) * CELL - (joint if r == r1 - 1 else 0.0)
				_slab(st, x0, x1, y0, y1, proud * 0.6, col.darkened(0.12))

func _slab(st: SurfaceTool, x0: float, x1: float, y0: float, y1: float, proud: float, col: Color) -> void:
	var z0 := thickness * 0.5 - 0.004
	var z1 := thickness * 0.5 + proud
	var box := BoxMesh.new()
	box.size = Vector3(x1 - x0, y1 - y0, z1 - z0)
	for side in [1.0, -1.0]:
		var arrays := box.get_mesh_arrays()
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		# Mirroring flips the winding, so walk the triangles backwards on the far side.
		for t in range(0, idx.size(), 3):
			var order := [0, 1, 2] if side > 0 else [0, 2, 1]
			for k in order:
				var i := idx[t + k]
				var v := verts[i]
				v.z *= side
				st.set_color(col)
				st.set_normal(Vector3(norms[i].x, norms[i].y, norms[i].z * side))
				st.add_vertex(Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, side * (z0 + z1) * 0.5) + v)

## Trim around a door or window. It drops off when the wall beside it is blown away.
func add_frame(from_u: float, to_u: float, from_y: float, to_y: float, trim: Material) -> void:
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

func _update_frames() -> void:
	for f in _frames:
		for i in f[1]:
			if cells[i] == 0:
				f[0].visible = false
				break
