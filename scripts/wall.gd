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
var surface := "plaster"
var _mesh: MeshInstance3D
var _shapes: Array[CollisionShape3D] = []
var _dirty := false

func setup(p_a: Vector2, p_b: Vector2, p_kind: String, p_color: Color, p_surface := "plaster") -> void:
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
	_mesh.material_override = Fx.pbr(surface, color, 0.55 if surface == "brick" else 0.45)
	changed.emit(self)
