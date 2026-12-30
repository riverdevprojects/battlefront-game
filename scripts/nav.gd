extends RefCounted
## Grid path finding that updates when walls are blown open.

const STEP := 0.25
const RADIUS := 0.32

var grid := AStarGrid2D.new()
var walls: Array = []
var props: Array[Rect2] = []
var size := Vector2i(96, 72)

func build(p_walls: Array, p_props: Array[Rect2]) -> void:
	walls = p_walls
	props = p_props
	grid.region = Rect2i(Vector2i.ZERO, size)
	grid.cell_size = Vector2(STEP, STEP)
	grid.offset = Vector2(STEP, STEP) * 0.5
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	refresh()

func refresh() -> void:
	grid.fill_solid_region(grid.region, false)
	for p in props:
		_block(p.grow(RADIUS))
	for w in walls:
		var dir: Vector2 = (w.b - w.a).normalized()
		for c in w.cols:
			if w.blocks_column(c):
				var p0: Vector2 = w.a + dir * (c * w.CELL)
				var p1: Vector2 = w.a + dir * ((c + 1) * w.CELL)
				_block(Rect2(p0, Vector2.ZERO).expand(p1).grow(RADIUS + w.thickness * 0.5))

func _block(r: Rect2) -> void:
	for x in range(maxi(0, int(r.position.x / STEP)), mini(size.x, int(r.end.x / STEP) + 1)):
		for y in range(maxi(0, int(r.position.y / STEP)), mini(size.y, int(r.end.y / STEP) + 1)):
			if r.has_point(Vector2(x + 0.5, y + 0.5) * STEP):
				grid.set_point_solid(Vector2i(x, y), true)

func cell(p: Vector3) -> Vector2i:
	return Vector2i(clampi(int(p.x / STEP), 0, size.x - 1), clampi(int(p.z / STEP), 0, size.y - 1))

func open_cell(p: Vector3) -> Vector2i:
	var c := cell(p)
	if not grid.is_point_solid(c):
		return c
	for ring in range(1, 8):
		for dx in range(-ring, ring + 1):
			for dy in range(-ring, ring + 1):
				var n := c + Vector2i(dx, dy)
				if grid.region.has_point(n) and not grid.is_point_solid(n):
					return n
	return c

func path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	for v in grid.get_point_path(open_cell(from), open_cell(to), true):
		out.append(Vector3(v.x, 0, v.y))
	return out

## A route that stays away from the direct line between the threat and the friend who is pinning it.
func flank_path(from: Vector3, to: Vector3, pinned_from: Vector3) -> PackedVector3Array:
	var a2 := Vector2(to.x, to.z)
	var b2 := Vector2(pinned_from.x, pinned_from.z)
	var heavy: Array[Vector2i] = []
	for x in size.x:
		for y in size.y:
			var p := Vector2(x + 0.5, y + 0.5) * STEP
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a2, b2)) < 1.6 and p.distance_to(a2) > 2.0:
				heavy.append(Vector2i(x, y))
				grid.set_point_weight_scale(Vector2i(x, y), 6.0)
	var out := path(from, to)
	for c in heavy:
		grid.set_point_weight_scale(c, 1.0)
	return out

func walkable(p: Vector3) -> bool:
	if p.x < 0.5 or p.z < 0.5 or p.x > size.x * STEP - 0.5 or p.z > size.y * STEP - 0.5:
		return false
	return not grid.is_point_solid(cell(p))

## p dropped to the floor. Flat maps have just the one.
func ground(p: Vector3) -> Vector3:
	return Vector3(p.x, 0, p.z)
