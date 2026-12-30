extends "res://scripts/nav.gd"
## Path finding for multi-storey maps: one graph over every declared floor, joined by stairs,
## ramps and planks. Furniture, parapets and other boxes block it, and breached walls open it.

const CELL := 0.4
const BODY := 0.3

var astar := AStar3D.new()
var _cells := {}  # Vector2i -> Array of point ids at that column
var _wall_points: Array[int] = []

func bake(level: Node3D, p_walls: Array) -> void:
	walls = p_walls
	for f in level.floors:
		var r: Rect2 = f.rect
		var y: float = f.y
		for x in range(floori(r.position.x / CELL), ceili(r.end.x / CELL)):
			for z in range(floori(r.position.y / CELL), ceili(r.end.y / CELL)):
				if r.has_point(Vector2(x + 0.5, z + 0.5) * CELL) and _at(Vector2i(x, z), y, 0.2) < 0:
					_add(Vector3((x + 0.5) * CELL, y, (z + 0.5) * CELL))
	_block_boxes(level)
	for prop in level.get("props") if level.get("props") != null else []:
		_block_rect(prop, 0.0)
	for b in level.get("blockers") if level.get("blockers") != null else []:
		_block_rect(b.rect, b.y)
	# Join neighbours on the same floor. No cutting across corners of blocked cells.
	for c in _cells:
		for id in _cells[c]:
			var y: float = astar.get_point_position(id).y
			for step in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1)]:
				var other := _at(c + step, y, 0.2)
				if other < 0:
					continue
				if step.x != 0 and step.y != 0:
					var p := _at(c + Vector2i(step.x, 0), y, 0.2)
					var q := _at(c + Vector2i(0, step.y), y, 0.2)
					if p < 0 or q < 0 or astar.is_point_disabled(p) or astar.is_point_disabled(q):
						continue
				astar.connect_points(id, other)
	for link in level.links:
		_link(link.a, link.b)
	refresh()

func _add(p: Vector3) -> int:
	var id := astar.get_point_count()
	astar.add_point(id, p)
	var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	if not _cells.has(c):
		_cells[c] = []
	_cells[c].append(id)
	return id

func _at(c: Vector2i, y: float, slack: float) -> int:
	for id in _cells.get(c, []):
		if absf(astar.get_point_position(id).y - y) <= slack:
			return id
	return -1

func _link(a: Vector3, b: Vector3) -> void:
	var steps := maxi(1, int(ceil(a.distance_to(b) / CELL)))
	var chain: Array[int] = []
	for i in steps + 1:
		chain.append(_add(a.lerp(b, float(i) / steps)))
		if i > 0:
			astar.connect_points(chain[i - 1], chain[i])
	for end in [chain[0], chain[chain.size() - 1]]:
		var p := astar.get_point_position(end)
		var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
		for dx in range(-2, 3):
			for dz in range(-2, 3):
				for id in _cells.get(c + Vector2i(dx, dz), []):
					var q := astar.get_point_position(id)
					if id not in chain and not astar.is_point_disabled(id) and absf(q.y - p.y) < 0.3 and q.distance_to(p) < 0.9:
						astar.connect_points(end, id)

func _block_rect(rect: Rect2, y: float) -> void:
	var box := rect.grow(BODY)
	for x in range(floori(box.position.x / CELL), ceili(box.end.x / CELL)):
		for z in range(floori(box.position.y / CELL), ceili(box.end.y / CELL)):
			if box.has_point(Vector2(x + 0.5, z + 0.5) * CELL):
				var id := _at(Vector2i(x, z), y, 0.2)
				if id >= 0:
					astar.set_point_disabled(id, true)

## Disable points where a box stands between knee and head height. Walls are handled in refresh().
func _block_boxes(level: Node3D) -> void:
	for node in level.find_children("*", "CollisionShape3D", true, false):
		var shape := node as CollisionShape3D
		var owner_body := shape.get_parent()
		if owner_body.is_in_group("walls") or not shape.shape is BoxShape3D:
			continue
		var half: Vector3 = (shape.shape as BoxShape3D).size * 0.5
		var xf := shape.global_transform
		var bounds := xf * AABB(-half, half * 2.0)
		var inverse := xf.affine_inverse()
		var grown := half + Vector3(BODY, 0, BODY)
		var upright := absf(xf.basis.y.normalized().y) > 0.999
		for x in range(floori((bounds.position.x - BODY) / CELL), ceili((bounds.end.x + BODY) / CELL)):
			for z in range(floori((bounds.position.z - BODY) / CELL), ceili((bounds.end.z + BODY) / CELL)):
				for id in _cells.get(Vector2i(x, z), []):
					var p := astar.get_point_position(id)
					if upright:
						# Anything between shin and head height, however thin.
						if bounds.position.y > p.y + 1.6 or bounds.end.y < p.y + 0.35:
							continue
						var l: Vector3 = inverse * Vector3(p.x, bounds.get_center().y, p.z)
						if absf(l.x) <= grown.x and absf(l.z) <= grown.z:
							astar.set_point_disabled(id, true)
						continue
					for h in [0.4, 0.65, 0.9, 1.2, 1.5]:
						var l: Vector3 = inverse * (p + Vector3.UP * h)
						if absf(l.x) <= grown.x and absf(l.y) <= grown.y and absf(l.z) <= grown.z:
							astar.set_point_disabled(id, true)
							break

func refresh() -> void:
	for id in _wall_points:
		astar.set_point_disabled(id, false)
	_wall_points.clear()
	for w in walls:
		var dir: Vector2 = (w.b - w.a).normalized()
		var reach: float = BODY + w.thickness * 0.5
		for col in w.cols:
			if not w.blocks_column(col):
				continue
			var box := Rect2(w.a + dir * (col * w.CELL), Vector2.ZERO).expand(w.a + dir * ((col + 1) * w.CELL)).grow(reach)
			for x in range(floori(box.position.x / CELL), ceili(box.end.x / CELL)):
				for z in range(floori(box.position.y / CELL), ceili(box.end.y / CELL)):
					if not box.has_point(Vector2(x + 0.5, z + 0.5) * CELL):
						continue
					for id in _cells.get(Vector2i(x, z), []):
						if absf(astar.get_point_position(id).y - w.position.y) < 0.4 and not astar.is_point_disabled(id):
							astar.set_point_disabled(id, true)
							_wall_points.append(id)

## The nearest open point, preferring the storey p is on.
func nearest(p: Vector3) -> int:
	var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	for ring in range(0, 7):
		var best := -1
		var best_d := INF
		for dx in range(-ring, ring + 1):
			for dz in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dz)) != ring:
					continue
				for id in _cells.get(c + Vector2i(dx, dz), []):
					var q := astar.get_point_position(id)
					var d := q.distance_squared_to(p)
					if not astar.is_point_disabled(id) and absf(q.y - p.y) < 1.6 and d < best_d:
						best = id
						best_d = d
		if best >= 0:
			return best
	return astar.get_closest_point(p)

func path(from: Vector3, to: Vector3) -> PackedVector3Array:
	if astar.get_point_count() == 0:
		return PackedVector3Array()
	return astar.get_point_path(nearest(from), nearest(to), true)

func flank_path(from: Vector3, to: Vector3, pinned_from: Vector3) -> PackedVector3Array:
	var a2 := Vector2(to.x, to.z)
	var b2 := Vector2(pinned_from.x, pinned_from.z)
	var heavy: Array[int] = []
	var area := Rect2(a2, Vector2.ZERO).expand(b2).grow(1.6)
	for x in range(floori(area.position.x / CELL), ceili(area.end.x / CELL)):
		for z in range(floori(area.position.y / CELL), ceili(area.end.y / CELL)):
			var p := Vector2(x + 0.5, z + 0.5) * CELL
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a2, b2)) < 1.6 and p.distance_to(a2) > 2.0:
				for id in _cells.get(Vector2i(x, z), []):
					heavy.append(id)
					astar.set_point_weight_scale(id, 6.0)
	var out := path(from, to)
	for id in heavy:
		astar.set_point_weight_scale(id, 1.0)
	return out

func walkable(p: Vector3) -> bool:
	var id := _at(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), p.y, 0.6)
	return id >= 0 and not astar.is_point_disabled(id)

## p dropped to the floor it is over.
func ground(p: Vector3) -> Vector3:
	var y := -INF
	var low := INF
	for id in _cells.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), []):
		var h := astar.get_point_position(id).y
		low = minf(low, h)
		if h <= p.y + 0.4:
			y = maxf(y, h)
	if y == -INF:
		y = low if low != INF else p.y
	return Vector3(p.x, y, p.z)
