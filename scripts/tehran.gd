extends "res://scripts/level.gd"
## "Tehran Rooftops": a dense south-Tehran neighbourhood at golden hour. Flat brick houses with
## parapets, courtyards with small blue pools, narrow alleys, and a roofscape linked by steel stairs
## and planks. The Alborz range stands in the haze to the north, Milad Tower far off to the north-west.
##
## Everything architectural is generated here at load time: walls with real arched openings, stair
## cores, slabs, parapets. Repeated props come from tools/tehrangen.py and Poly Haven (CC0) and are
## drawn as MultiMeshes. World axes: x runs east, z runs south (north is -z), y is up.

const STOREY := 3.2
const T := 0.35        # outer brick walls
const TC := 0.15       # stair core walls
const CORE_W := 2.3    # stair core: two 1.1 m flights either side of a 0.1 m wall
const CORE_D := 4.4    # landing 1.3, flights 2.0 (1.6 m rise, 38.7 degrees), half landing 1.1
const LAND := 1.3
const FLIGHT := 2.0
const BOX_H := 2.7     # stairwell box above the roof
const SURF := preload("res://scripts/tehran_surface.gdshader")
const SKY_SHADER := preload("res://scripts/tehran_sky.gdshader")
const FAR := preload("res://scripts/tehran_far.gdshader")

var rng := RandomNumberGenerator.new()
var _mats := {}
var _bodies: StaticBody3D
var _sun_dir := Vector3.ZERO

# --- mesh building ----------------------------------------------------------------------------

class Buf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var t := PackedFloat32Array()

## Triangles sorted by material key, committed as one multi-surface ArrayMesh. Front faces are
## wound from the outward normal (Godot draws clockwise faces), so callers never think about order.
class Geo:
	var bufs := {}
	var color := Color.WHITE
	var base := 0.0  # foot height for the weathering shader (damp at the foot of a wall)

	func buf(key: String) -> Buf:
		if key == "ceiling": key = "whitewall"
		if key == "bitumen": key = "roof"
		if key == "parquet": key = "terrazzo"
		var b: Buf = bufs.get(key)
		if b == null:
			b = Buf.new()
			bufs[key] = b
		return b

	func tri3(key: String, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, ua := Vector2.ZERO, ub := Vector2.ZERO, uc := Vector2.ZERO) -> void:
		var f := (b - a).cross(c - a)
		if f.length_squared() < 1e-14:
			return
		if f.dot(na + nb + nc) > 0.0:
			var tv := b
			b = c
			c = tv
			var tn := nb
			nb = nc
			nc = tn
			var tu := ub
			ub = uc
			uc = tu
		var bf := buf(key)
		bf.v.append(a)
		bf.v.append(b)
		bf.v.append(c)
		bf.n.append(na)
		bf.n.append(nb)
		bf.n.append(nc)
		bf.uv.append(ua)
		bf.uv.append(ub)
		bf.uv.append(uc)
		var e1 := b - a
		var e2 := c - a
		var d1 := ub - ua
		var d2 := uc - ua
		var r := d1.x * d2.y - d2.x * d1.y
		var n0 := na
		var tg := Vector3.RIGHT if absf(n0.x) < 0.9 else Vector3.BACK
		var w := 1.0
		if absf(r) > 1e-10:
			tg = (e1 * d2.y - e2 * d1.y) / r
			var bt := (e2 * d1.x - e1 * d2.x) / r
			w = 1.0 if n0.cross(tg).dot(-bt) >= 0.0 else -1.0
		tg = (tg - n0 * n0.dot(tg)).normalized()
		for i in 3:
			bf.c.append(color)
			bf.uv2.append(Vector2(base, 0.0))
			bf.t.append(tg.x)
			bf.t.append(tg.y)
			bf.t.append(tg.z)
			bf.t.append(w)

	func tri(key: String, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
		tri3(key, a, b, c, n, n, n)

	func quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
		tri3(key, a, b, c, n, n, n)
		tri3(key, a, c, d, n, n, n)

	func quad_uv(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
		tri3(key, a, b, c, n, n, n, ua, ub, uc)
		tri3(key, a, c, d, n, n, n, ua, uc, ud)

	## Axis-aligned box. faces: bit mask +x 1, -x 2, +y 4, -y 8, +z 16, -z 32. keys overrides per face bit.
	func box(key: String, c: Vector3, s: Vector3, faces := 63, keys := {}) -> void:
		var h := s * 0.5
		var p := [c + Vector3(-h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(-h.x, h.y, -h.z),
			c + Vector3(-h.x, -h.y, h.z), c + Vector3(h.x, -h.y, h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(-h.x, h.y, h.z)]
		var spec := [[1, [1, 5, 6, 2], Vector3.RIGHT], [2, [0, 3, 7, 4], Vector3.LEFT], [4, [3, 2, 6, 7], Vector3.UP],
			[8, [0, 4, 5, 1], Vector3.DOWN], [16, [4, 7, 6, 5], Vector3.BACK], [32, [0, 1, 2, 3], Vector3.FORWARD]]
		for f in spec:
			if faces & f[0]:
				var q: Array = f[1]
				quad(keys.get(f[0], key), p[q[0]], p[q[1]], p[q[2]], p[q[3]], f[2])

	## Box in any orientation (xf maps the unit-centred box; size in its own axes).
	func obox(key: String, xf: Transform3D, s: Vector3, faces := 63) -> void:
		var h := s * 0.5
		var p := []
		for z in [-1.0, 1.0]:
			for y in [-1.0, 1.0]:
				for x in [-1.0, 1.0]:
					p.append(xf * Vector3(x * h.x, y * h.y, z * h.z))
		# index = xi + 2 yi + 4 zi
		var bx := xf.basis
		var spec := [[1, [1, 3, 7, 5], bx.x], [2, [0, 4, 6, 2], -bx.x], [4, [2, 6, 7, 3], bx.y], [8, [0, 1, 5, 4], -bx.y], [16, [4, 5, 7, 6], bx.z], [32, [0, 2, 3, 1], -bx.z]]
		for f in spec:
			if faces & f[0]:
				var q: Array = f[1]
				quad(key, p[q[0]], p[q[1]], p[q[2]], p[q[3]], (f[2] as Vector3).normalized())

	## Box with chamfered edges and corners (copings, sills, steps, furniture).
	func bbox(key: String, c: Vector3, s: Vector3, bev: float, xf := Transform3D.IDENTITY) -> void:
		var h := s * 0.5
		var b := minf(bev, minf(h.x, minf(h.y, h.z)) * 0.9)
		var levels := [[-h.y, b], [-h.y + b, 0.0], [h.y - b, 0.0], [h.y, b]]
		var rings := []
		for l in levels:
			var hx: float = h.x - l[1]
			var hz: float = h.z - l[1]
			var k: float = minf(b, minf(hx, hz) * 0.9)
			var y: float = l[0]
			var ring := [Vector3(hx, y, -hz + k), Vector3(hx, y, hz - k), Vector3(hx - k, y, hz), Vector3(-hx + k, y, hz),
				Vector3(-hx, y, hz - k), Vector3(-hx, y, -hz + k), Vector3(-hx + k, y, -hz), Vector3(hx - k, y, -hz)]
			for i in 8:
				ring[i] = xf * (c + ring[i])
			rings.append(ring)
		var mid := xf * c
		for r in 3:
			for i in 8:
				var a: Vector3 = rings[r][i]
				var bb: Vector3 = rings[r][(i + 1) % 8]
				var cc: Vector3 = rings[r + 1][(i + 1) % 8]
				var d: Vector3 = rings[r + 1][i]
				var n := (cc - a).cross(d - bb)
				if n.length_squared() < 1e-12:
					n = (bb - a).cross(d - a)
				if n.length_squared() < 1e-12:
					continue
				n = n.normalized()
				if n.dot((a + cc) * 0.5 - mid) < 0.0:
					n = -n
				quad(key, a, bb, cc, d, n)
		for r in [0, 3]:
			var ring: Array = rings[r]
			var cen := Vector3.ZERO
			for p in ring:
				cen += p
			cen /= 8.0
			var n := (xf.basis * (Vector3.UP if r == 3 else Vector3.DOWN)).normalized()
			for i in 8:
				tri(key, cen, ring[i], ring[(i + 1) % 8], n)

	## Surface of revolution about the vertical through c. prof: (radius, height) from bottom to top.
	func lathe(key: String, c: Vector3, prof: PackedVector2Array, segs: int, cap := true, phase := 0.0) -> void:
		for j in prof.size() - 1:
			var p0 := prof[j]
			var p1 := prof[j + 1]
			var n2 := Vector2(p1.y - p0.y, -(p1.x - p0.x)).normalized()
			for i in segs:
				var a0 := TAU * i / segs + phase
				var a1 := TAU * (i + 1) / segs + phase
				var d0 := Vector3(cos(a0), 0, sin(a0))
				var d1 := Vector3(cos(a1), 0, sin(a1))
				var n0 := (d0 * n2.x + Vector3.UP * n2.y).normalized()
				var n1 := (d1 * n2.x + Vector3.UP * n2.y).normalized()
				var A := c + d0 * p0.x + Vector3.UP * p0.y
				var B := c + d1 * p0.x + Vector3.UP * p0.y
				var C := c + d1 * p1.x + Vector3.UP * p1.y
				var D := c + d0 * p1.x + Vector3.UP * p1.y
				tri3(key, A, B, C, n0, n1, n1)
				tri3(key, A, C, D, n0, n1, n0)
		if cap and prof[prof.size() - 1].x > 0.001:
			var top := prof[prof.size() - 1]
			for i in segs:
				var a0 := TAU * i / segs + phase
				var a1 := TAU * (i + 1) / segs + phase
				tri(key, c + Vector3.UP * top.y, c + Vector3(cos(a0) * top.x, top.y, sin(a0) * top.x), c + Vector3(cos(a1) * top.x, top.y, sin(a1) * top.x), Vector3.UP)

	## Round bar or pipe from a to b.
	func cyl(key: String, a: Vector3, b: Vector3, r: float, segs := 8, caps := true) -> void:
		var y := (b - a).normalized()
		var ref := Vector3.UP if absf(y.y) < 0.9 else Vector3.RIGHT
		var x := y.cross(ref).normalized()
		var z := x.cross(y)
		for i in segs:
			var a0 := TAU * i / segs
			var a1 := TAU * (i + 1) / segs
			var d0 := x * cos(a0) + z * sin(a0)
			var d1 := x * cos(a1) + z * sin(a1)
			tri3(key, a + d0 * r, a + d1 * r, b + d1 * r, d0, d1, d1)
			tri3(key, a + d0 * r, b + d1 * r, b + d0 * r, d0, d1, d0)
			if caps:
				tri(key, a, a + d0 * r, a + d1 * r, -y)
				tri(key, b, b + d0 * r, b + d1 * r, y)

	func commit(mats: Callable) -> ArrayMesh:
		var mesh := ArrayMesh.new()
		for key in bufs:
			var b: Buf = bufs[key]
			if b.v.is_empty():
				continue
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = b.v
			arr[Mesh.ARRAY_NORMAL] = b.n
			arr[Mesh.ARRAY_TANGENT] = b.t
			arr[Mesh.ARRAY_COLOR] = b.c
			arr[Mesh.ARRAY_TEX_UV] = b.uv
			arr[Mesh.ARRAY_TEX_UV2] = b.uv2
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			mesh.surface_set_material(mesh.get_surface_count() - 1, mats.call(key))
		return mesh

	func triangles() -> int:
		var t := 0
		for key in bufs:
			t += (bufs[key] as Buf).v.size() / 3
		return t

# --- materials ----------------------------------------------------------------------------------

## name: [texture set, parameters]. Textures are CC0 from Poly Haven (tools/fetch_tehran_assets.py).
const MATS := {
	"brick": ["brick", {"scale": 0.5, "normal_depth": 1.06, "antitile": 0.0, "variation": .48, "grime": .91, "streaks": 0.28, "damp": 0.7, "tint": Color(1.12, 1.02, 0.9), "desat": 0.25}],
	"brick2": ["brick2", {"scale": 1.54, "normal_depth": 1.3, "antitile": 0.0, "variation": 0.37, "grime": .97, "streaks": 0.31, "damp": 0.7, "tint": Color(0.98, 0.92, 0.84), "desat": 0.4}],
	"plaster": ["plaster", {"scale": 0.45, "normal_depth": 1.2, "grime": 0.7, "streaks": 0.3, "damp": 0.8, "tint": Color(1.0, 0.94, 0.84), "variation": 0.25}],
	"render": ["concrete", {"scale": 0.3, "normal_depth": 1.0, "grime": 0.8, "streaks": 0.26, "damp": 0.8, "tint": Color(1.05, 0.98, 0.88), "variation": 0.3}],
	"screen": ["plaster", {"screen_inlay": true, "scale": .72, "normal_depth": 1.3, "streaks": 0., "damp": 0., "grime": .32, "variation": .28}],
	"whitewall": ["whitewall", {"room_finish": true, "scale": 0.45, "normal_depth": 0.95, "grime": 0.15, "streaks": 0.05, "damp": 0.25, "tint": Color(.98, .875, .74), "variation": .23}],
	"ceiling": ["whitewall", {"scale": 0.4, "normal_depth": 0.4, "grime": 0.05, "streaks": 0.0, "damp": 0.0, "tint": Color(1.1, 1.07, 1.0), "variation": 0.05}],
	"roof": ["alley", {"scale": 0.28, "normal_depth": 1.0, "grime": 0.7, "streaks": 0.0, "damp": 0.0, "tint": Color(0.95, 0.9, 0.84), "variation": 0.3}],
	"bitumen": ["bitumen", {"scale": 0.35, "normal_depth": 1.2, "grime": 0.4, "streaks": 0.0, "damp": 0.0, "tint": Color(1.0, 0.95, 0.9), "rough_mul": 0.9}],
	"alley": ["alley", {"scale": 0.38, "rough_mul": .61, "normal_depth": 1.36, "grime": 0.5, "streaks": 0.0, "damp": 0.0, "tint": Color(0.92, 0.86, 0.78), "variation": 0.3}],
	"terrazzo": ["terrazzo", {"room_finish": true, "scale": 0.6, "normal_depth": 0.5, "grime": 0.15, "streaks": 0.0, "damp": 0.0, "rough_mul": 0.63, "antitile": 0., "tint": Color(.84, .745, .615)}],
	"tiles": ["tiles", {"scale": 0.8, "normal_depth": 0.8, "grime": 0.3, "streaks": 0.0, "damp": 0.0, "rough_mul": 0.6}],
	"pooltile": ["tiles", {"scale": 1.2, "normal_depth": 0.8, "grime": 0.25, "streaks": 0.0, "damp": 0.0, "rough_mul": 0.5, "tint": Color(0.35, 0.75, 1.05), "variation": 0.1}],
	"rust": ["rust", {"scale": 0.6, "normal_depth": 0.8, "grime": 0.2, "streaks": 0.3, "damp": 0.0, "metal": 0.5, "rough_mul": 0.9}],
	"steel": ["rust", {"scale": 0.8, "normal_depth": 0.6, "grime": 0.2, "streaks": 0.0, "damp": 0.0, "metal": 0.6, "rough_mul": 0.8, "tint": Color(0.36, 0.37, 0.38)}],
	"corrugated": ["corrugated", {"scale": 0.5, "normal_depth": 1.2, "grime": 0.4, "streaks": 0.5, "damp": 0.0, "metal": 0.5}],
	"concrete": ["concrete", {"scale": 0.4, "normal_depth": 1.0, "grime": 0.6, "streaks": 0.24, "damp": 0.5, "tint": Color(0.98, 0.95, 0.9)}],
	"coping": ["concrete", {"scale": 0.7, "normal_depth": 1.3, "grime": 0.8, "streaks": 0.2, "damp": 0.0, "tint": Color(0.92, 0.88, 0.82)}],
	"paving": ["paving", {"scale": .52, "rough_mul": .62, "antitile": 0., "normal_depth": 1.31, "grime": .83, "streaks": 0., "damp": 0., "tint": Color(1.15,1.07,1.)}],
	"parquet": ["parquet", {"scale": 0.5, "normal_depth": 0.5, "grime": 0.1, "streaks": 0.0, "damp": 0.0, "rough_mul": 0.8}],
	"wood": ["../wood", {"scale": 0.6, "normal_depth": 1.0, "grime": 0.3, "streaks": 0.2, "damp": 0.0, "tint": Color(0.85, 0.72, 0.6)}],
	"plank": ["../timber", {"scale": 0.8, "normal_depth": 1.2, "grime": 0.4, "streaks": 0.0, "damp": 0.0, "tint": Color(1.15, 1.0, 0.85)}],
	"stone": ["../rockface", {"scale": 0.8, "normal_depth": 1.0, "grime": 0.4, "streaks": 0.3, "damp": 0.5, "tint": Color(0.95, 0.88, 0.78)}],
}

func _mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m: Material
	if MATS.has(key):
		var spec: Array = MATS[key]
		var sm := ShaderMaterial.new()
		sm.shader = preload("res://scripts/tehran_bitumen.gdshader") if key=="roof" else SURF
		var base := "res://assets/textures/tehran/%s_%s.jpg"
		for k in ["albedo", "normal", "rough"]:
			var kind: String = {"albedo": "color", "normal": "normal", "rough": "rough"}[k]
			sm.set_shader_parameter(k + "_tex", load(base % [spec[0], kind]))
		if key!="roof":
			for p in spec[1]:
				sm.set_shader_parameter(p, spec[1][p])
		m = sm
	else:
		match key:
			"darkglass":
				var g := StandardMaterial3D.new()
				g.albedo_color = Color(0.05, 0.055, 0.06)
				g.roughness = 0.12
				g.metallic = 0.4
				m = g
			"void":
				var v := StandardMaterial3D.new()
				v.albedo_color = Color(0.02, 0.018, 0.016)
				v.roughness = 1.0
				m = v
			_:
				var d := StandardMaterial3D.new()
				d.albedo_color = Color(1, 0, 1)
				m = d
	_mats[key] = m
	return m

func _commit(g: Geo, name: String, shadows := true, vis_end := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = g.commit(_mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if shadows:
		# Render a single untextured depth surface per block instead of re-submitting
		# all finish materials on every cascade. The triangles retain window holes.
		var positions := PackedVector3Array()
		for key in g.bufs:
			positions.append_array(g.bufs[key].v)
		var depth := MeshInstance3D.new()
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = positions
		depth.mesh = ArrayMesh.new()
		depth.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		depth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		mi.add_child(depth)
		if name.begins_with("B") or name in ["Walls", "W1", "SHED"]:
			var oi := OccluderInstance3D.new()
			var oc := ArrayOccluder3D.new()
			var idx := PackedInt32Array()
			# Exclude fine chamfers from CPU rasterisation.
			for i in range(0, positions.size(), 3):
				if (positions[i+1]-positions[i]).cross(positions[i+2]-positions[i]).length_squared() > 0.035:
					idx.append(i)
					idx.append(i+1)
					idx.append(i+2)
			oc.set_arrays(positions, idx)
			oi.occluder = oc
			mi.add_child(oi)
	if vis_end > 0.0:
		mi.visibility_range_end = vis_end
		mi.visibility_range_end_margin = vis_end * 0.1
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	add_child(mi)
	return mi

# --- collision and nav data ---------------------------------------------------------------------

func _shape(size: Vector3, pos: Vector3, basis := Basis.IDENTITY) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.transform = Transform3D(basis, pos)
	_bodies.add_child(cs)

## A ground-floor blocker for the droids' path grid.
func _prop(r: Rect2) -> void:
	if r.size.x > 0.01 and r.size.y > 0.01:
		props.append(r)

func _floor(r: Rect2, y: float) -> void:
	if r.size.x > 0.05 and r.size.y > 0.05:
		floors.append({"rect": r, "y": snappedf(y, 0.001)})

func _link(a: Vector3, b: Vector3) -> void:
	links.append({"a": a, "b": b})

static func _rect(a: Vector3, b: Vector3) -> Rect2:
	return Rect2(minf(a.x, b.x), minf(a.z, b.z), absf(a.x - b.x), absf(a.z - b.z))

# --- walls with openings ------------------------------------------------------------------------

## Opening in a wall: u range along the wall, bottom height, spring height and arch kind
## ("flat", "round", "pointed"). Heights are relative to the wall's base.
static func _op(u0: float, u1: float, lo: float, spring: float, arch := "round") -> Dictionary:
	return {"u0": u0, "u1": u1, "lo": lo, "sp": spring, "arch": arch}

static func _op_top(o: Dictionary, u: float) -> float:
	var w: float = o.u1 - o.u0
	match o.arch:
		"round":
			var c: float = (o.u0 + o.u1) * 0.5
			var r := w * 0.5
			return o.sp + sqrt(maxf(0.0, r * r - (u - c) * (u - c)))
		"pointed":
			var R := w * 0.62
			var cc: float = (o.u0 + R) if u <= (o.u0 + o.u1) * 0.5 else (o.u1 - R)
			return o.sp + sqrt(maxf(0.0, R * R - (u - cc) * (u - cc)))
		"seg":
			var c2: float = (o.u0 + o.u1) * 0.5
			var rise := w * 0.16
			var R2 := (w * w * 0.25 + rise * rise) / (2.0 * rise)
			return o.sp + rise - R2 + sqrt(maxf(0.0, R2 * R2 - (u - c2) * (u - c2)))
	return o.sp

static func _op_apex(o: Dictionary) -> float:
	return _op_top(o, (o.u0 + o.u1) * 0.5)

static func _arch_samples(o: Dictionary) -> Array:
	var out := []
	if o.arch == "flat":
		return out
	var n := 12 if o.arch != "seg" else 6
	for i in range(1, n):
		out.append(lerpf(o.u0, o.u1, float(i) / n))
	return out

## A straight wall from a to b (plan points), from y0 up h, thickness t, with `out` the unit normal of
## the exterior face. Openings are cut right through (or, with fake, recessed to a dark back panel).
## caps: bit 1 end cap at a, bit 2 at b, bit 4 top cap. solid: add collision. ground: add nav props.
func _wallmesh(g: Geo, a: Vector2, b: Vector2, y0: float, h: float, t: float, out: Vector2, ext: String, inn: String,
		ops: Array = [], caps := 4, solid := true, fake := false, ground := false) -> void:
	var L := a.distance_to(b)
	if L < 0.01 or h < 0.01:
		return
	var d := (b - a) / L
	var d3 := Vector3(d.x, 0, d.y)
	var o3 := Vector3(out.x, 0, out.y)
	var recess := 0.16
	var P := func(u: float, y: float, side: float) -> Vector3:
		return Vector3(a.x + d.x * u + out.x * side * t * 0.5, y0 + y, a.y + d.y * u + out.y * side * t * 0.5)
	var cuts := [0.0, L]
	var used := []
	for o in ops:
		if o.u1 <= 0.0 or o.u0 >= L or o.lo >= h:
			continue
		var oo: Dictionary = o.duplicate()
		oo.u0 = clampf(oo.u0, 0.0, L)
		oo.u1 = clampf(oo.u1, 0.0, L)
		used.append(oo)
		cuts.append(oo.u0)
		cuts.append(oo.u1)
	cuts.sort()
	var uniq := []
	for c in cuts:
		if uniq.is_empty() or c - uniq[uniq.size() - 1] > 0.005:
			uniq.append(c)
	g.base = y0
	var back := -1.0 if not fake else 1.0 - 2.0 * recess / t  # where the reveal stops
	for i in uniq.size() - 1:
		var ua: float = uniq[i]
		var ub: float = uniq[i + 1]
		var here := []
		for o in used:
			if o.u0 <= ua + 0.001 and o.u1 >= ub - 0.001:
				here.append(o)
		here.sort_custom(func(p, q): return p.lo < q.lo)
		var us := [ua, ub]
		for o in here:
			for s in _arch_samples(o):
				if s > ua + 0.002 and s < ub - 0.002:
					us.append(s)
		us.sort()
		# Solid bands between openings, bottom to top.
		for k in here.size() + 1:
			var lo_f := func(u: float) -> float: return 0.0
			if k > 0:
				var below: Dictionary = here[k - 1]
				lo_f = func(u: float) -> float: return minf(_op_top(below, u), h)
			var up_v: float = h if k == here.size() else here[k].lo
			var lo_max := 0.0
			for j in us.size() - 1:
				var u0: float = us[j]
				var u1: float = us[j + 1]
				var l0: float = lo_f.call(u0)
				var l1: float = lo_f.call(u1)
				lo_max = maxf(lo_max, maxf(l0, l1))
				if up_v <= maxf(l0, l1) - 0.001:
					continue
				g.quad(ext, P.call(u0, l0, 1.0), P.call(u1, l1, 1.0), P.call(u1, up_v, 1.0), P.call(u0, up_v, 1.0), o3)
				if not fake:
					g.quad(inn, P.call(u0, l0, -1.0), P.call(u1, l1, -1.0), P.call(u1, up_v, -1.0), P.call(u0, up_v, -1.0), -o3)
			if solid and not fake and up_v - lo_max > 0.02:
				var cen: Vector3 = (P.call((ua + ub) * 0.5, (lo_max + up_v) * 0.5, 1.0) + P.call((ua + ub) * 0.5, (lo_max + up_v) * 0.5, -1.0)) * 0.5
				var sz := Vector3(ub - ua, up_v - lo_max, t)
				_shape(sz, cen, Basis(d3, Vector3.UP, d3.cross(Vector3.UP)))
				if ground and lo_max < 0.05 and y0 < 0.05:
					var pa: Vector3 = P.call(ua, 0.0, 1.0)
					var pb: Vector3 = P.call(ub, 0.0, -1.0)
					_prop(_rect(pa, pb))
		# Reveals of each opening in this strip.
		for o in here:
			var lo: float = o.lo
			if lo > 0.001:
				g.quad(ext, P.call(ua, lo, 1.0), P.call(ub, lo, 1.0), P.call(ub, lo, back), P.call(ua, lo, back), Vector3.UP)
			if absf(ua - o.u0) < 0.002:
				var top := minf(_op_top(o, ua), h)
				g.quad(ext, P.call(ua, lo, 1.0), P.call(ua, top, 1.0), P.call(ua, top, back), P.call(ua, lo, back), d3)
			if absf(ub - o.u1) < 0.002:
				var top2 := minf(_op_top(o, ub), h)
				g.quad(ext, P.call(ub, lo, 1.0), P.call(ub, top2, 1.0), P.call(ub, top2, back), P.call(ub, lo, back), -d3)
			for j in us.size() - 1:
				var u0: float = us[j]
				var u1: float = us[j + 1]
				var y0t := minf(_op_top(o, u0), h)
				var y1t := minf(_op_top(o, u1), h)
				if y0t >= h - 0.001 and y1t >= h - 0.001:
					continue
				var n2 := Vector2(y1t - y0t, -(u1 - u0)).normalized()
				var nn := (d3 * n2.x + Vector3.UP * n2.y).normalized()
				g.quad(ext, P.call(u0, y0t, 1.0), P.call(u1, y1t, 1.0), P.call(u1, y1t, back), P.call(u0, y0t, back), nn)
				if fake:
					g.quad("darkglass", P.call(u0, lo, back), P.call(u1, lo, back), P.call(u1, y1t, back), P.call(u0, y0t, back), o3)
	if caps & 1:
		_wall_cap(g, ext, P, 0.0, h, -d3, ops)
	if caps & 2:
		_wall_cap(g, ext, P, L, h, d3, ops)
	if caps & 4:
		g.quad(ext, P.call(0.0, h, 1.0), P.call(L, h, 1.0), P.call(L, h, -1.0), P.call(0.0, h, -1.0), Vector3.UP)
	if solid and fake:
		var cen2: Vector3 = (P.call(L * 0.5, h * 0.5, 1.0) + P.call(L * 0.5, h * 0.5, -1.0)) * 0.5
		_shape(Vector3(L, h, t), cen2, Basis(d3, Vector3.UP, d3.cross(Vector3.UP)))

func _wall_cap(g: Geo, key: String, P: Callable, u: float, h: float, n: Vector3, ops: Array) -> void:
	g.quad(key, P.call(u, 0.0, 1.0), P.call(u, 0.0, -1.0), P.call(u, h, -1.0), P.call(u, h, 1.0), n)

# --- buildings ------------------------------------------------------------------------------------

## The neighbourhood. r: footprint (x, z, width, depth); n: storeys; enter: walk-in house with a stair
## core at `core` [corner, depth axis]; win: side -> lowest storey with windows; doors: [side, centre,
## width] on the ground floor (centre in world x for n/s sides, world z for e/w); gaps: parapet
## gaps [side, from, to] where planks and stairs cross.
var BUILDINGS := [
	{"id": "B1", "r": Rect2(0, 0, 10, 11), "n": 3, "enter": true, "core": ["nw", "z"], "mat": "brick", "win": {"s": 0, "e": 2},
		"doors": [["s", 5.0, 1.3]], "gaps": [["e", 6.9, 8.1]], "arch": "round"},
	{"id": "B2", "r": Rect2(10, 0, 10, 12), "n": 2, "enter": true, "core": ["nw", "z"], "mat": "brick2", "win": {"s": 0},
		"doors": [["s", 15.6, 1.3]], "gaps": [["w", 6.9, 8.1], ["e", 8.9, 10.1], ["s", 11.4, 12.6]], "arch": "pointed"},
	{"id": "B3", "r": Rect2(20, 6, 10, 16), "n": 3, "enter": true, "core": ["ne", "z"], "mat": "brick", "win": {"s": 0, "e": 0, "n": 0, "w": 2},
		"doors": [["s", 24.0, 1.3], ["e", 17.0, 1.3]], "gaps": [["w", 8.9, 10.1], ["e", 14.4, 15.6], ["e", 17.68, 19.22], ["s", 24.4, 25.6]], "arch": "round"},
	{"id": "B4", "r": Rect2(33, 8, 10, 14), "n": 3, "enter": true, "core": ["se", "z"], "mat": "brick2", "win": {"w": 0, "s": 0, "n": 0, "e": 2},
		"doors": [["w", 12.0, 1.3], ["s", 41.5, 1.3]], "gaps": [["w", 14.4, 15.6], ["w", 17.68, 19.22], ["s", 36.4, 37.6], ["e", 9.4, 10.6]], "arch": "seg"},
	{"id": "B5", "r": Rect2(43, 0, 10, 12), "n": 2, "enter": true, "core": ["ne", "z"], "mat": "brick", "win": {"s": 0},
		"doors": [["s", 46.0, 1.3]], "gaps": [["w", 9.4, 10.6], ["e", 7.9, 9.1]], "arch": "pointed"},
	{"id": "B6", "r": Rect2(53, 0, 11, 22), "n": 3, "enter": false, "mat": "render", "win": {"s": 0, "w": 0},
		"doors": [["s", 58.0, 1.4]], "gaps": [["w", 7.9, 9.1], ["s", 56.4, 57.6]], "arch": "flat"},
	{"id": "B7", "r": Rect2(0, 25.5, 10, 11), "n": 2, "enter": true, "core": ["sw", "z"], "mat": "brick2", "win": {"n": 0, "s": 0},
		"doors": [["n", 6.0, 1.3], ["s", 5.6, 1.3]], "gaps": [["e", 29.0, 30.2], ["s", 8.4, 9.6]], "arch": "round"},
	{"id": "B8", "r": Rect2(10, 25.5, 10, 11.5), "n": 2, "enter": true, "core": ["se", "z"], "mat": "brick", "win": {"n": 0, "s": 0},
		"doors": [["n", 14.0, 1.3], ["s", 13.0, 1.3]], "gaps": [["w", 29.0, 30.2], ["e", 30.4, 31.6]], "arch": "pointed"},
	{"id": "B9", "r": Rect2(20, 25.5, 10, 13), "n": 3, "enter": true, "core": ["sw", "z"], "mat": "brick2", "win": {"n": 0, "e": 0, "s": 0, "w": 2},
		"doors": [["n", 26.0, 1.3], ["e", 33.0, 1.3]], "gaps": [["w", 30.4, 31.6], ["n", 24.4, 25.6], ["e", 29.4, 30.6]], "arch": "round"},
	{"id": "B10", "r": Rect2(33, 25.5, 14, 11.5), "n": 3, "enter": true, "core": ["sw", "z"], "mat": "brick", "win": {"w": 0, "n": 0, "e": 0, "s": 0},
		"doors": [["n", 41.0, 1.4], ["w", 29.5, 1.3]], "gaps": [["n", 36.4, 37.6], ["w", 29.4, 30.6], ["e", 30.4, 31.6], ["e",27.86,29.40]], "arch": "seg"},
	{"id": "B11", "r": Rect2(49.5, 25.5, 14.5, 11), "n": 3, "enter": true, "core": ["ne", "z"], "mat": "brick2", "win": {"w": 0, "n": 0, "s": 0},
		"doors": [["w", 33.0, 1.3], ["n", 54.0, 1.4]], "gaps": [["w", 30.4, 31.6], ["w",27.86,29.40], ["n", 56.4, 57.6]], "arch": "pointed"},
	{"id": "W1", "r": Rect2(33, 42, 16.5, 6), "n": 1, "enter": false, "mat": "render", "win": {}, "par": 0.7,
		"doors": [], "gaps": [["n", 39.4, 40.6]], "arch": "flat"},
	{"id": "SHED", "r": Rect2(10.6, 13.0, 3.0, 5.0), "n": 1, "h": 2.7, "enter": false, "mat": "render", "win": {}, "par": 0.35,
		"doors": [], "gaps": [["s", 11.4, 12.6], ["n", 11.4, 12.6]], "arch": "flat"},
]

## Corner frame of a stair core: origin at the inner corner, U across the core, W along the flights.
func _core_frame(bd: Dictionary) -> Dictionary:
	var r: Rect2 = bd.r
	var corner: String = bd.core[0]
	var cx := r.position.x if corner.ends_with("w") else r.end.x
	var cz := r.position.y if corner.begins_with("n") else r.end.y
	var sx := 1.0 if corner.ends_with("w") else -1.0
	var sz := 1.0 if corner.begins_with("n") else -1.0
	var U := Vector3(sx, 0, 0)
	var W := Vector3(0, 0, sz)
	if bd.core[1] == "x":
		U = Vector3(0, 0, sz)
		W = Vector3(sx, 0, 0)
	var o := Vector3(cx + sx * T, 0, cz + sz * T)
	var iw := (r.size.x if absf(U.x) > 0.5 else r.size.y) - 2.0 * T
	var id := (r.size.y if absf(W.z) > 0.5 else r.size.x) - 2.0 * T
	return {"o": o, "U": U, "W": W, "iw": iw, "id": id, "cx": cx, "cz": cz, "sx": sx, "sz": sz}

static func _cp(f: Dictionary, u: float, y: float, w: float) -> Vector3:
	return f.o + f.U * u + f.W * w + Vector3(0, y, 0)

static func _crect(f: Dictionary, u0: float, w0: float, u1: float, w1: float) -> Rect2:
	return _rect(_cp(f, u0, 0, w0), _cp(f, u1, 0, w1))

## Box spanning a core-frame rectangle, from y0 to y1.
func _cbox(g: Geo, f: Dictionary, key: String, u0: float, w0: float, u1: float, w1: float, y0: float, y1: float, faces := 63, keys := {}) -> void:
	var r := _crect(f, u0, w0, u1, w1)
	g.box(key, Vector3(r.get_center().x, (y0 + y1) * 0.5, r.get_center().y), Vector3(r.size.x, y1 - y0, r.size.y), faces, keys)

func _side_of(f: Dictionary, axis: Vector3) -> String:
	if absf(axis.x) > 0.5:
		return "w" if f.sx > 0 else "e"
	return "n" if f.sz > 0 else "s"

## The wall along one side of a building: plan points, outward normal, and where world coordinate c
## along the side sits on the wall.
func _side_wall(r: Rect2, side: String) -> Dictionary:
	var x0 := r.position.x
	var x1 := r.end.x
	var z0 := r.position.y
	var z1 := r.end.y
	match side:
		"n": return {"a": Vector2(x0, z0 + T * 0.5), "b": Vector2(x1, z0 + T * 0.5), "out": Vector2(0, -1), "start": x0, "caps": 3}
		"s": return {"a": Vector2(x0, z1 - T * 0.5), "b": Vector2(x1, z1 - T * 0.5), "out": Vector2(0, 1), "start": x0, "caps": 3}
		"w": return {"a": Vector2(x0 + T * 0.5, z0 + T), "b": Vector2(x0 + T * 0.5, z1 - T), "out": Vector2(-1, 0), "start": z0 + T, "caps": 0}
	return {"a": Vector2(x1 - T * 0.5, z0 + T), "b": Vector2(x1 - T * 0.5, z1 - T), "out": Vector2(1, 0), "start": z0 + T, "caps": 0}

func _building(bd: Dictionary) -> void:
	var r: Rect2 = bd.r
	var n: int = bd.n
	var H: float = bd.get("h", n * STOREY)
	var enter: bool = bd.enter
	var par: float = bd.get("par", 1.0)
	var ext: String = bd.mat
	var g := Geo.new()
	var tint := Color.from_hsv(0.07 + rng.randf_range(-0.02, 0.02), rng.randf_range(0.0, 0.12), rng.randf_range(0.9, 1.05))
	g.color = tint
	var f := _core_frame(bd) if enter else {}
	# Ranges along each side taken by the stair core (and its box on the roof).
	var core_span := {}
	if enter:
		var s_w0 := _side_of(f, f.W)   # the wall at w = 0
		var s_u0 := _side_of(f, f.U)   # the wall at u = 0, along which the flights run
		var along_w0: float = f.cx if s_w0 in ["n", "s"] else f.cz
		var dir_w0: float = f.sx if s_w0 in ["n", "s"] else f.sz
		var along_u0: float = f.cz if s_u0 in ["w", "e"] else f.cx
		var dir_u0: float = f.sz if s_u0 in ["w", "e"] else f.sx
		core_span[s_w0] = [minf(along_w0, along_w0 + dir_w0 * (T + CORE_W + TC)), maxf(along_w0, along_w0 + dir_w0 * (T + CORE_W + TC))]
		core_span[s_u0] = [minf(along_u0, along_u0 + dir_u0 * (T + CORE_D + TC)), maxf(along_u0, along_u0 + dir_u0 * (T + CORE_D + TC))]
		f["s_u0"] = s_u0
		f["s_w0"] = s_w0
	for side in ["n", "s", "w", "e"]:
		var sw := _side_wall(r, side)
		var start: float = sw.start
		var length: float = (sw.a as Vector2).distance_to(sw.b)
		var ops := []
		var doors: Array = bd.doors.filter(func(dd): return dd[0] == side)
		for dd in doors:
			var c: float = dd[1] - start
			ops.append(_op(c - dd[2] * 0.5, c + dd[2] * 0.5, 0.0, 2.25, "round" if bd.arch != "flat" else "flat"))
		var win: Dictionary = bd.win
		if win.has(side):
			var lo_c := start + 0.7 if side in ["n", "s"] else start + 0.35
			var hi_c := start + length - 0.7 if side in ["n", "s"] else start + length - 0.35
			var ranges := [[lo_c, hi_c]]
			if core_span.has(side):
				var cs: Array = core_span[side]
				ranges = [[lo_c, cs[0] - 0.5], [cs[1] + 0.5, hi_c]]
			for rg in ranges:
				var span: float = rg[1] - rg[0]
				if span < 1.4:
					continue
				var count := maxi(1, int((span + 0.6) / 2.9))
				for i in count:
					var c: float = rg[0] + span * (i + 0.5) / count - start
					var w := 1.2 if span / count > 2.2 else 1.0
					for k in range(win[side], n):
						var lo := k * STOREY + (1.15 if k == 0 else 0.95)
						var ok := true
						for o in ops:
							if o.lo < 0.01 and absf((o.u0 + o.u1) * 0.5 - c) < (o.u1 - o.u0) * 0.5 + w * 0.5 + 0.3 and k == 0:
								ok = false
						if ok:
							ops.append(_op(c - w * 0.5, c + w * 0.5, lo, k * STOREY + 2.05, bd.arch))
		# Tall narrow stair windows at the half landings.
		if enter and side == f.s_u0:
			var wc: float = (f.cz if side in ["w", "e"] else f.cx) + (f.sz if side in ["w", "e"] else f.sx) * (T + LAND + FLIGHT + 0.55)
			for k in n:
				var base_y := k * STOREY + 1.6
				ops.append(_op(wc - start - 0.35, wc - start + 0.35, base_y + 0.85, base_y + 1.75, "round" if bd.arch != "flat" else "flat"))
		_wallmesh(g, sw.a, sw.b, 0.0, H, T, sw.out, ext, "whitewall" if enter else ext, ops, sw.caps | 4, true, not enter, enter)
		_facade(sw, ops, H, n, win.has(side) or not enter)
		if not enter:
			# Ground props for a solid block: the whole wall line.
			var pa := Vector3(sw.a.x, 0, sw.a.y) + Vector3(sw.out.x, 0, sw.out.y) * T * 0.5
			var pb := Vector3(sw.b.x, 0, sw.b.y) - Vector3(sw.out.x, 0, sw.out.y) * T * 0.5
			_prop(_rect(pa, pb))
		# Parapet (or stairwell box walls) above the roof.
		var pieces := [[start - (T if side in ["w", "e"] else 0.0), start + length + (T if side in ["w", "e"] else 0.0), par]]
		if side in ["w", "e"]:
			pieces = [[start, start + length, par]]
		if core_span.has(side):
			var cs2: Array = core_span[side]
			var nxt := []
			for p in pieces:
				if cs2[0] > p[0]:
					nxt.append([p[0], minf(p[1], cs2[0]), par])
				if cs2[1] < p[1]:
					nxt.append([maxf(p[0], cs2[1]), p[1], par])
				nxt.append([maxf(p[0], cs2[0]), minf(p[1], cs2[1]), BOX_H])
			pieces = nxt
		for gp in bd.gaps.filter(func(x): return x[0] == side):
			var nxt2 := []
			for p in pieces:
				if p[2] > par + 0.01 or gp[2] <= p[0] or gp[1] >= p[1]:
					nxt2.append(p)
					continue
				if gp[1] > p[0]:
					nxt2.append([p[0], gp[1], p[2]])
				if gp[2] < p[1]:
					nxt2.append([gp[2], p[1], p[2]])
			pieces = nxt2
		for p in pieces:
			if p[1] - p[0] < 0.05:
				continue
			var d2: Vector2 = ((sw.b as Vector2) - (sw.a as Vector2)).normalized()
			var pa2: Vector2 = sw.a + d2 * (p[0] - start)
			var pb2: Vector2 = sw.a + d2 * (p[1] - start)
			var tall: bool = p[2] > par + 0.01
			var box_ops := []
			_wallmesh(g, pa2, pb2, H, p[2], T, sw.out, ext, "plaster" if not tall else "whitewall", box_ops, 7, true)
			if not tall:
				# Coping along the parapet top.
				var mid: Vector2 = (pa2 + pb2) * 0.5
				var lenp := pa2.distance_to(pb2)
				var sz := Vector3(lenp + 0.06, 0.07, T + 0.08) if absf(d2.x) > 0.5 else Vector3(T + 0.08, 0.07, lenp + 0.06)
				g.bbox("coping", Vector3(mid.x, H + p[2] + 0.035, mid.y), sz, 0.02)
	# Roof slab and floors.
	if enter:
		_core(g, bd, f, H)
		var rects := [_crect(f, CORE_W + TC, 0.0, f.iw, f.id), _crect(f, 0.0, CORE_D + TC, CORE_W + TC, f.id)]
		for k in range(0, n + 1):
			var y := k * STOREY
			for rr in rects:
				var rc: Rect2 = rr
				if k == 0:
					g.base = 0.0
					g.box("terrazzo" if (rc.size.x * rc.size.y) > 12.0 else "parquet", Vector3(rc.get_center().x, 0.005, rc.get_center().y), Vector3(rc.size.x, 0.01, rc.size.y), 4)
					continue
				var top_key := "roof" if k == n else "terrazzo"
				g.base = y
				g.box("ceiling", Vector3(rc.get_center().x, y - 0.11, rc.get_center().y), Vector3(rc.size.x, 0.22, rc.size.y), 63, {4: top_key})
				_shape(Vector3(rc.size.x, 0.22, rc.size.y), Vector3(rc.get_center().x, y - 0.11, rc.get_center().y))
				_floor(rc, y)
	else:
		var inner := Rect2(r.position + Vector2(T, T), r.size - Vector2(2 * T, 2 * T))
		g.box("roof", Vector3(inner.get_center().x, H - 0.11, inner.get_center().y), Vector3(inner.size.x, 0.22, inner.size.y), 4)
		_shape(Vector3(r.size.x, H, r.size.y), Vector3(r.get_center().x, H * 0.5, r.get_center().y))
		# Only the landing behind the second flight has standing clearance.
		if bd.id == "SHED": inner = Rect2(inner.position.x, 16.85, inner.size.x, .8)
		_floor(inner, H)
	var mi := _commit(g, bd.id)
	bd["mesh"] = mi
	bd["H"] = H
	bd["frame"] = f

## Dog-leg stair core: per storey a landing, a flight up 1.6 m to the half landing, a flight back up
## to the next landing. Continues to a box on the roof. Invisible ramps under every flight.
func _core(g: Geo, bd: Dictionary, f: Dictionary, H: float) -> void:
	var n: int = bd.n
	var top := H + BOX_H
	# Walls round the core: the side wall (with a door at each landing) and the back wall.
	var side_a := _cp(f, CORE_W + TC * 0.5, 0, 0.0)
	var side_b := _cp(f, CORE_W + TC * 0.5, 0, CORE_D + TC)
	var back_a := _cp(f, 0.0, 0, CORE_D + TC * 0.5)
	var back_b := _cp(f, CORE_W, 0, CORE_D + TC * 0.5)
	var out_side := Vector2(f.U.x, f.U.z)
	var out_back := Vector2(f.W.x, f.W.z)
	var doors := []
	for k in n + 1:
		doors.append(_op(0.1, LAND - 0.05, k * STOREY, k * STOREY + 2.15, "flat"))
	var lower := doors.filter(func(o): return o.lo < H - 0.1)
	_wallmesh(g, Vector2(side_a.x, side_a.z), Vector2(side_b.x, side_b.z), 0.0, H, TC, out_side, "whitewall", "whitewall", lower, 0, true, false, true)
	_wallmesh(g, Vector2(back_a.x, back_a.z), Vector2(back_b.x, back_b.z), 0.0, H, TC, out_back, "whitewall", "whitewall", [], 0, true, false, true)
	var roof_door := [_op(0.1, LAND - 0.05, 0.0, 2.15, "flat")]
	_wallmesh(g, Vector2(side_a.x, side_a.z), Vector2(side_b.x, side_b.z), H, BOX_H, TC, out_side, "plaster", "whitewall", roof_door, 6, true)
	_wallmesh(g, Vector2(back_a.x, back_a.z), Vector2(back_b.x, back_b.z), H, BOX_H, TC, out_back, "plaster", "whitewall", [], 6, true)
	# Box roof with a lip.
	g.base = top
	_cbox(g, f, "ceiling", -T, -T, CORE_W + TC + 0.06, CORE_D + TC + 0.06, top, top + 0.2, 63, {4: "bitumen"})
	_shape_c(f, -T, -T, CORE_W + TC, CORE_D + TC, top, top + 0.2)
	# Ground floor: the flights and half landing block the path grid; the landing stays open.
	_prop(_crect(f, 0.0, LAND, CORE_W, CORE_D))
	# Wall between the flights.
	g.base = 0.0
	_cbox(g, f, "whitewall", 1.1, LAND, 1.2, LAND + FLIGHT, 0.0, H)
	_shape_c(f, 1.1, LAND, 1.2, LAND + FLIGHT, 0.0, H)
	_prop(_crect(f, 1.1, LAND, 1.2, LAND + FLIGHT))
	var steps := 9
	var rise := 1.6 / steps
	var tread := FLIGHT / steps
	for k in n + 1:
		var y := k * STOREY
		if k > 0:
			g.base = y
			_cbox(g, f, "ceiling", 0.0, 0.0, CORE_W, LAND, y - 0.2, y, 63, {4: "terrazzo"})
			_shape_c(f, 0.0, 0.0, CORE_W, LAND, y - 0.2, y)
			_floor(_crect(f, 0.0, 0.0, CORE_W, LAND), y)
			# Doorway through the side wall into the rooms (or out onto the roof).
			_floor(_crect(f, CORE_W, 0.1, CORE_W + TC, LAND - 0.05), y)
		if k == n:
			break
		var ym := y + 1.6
		g.base = ym
		_cbox(g, f, "ceiling", 0.0, LAND + FLIGHT, CORE_W, CORE_D, ym - 0.2, ym, 63, {4: "terrazzo"})
		_shape_c(f, 0.0, LAND + FLIGHT, CORE_W, CORE_D, ym - 0.2, ym)
		_floor(_crect(f, 0.0, LAND + FLIGHT, CORE_W, CORE_D), ym)
		# Flight A up the first strip, flight B back up the second.
		for fl in 2:
			var u0 := 0.0 if fl == 0 else 1.2
			var u1 := 1.1 if fl == 0 else CORE_W
			var yb := y if fl == 0 else ym
			for i in steps:
				var wa := LAND + i * tread if fl == 0 else LAND + FLIGHT - (i + 1) * tread
				var wb := wa + tread
				var yt := yb + (i + 1) * rise
				g.base = yb
				_cbox(g, f, "terrazzo", u0, wa, u1, wb, yt - rise - 0.16, yt, 63 - 8)
			# Soffit under the flight.
			var s0 := _cp(f, (u0 + u1) * 0.5, yb - 0.1, LAND if fl == 0 else LAND + FLIGHT)
			var s1 := _cp(f, (u0 + u1) * 0.5, yb + 1.6 - 0.1, LAND + FLIGHT if fl == 0 else LAND)
			_ramp_box(g, "ceiling", s0, s1, f.U, u1 - u0, 0.12, false)
			# Invisible ramp the feet actually walk on.
			var r0 := _cp(f, (u0 + u1) * 0.5, yb, LAND if fl == 0 else LAND + FLIGHT)
			var r1 := _cp(f, (u0 + u1) * 0.5, yb + 1.6, LAND + FLIGHT if fl == 0 else LAND)
			_ramp_box(null, "", r0, r1, f.U, u1 - u0, 0.1, true)
			var uc := (u0 + u1) * 0.5
			if fl == 0:
				_link(_cp(f, uc, y, 0.6), _cp(f, uc, ym, LAND + FLIGHT + 0.55))
			else:
				_link(_cp(f, uc, ym, LAND + FLIGHT + 0.55), _cp(f, uc, y + STOREY, 0.6))

func _shape_c(f: Dictionary, u0: float, w0: float, u1: float, w1: float, y0: float, y1: float) -> void:
	var r := _crect(f, u0, w0, u1, w1)
	_shape(Vector3(r.size.x, y1 - y0, r.size.y), Vector3(r.get_center().x, (y0 + y1) * 0.5, r.get_center().y))

## A sloping slab whose top face runs from p0 to p1 (centre line), `across` its width direction.
## With collide it is an invisible collision ramp; with g it is drawn.
func _ramp_box(g: Geo, key: String, p0: Vector3, p1: Vector3, across: Vector3, width: float, thick: float, collide: bool) -> void:
	var dn := (p1 - p0).normalized()
	var x := across.normalized()
	var up := dn.cross(x)
	if up.y < 0.0:
		x = -x
		up = dn.cross(x)
	var xf := Transform3D(Basis(x, up, dn), (p0 + p1) * 0.5 - up * thick * 0.5)
	var size := Vector3(width, thick, p0.distance_to(p1))
	if g != null:
		g.obox(key, xf, size)
	if collide:
		_shape(size, xf.origin, xf.basis)

# --- steel stairs, planks, courtyard walls ------------------------------------------------------

## Welded steel stair from a (foot, lower roof or ground) up to top, then a flat grating to b on the
## upper roof, crossing the parapets through a gap.
func _steel_stair(a: Vector3, top: Vector3, b: Vector3, width := 1.0) -> void:
	var g := Geo.new()
	var run := Vector2(top.x - a.x, top.z - a.z)
	var dir := Vector3(run.x, 0, run.y).normalized()
	var side := Vector3(-dir.z, 0, dir.x)
	var slope := rad_to_deg(atan2(top.y - a.y, run.length()))
	assert(slope <= 40.0, "stair too steep: %s" % slope)
	var steps := int(ceil((top.y - a.y) / 0.19))
	var rise := (top.y - a.y) / steps
	var tread := run.length() / steps
	for s in [-1.0, 1.0]:
		var o: Vector3 = side * s * (width * 0.5 + 0.03)
		# Channel stringers and handrails.
		_ramp_box(g, "steel", a + o + Vector3(0, 0.12, 0) - dir * 0.05, top + o + Vector3(0, 0.12, 0), side, 0.05, 0.22, false)
		g.cyl("steel", a + o + Vector3(0, 1.0, 0), top + o + Vector3(0, 1.0, 0), 0.025, 6)
		if absf((b - top).normalized().dot(dir)) > 0.5:
			g.cyl("steel", top + o + Vector3(0, 1.0, 0), b + o + Vector3(0, 1.0, 0), 0.025, 6)
		for k in 4:
			var p: Vector3 = a.lerp(top, k / 3.0) + o
			g.cyl("steel", p, p + Vector3(0, 1.0, 0), 0.02, 6)
		g.cyl("steel", b + o, b + o + Vector3(0, 1.0, 0), 0.02, 6)
	for i in steps:
		var p := a + dir * (tread * (i + 0.5)) + Vector3(0, rise * (i + 1) - 0.02, 0)
		g.bbox("steel", p, Vector3(width, 0.035, tread + 0.02) if absf(dir.z) > 0.5 else Vector3(tread + 0.02, 0.035, width), 0.008)
	# Landing grating to the far roof: straight on, or turning off to one side.
	var flat := b - top
	var len_flat := Vector2(flat.x, flat.z).length()
	var fdir := Vector3(flat.x, 0, flat.z).normalized() if len_flat > 0.05 else dir
	var turn := absf(fdir.dot(dir)) < 0.5
	var g0 := top
	if turn:
		# Square the landing up: it runs along the major axis of the turn, centred on b.
		fdir = Vector3(0, 0, signf(flat.z)) if absf(flat.z) > absf(flat.x) else Vector3(signf(flat.x), 0, 0)
		g0 = (Vector3(b.x, top.y, top.z) if fdir.z != 0.0 else Vector3(top.x, top.y, b.z)) - fdir * width * 0.5
	if len_flat > 0.05:
		var mid := (g0 + b) * 0.5 + Vector3(0, -0.02, 0)
		var glen := g0.distance_to(b)
		var gs := Vector3(width, 0.04, glen) if absf(fdir.z) > 0.5 else Vector3(glen, 0.04, width)
		g.bbox("steel", mid, gs, 0.01)
		_shape(gs + Vector3(0, 0.02, 0), mid + Vector3(0, -0.01, 0))
		if turn:
			# The landing is a floor of its own; the flight's link ends on it.
			var fr := _rect(g0 + Vector3(fdir.z, 0, -fdir.x) * width * 0.5, b - Vector3(fdir.z, 0, -fdir.x) * width * 0.5)
			_floor(fr, top.y)
	_ramp_box(null, "", a, top, side, width, 0.1, true)
	# Nobody walks under the flight or steps onto it from the side: block its footprint on the floor below.
	blockers.append({"rect": _rect(a + side * width * 0.5, top - side * width * 0.5), "y": a.y})
	_commit(g, "SteelStair")
	if turn:
		_link(a - dir * 0.4, top + dir * 0.3)
	else:
		_link(a - dir * 0.4, b)

## Two scaffold boards laid across a gap between roofs at the same height.
func _plank(a: Vector3, b: Vector3) -> void:
	var g := _walkways
	var d := b - a
	var dir := Vector3(d.x, 0, d.z).normalized()
	var side := Vector3(-dir.z, 0, dir.x)
	var length := Vector2(d.x, d.z).length()
	for s in [-0.2, 0.21]:
		var mid: Vector3 = (a + b) * 0.5 + side * s + Vector3(0, 0.02, 0)
		var xf := Transform3D(Basis(side, Vector3.UP, dir).rotated(dir, s * 0.05), mid)
		g.obox("plank", xf, Vector3(0.38, 0.04, length + 0.3 + s))
	_shape(Vector3(0.8, 0.04, length + 0.2) if absf(dir.z) > 0.5 else Vector3(length + 0.2, 0.04, 0.8), (a + b) * 0.5 + Vector3(0, 0.02, 0))

	_link(a - dir * 0.45, b + dir * 0.45)

## Courtyard and yard wall with gates (gaps [from, to] in world coordinate along the wall).
func _lot_wall(g: Geo, a: Vector2, b: Vector2, gates: Array = [], h := 2.8, key := "brick2") -> void:
	var d := (b - a).normalized()
	var along_x := absf(d.x) > 0.5
	var pieces := [[0.0, a.distance_to(b)]]
	for gt in gates:
		var g0: float = (gt[0] - (a.x if along_x else a.y)) * (1.0 if (d.x + d.y) > 0 else -1.0)
		var g1: float = (gt[1] - (a.x if along_x else a.y)) * (1.0 if (d.x + d.y) > 0 else -1.0)
		var lo := minf(g0, g1)
		var hi := maxf(g0, g1)
		var nxt := []
		for p in pieces:
			if hi <= p[0] or lo >= p[1]:
				nxt.append(p)
				continue
			if lo > p[0]:
				nxt.append([p[0], lo])
			if hi < p[1]:
				nxt.append([hi, p[1]])
		pieces = nxt
	for p in pieces:
		var pa: Vector2 = a + d * p[0]
		var pb: Vector2 = a + d * p[1]
		var out := Vector2(d.y, -d.x)
		if h < 3.0:
			# Yard and courtyard walls come down: charges and grenades open them.
			_breakable_wall(pa, pb, h, key)
			continue
		_wallmesh(g, pa, pb, 0.0, h, 0.3, out, key, key, [], 7, true, false, true)
		var mid := (pa + pb) * 0.5
		var lenp := pa.distance_to(pb)
		g.bbox("coping", Vector3(mid.x, h + 0.04, mid.y), Vector3(lenp + 0.06, 0.08, 0.38) if along_x else Vector3(0.38, 0.08, lenp + 0.06), 0.02)

var _caps := {}

func _cap_mesh(width: float) -> BoxMesh:
	var key := snappedf(width, 0.001)
	if not _caps.has(key):
		var box := BoxMesh.new()
		box.size = Vector3(key, 0.08, 0.38)
		_caps[key] = box
	return _caps[key]

## A brick wall made of cells, with its coping in metre lengths that fall with what is under them.
## Its length is rounded up to whole cells so it never stops short of the gatepost or corner.
func _breakable_wall(a: Vector2, b: Vector2, h: float, key: String) -> void:
	var d := (b - a).normalized()
	var length := ceilf(a.distance_to(b) / Wall.CELL - 0.01) * Wall.CELL
	var mid := (a + b) * 0.5
	var pa := mid - d * length * 0.5
	var pb := mid + d * length * 0.5
	_wall(pa, pb, "brick", "bar", [], h)
	var wall: Wall = walls.back()
	var mat := _mat(key)
	var panel: MeshInstance3D = wall.find_children("*", "MeshInstance3D", true, false)[0]
	var skin := func(_w): panel.material_override = mat
	skin.call(wall)
	wall.changed.connect(skin)
	var count := maxi(1, int(ceil(length)))
	var step := length / count
	var stone := _mat("coping" if MATS.has("coping") else key)
	for i in count:
		var cap := MeshInstance3D.new()
		cap.mesh = _cap_mesh(step - 0.008)
		cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cap.material_override = stone
		cap.position = Vector3(-length * 0.5 + step * (i + 0.5), h + 0.04, 0)
		wall.add_child(cap)
		var held: Array[int] = []
		for c in range(int(i * step / Wall.CELL), mini(wall.cols, int(ceil((i + 1) * step / Wall.CELL)))):
			held.append((wall.rows - 1) * wall.cols + c)
		wall._frames.append([cap, held])
	var occluder := OccluderInstance3D.new()
	var shape := BoxOccluder3D.new()
	shape.size = Vector3(length, h, wall.thickness * 0.8)
	occluder.occluder = shape
	occluder.position = Vector3(0, h * 0.5, 0)
	wall.add_child(occluder)
	var full: int = wall.cells.count(1)
	wall.changed.connect(func(_w): occluder.visible = wall.cells.count(1) == full)

# --- the map ----------------------------------------------------------------------------------------

func build() -> void:
	screen_fx = true
	extent = Vector2(64, 48)
	objective = "CLEAR THE ROOFTOPS"
	player_spawn = Vector3(6.0, 0.05, 43.0)
	rng.seed = 1979
	_bodies = StaticBody3D.new()
	_bodies.name = "Collision"
	add_child(_bodies)
	if is_inside_tree():
		get_viewport().use_occlusion_culling = true
	_load_kit()
	_textiles()
	_environment()
	_ground()
	for bd in BUILDINGS:
		_building(bd)
	_yards()
	_breaches()
	_roof_links()
	_jump_lips()
	_far()
	_spawns()
	_roof_plant()
	_city()
	_foliage()
	_garden()
	_commit(_details, "Flashings", false, 68.)
	_details = Geo.new()
	for bd in BUILDINGS:
		if bd.enter:
			for k in bd.n: _room(bd,k)
			_commit(_details,"Millwork",false,23.)
			_details = Geo.new()
	_streets()
	_roof_finish()
	_niches()
	_commit(_details,"Services",false,51.)
	_details = Geo.new()
	_commit(_contact,"Contacts",false)
	_contact = Geo.new()
	_flush_instances()

func _environment() -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	# Sun low in the west-south-west.
	var az := deg_to_rad(250.0)   # compass bearing of the sun
	var el := deg_to_rad(17.0)
	_sun_dir = Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el)).normalized()
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = SKY_SHADER
	sm.set_shader_parameter("pano", load("res://assets/sky/golden.hdr"))
	# The panorama's sun sits at u = 0.6; turn it to our sun's bearing.
	var u_sun := atan2(_sun_dir.x, -_sun_dir.z) / TAU + 0.5
	sm.set_shader_parameter("turn", 0.6 - u_sun)
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = .73
	e.ambient_light_sky_contribution = .17
	e.ambient_light_color = Color(.44,.575,.755)
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = 1.05
	e.glow_enabled = true
	e.glow_intensity = .64
	e.glow_bloom = 0.025
	e.glow_hdr_threshold = 1.9
	e.ssao_enabled = true
	e.ssao_radius = .93
	e.ssao_intensity = 3.22
	e.ssao_power = 2.17
	e.ssao_light_affect = .46
	e.ssao_ao_channel_affect = .51
	e.ssil_enabled = false
	e.ssr_enabled = false
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	e.fog_light_color = Color(0.67, 0.58, 0.49)
	e.fog_light_energy = .78
	e.fog_density = 0.0086
	e.fog_sun_scatter = .47
	e.fog_aerial_perspective = 0.25
	e.fog_sky_affect = 0.0
	e.adjustment_enabled = true
	e.adjustment_contrast = 1.13
	e.adjustment_saturation = 1.035
	environment = e
	we.environment = e
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(1.,.805,.558)
	sun.light_energy = 3.84
	sun.shadow_enabled = true
	sun.shadow_blur = .85
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 41.0
	sun.directional_shadow_split_1 = 0.26
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.shadow_bias = 0.023
	sun.shadow_normal_bias = .55
	add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, -_sun_dir, Vector3.UP)

func _ground() -> void:
	_shape(Vector3(80, 1.0, 64), Vector3(32, -0.5, 24))
	_floor(Rect2(0, 0, 64, 48), 0.0)
	var g := Geo.new()
	g.color = Color(1, 1, 1)
	# Alleys.
	for a in [Rect2(-30, 22, 124, 3.5), Rect2(30, -30, 3, 108), Rect2(47, 25.5, 2.5, 11.5)]:
		g.box("alley", Vector3(a.get_center().x, -0.05, a.get_center().y), Vector3(a.size.x, 0.1, a.size.y), 4)
	# Courtyards and yards.
	for c in [Rect2(0, 11, 10, 11), Rect2(43, 12, 10, 10), Rect2(0, 36.5, 10, 11.5), Rect2(49.5, 36.5, 14.5, 11.5)]:
		g.box("paving", Vector3(c.get_center().x, -0.04, c.get_center().y), Vector3(c.size.x, 0.1, c.size.y), 4)
	for y in [Rect2(10, 12, 10, 10), Rect2(20, 0, 10, 6), Rect2(33, 0, 10, 8), Rect2(10, 37, 10, 11), Rect2(20, 38.5, 10, 9.5), Rect2(33, 37, 16.5, 5)]:
		g.box("roof", Vector3(y.get_center().x, -0.045, y.get_center().y), Vector3(y.size.x, 0.1, y.size.y), 4)
	# Under everything else (inside solid blocks, beyond the map).
	g.box("alley", Vector3(32, -0.08, 24), Vector3(400, 0.1, 400), 4)
	_commit(g, "Ground", false)
	# Invisible walls round the map, high enough that nobody steps off a roof edge.
	for w in [[Vector3(0.4, 40, 50), Vector3(-0.2, 20, 24)], [Vector3(0.4, 40, 50), Vector3(64.2, 20, 24)],
			[Vector3(66, 40, 0.4), Vector3(32, 20, -0.2)], [Vector3(66, 40, 0.4), Vector3(32, 20, 48.2)]]:
		_shape(w[0], w[1])

func _yards() -> void:
	var g := Geo.new()
	# Courtyard, yard and boundary walls. Gates are gaps.
	_lot_wall(g, Vector2(0, 21.85), Vector2(10, 21.85), [[4.3, 5.7]])
	_lot_wall(g, Vector2(10, 12), Vector2(10, 21.7), [])
	_lot_wall(g, Vector2(10, 21.85), Vector2(20, 21.85), [[11.,14.6], [16.0, 17.4]])
	_lot_wall(g, Vector2(29.85, 0), Vector2(29.85, 6), [[2.4, 3.8]])
	_lot_wall(g, Vector2(33.15, 0), Vector2(33.15, 8), [[3.0, 4.4]])
	_lot_wall(g, Vector2(43, 21.85), Vector2(53, 21.85), [[44.,46.6], [47.3, 48.7]])
	_lot_wall(g, Vector2(10, 37), Vector2(10, 48), [])
	_lot_wall(g, Vector2(20, 38.5), Vector2(20, 48), [[40.,43.6]])
	_lot_wall(g, Vector2(29.85, 38.5), Vector2(29.85, 48), [[39.2,42.2],[43.0, 44.4]])
	_lot_wall(g, Vector2(33.15, 37), Vector2(33.15, 42), [[38.8, 40.2]])
	_lot_wall(g, Vector2(49.5, 36.5), Vector2(49.5, 42), [[38.8, 40.2]])
	# Map-edge walls (backdrop houses stand behind them).
	_lot_wall(g, Vector2(0, 47.85), Vector2(30, 47.85), [], 3.4)
	_lot_wall(g, Vector2(49.5, 47.85), Vector2(64, 47.85), [], 3.4)
	_lot_wall(g, Vector2(0.15, 36.5), Vector2(0.15, 48), [], 3.4)
	_lot_wall(g, Vector2(0.15, 11), Vector2(0.15, 22), [], 3.4)
	_lot_wall(g, Vector2(63.85, 36.5), Vector2(63.85, 48), [], 3.4)
	_lot_wall(g, Vector2(20, 0.15), Vector2(30, 0.15), [], 3.4)
	_lot_wall(g, Vector2(33, 0.15), Vector2(43, 0.15), [], 3.4)
	_commit(g, "Walls")

var _walkways := Geo.new()

func _roof_links() -> void:
	# Planks across the alleys between roofs at 9.6 m.
	var y := 3 * STOREY
	_plank(Vector3(29.65, y, 15.0), Vector3(33.35, y, 15.0))
	_plank(Vector3(25.0, y, 21.65), Vector3(25.0, y, 25.85))
	_plank(Vector3(37.0, y, 21.65), Vector3(37.0, y, 25.85))
	_plank(Vector3(29.65, y, 30.0), Vector3(33.35, y, 30.0))
	_plank(Vector3(46.65, y, 31.0), Vector3(49.85, y, 31.0))
	_plank(Vector3(57.0, y, 21.65), Vector3(57.0, y, 25.85))
	_commit(_walkways, "Walkways")
	# Steel stairs from the two-storey roofs up to the three-storey ones.
	var lo := 2 * STOREY
	_steel_stair(Vector3(14.6, lo, 7.5), Vector3(10.35, y, 7.5), Vector3(9.25, y, 7.5))
	_steel_stair(Vector3(15.4, lo, 9.5), Vector3(19.65, y, 9.5), Vector3(20.75, y, 9.5))
	_steel_stair(Vector3(48.4, lo, 8.5), Vector3(52.65, y, 8.5), Vector3(53.75, y, 8.5))
	_steel_stair(Vector3(47.6, lo, 10.0), Vector3(43.35, y, 10.0), Vector3(42.25, y, 10.0))
	_steel_stair(Vector3(15.4, lo, 31.0), Vector3(19.65, y, 31.0), Vector3(20.75, y, 31.0))
	# Yard stair onto the shed, and the bridge stair on up to the roof of B2.
	_steel_stair(Vector3(12.1, 0.0, 21.25), Vector3(12.1, 2.7, 18.0), Vector3(12.1, 2.7, 17.3))
	_steel_stair(Vector3(12.1, 2.7, 16.9), Vector3(12.1, lo, 12.0), Vector3(12.1, lo, 11.3))
	# Courtyard stair from the spawn up to the roof of B7, and the workshop roof.
	_steel_stair(Vector3(9.0, 0.0, 47.0), Vector3(9.0, lo, 36.5), Vector3(9.0, lo, 35.7))
	_steel_stair(Vector3(45.1, 0.0, 41.25), Vector3(40.5, 3.2, 41.25), Vector3(40.0, 3.2, 42.3))
	# B7 and B8 share a roof height: a gap in the parapets joins them.
	_floor(Rect2(9.65, 29.0, 0.7, 1.2), lo)

# --- far scenery ------------------------------------------------------------------------------------

func _far_mat(kind: int, albedo := Color(0.6, 0.6, 0.6)) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FAR
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("snow_line", 445.)
	m.set_shader_parameter("haze", Color(.69,.615,.545))
	m.set_shader_parameter("rock", Color(.27,.25,.28))
	m.set_shader_parameter("haze_density",.00034)
	m.set_shader_parameter("albedo", albedo)
	m.set_shader_parameter("grain", load("res://assets/textures/tehran/concrete_color.jpg"))
	return m

func _far() -> void:
	_mountains()
	_milad()

## The Alborz: a ridged range on an arc from north-west to north-east, 1.6 to 3.6 km out.
func _mountains() -> void:
	var base := FastNoiseLite.new()
	base.seed = 7
	base.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	base.fractal_type = FastNoiseLite.FRACTAL_FBM
	base.fractal_octaves = 4
	base.frequency = 0.00045
	var ridge := FastNoiseLite.new()
	ridge.seed = 11
	ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridge.fractal_octaves = 4
	ridge.frequency = 0.0016
	var detail := FastNoiseLite.new()
	detail.seed = 3
	detail.frequency = 0.006
	detail.fractal_octaves = 3
	var na := 300
	var nr := 56
	var centre := Vector3(32, 0, 24)
	var pts := []
	for j in nr + 1:
		var row := []
		var t := float(j) / nr
		var rr := lerpf(1700.0, 4200.0, t)
		for i in na + 1:
			var ang := lerpf(deg_to_rad(-82.0), deg_to_rad(82.0), float(i) / na)
			var p := centre + Vector3(sin(ang) * rr, 0, -cos(ang) * rr)
			# Foothills first, the main crest about 3 km out, a little lower toward the ends.
			var env := smoothstep(0.0, 0.55, t) * (0.6 + 0.4 * cos(ang * 1.2)) * (1.0 - 0.3 * smoothstep(0.8, 1.0, t))
			var m := clampf(base.get_noise_2d(p.x, p.z) * 0.7 + 0.55, 0.0, 1.0)
			var rg := ridge.get_noise_2d(p.x, p.z) * 0.5 + 0.5
			var h := (m * 430.0 + rg * rg * 110.0 * (0.4 + m)) * env + (detail.get_noise_2d(p.x, p.z) * 0.5 + 0.5) * 18.0
			h += 25.0 * smoothstep(0.0, 0.2, t) - 20.0
			p.y = h*1.65
			row.append(p)
		pts.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in nr:
		for i in na:
			var a: Vector3 = pts[j][i]
			var b: Vector3 = pts[j][i + 1]
			var c: Vector3 = pts[j + 1][i + 1]
			var d: Vector3 = pts[j + 1][i]
			for v in [a, c, b, a, d, c]:
				st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Alborz"
	mi.mesh = st.commit()
	mi.material_override = _far_mat(0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 200.0
	add_child(mi)
	# Damavand: a lone snow cone far to the north-east.
	var g := Geo.new()
	var prof := PackedVector2Array()
	for k in 13:
		var t := k / 12.0
		prof.append(Vector2(lerpf(520.0, 18.0, pow(t, 0.8)), 760.0 * (1.0 - pow(1.0 - t, 1.7)) - 40.0))
	g.lathe("far", Vector3(2300, 0, -2900), prof, 28)
	var dm := MeshInstance3D.new()
	dm.mesh = g.commit(func(_k): return _far_mat(0))
	dm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dm)

## Milad Tower, north-west across the city: octagonal base, tapering concrete shaft, the pod and mast.
func _milad() -> void:
	var at := Vector3.ZERO
	var g := Geo.new()
	var concrete := PackedVector2Array([Vector2(12.0, 0), Vector2(11.0, 6), Vector2(6.5, 14), Vector2(4.6, 18), Vector2(4.3, 40), Vector2(3.9, 70), Vector2(3.6, 84)])
	g.lathe("c", at, concrete, 8, false, PI / 8)
	var pod := PackedVector2Array([Vector2(3.6, 70.5), Vector2(6.5, 72.5), Vector2(8.6, 75.0), Vector2(9.6, 77.5), Vector2(9.8, 80.0),
		Vector2(9.4, 82.5), Vector2(8.2, 84.5), Vector2(9.0, 85.2), Vector2(8.6, 86.4), Vector2(4.5, 87.4), Vector2(3.2, 88.5)])
	g.lathe("g", at, pod, 24)
	var top := PackedVector2Array([Vector2(3.2, 88.5), Vector2(2.6, 93.0), Vector2(1.9, 96.0), Vector2(1.3, 97.0)])
	g.lathe("c", at, top, 16)
	var mast := PackedVector2Array([Vector2(1.1, 97.0), Vector2(0.75, 112.0), Vector2(0.45, 124.0), Vector2(0.22, 132.0), Vector2(0.05, 134.0)])
	g.lathe("m", at, mast, 8)
	g.lathe("l", at + Vector3(0, 133.5, 0), PackedVector2Array([Vector2(0.01, -0.5), Vector2(0.5, 0.0), Vector2(0.01, 0.5)]), 6)
	var mats := {"c": _far_mat(1, Color(0.66, 0.64, 0.6)), "g": _far_mat(2, Color(0.25, 0.3, 0.34)), "m": _far_mat(1, Color(0.75, 0.74, 0.72)), "l": _far_mat(3, Color(1.0, 0.1, 0.05))}
	var mi := MeshInstance3D.new()
	mi.name = "Milad"
	mi.mesh = g.commit(func(k): return mats[k])
	# About 435 m to the mast tip, 1.6 km away to the north-west.
	mi.position = Vector3(-1150, -12, -1050)
	mi.scale = Vector3.ONE * 3.25
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

# --- droids, pickups --------------------------------------------------------------------------------

## Firing positions of the four rooftop snipers (spawns 3, 9, 14 and 35 in main.gd's TEHRAN_PAIRS):
## [post, patrol, heading it watches]. A droid's eye is 1.68 m above the roof and a parapet is 1.0 m
## tall and 0.35 m thick, so an eye d metres behind its inner face only sees street ground more than
## about 14 * (d + 0.35) m out across it. The alley right under a roof is out of sight from anywhere
## on it; a parapet corner that faces open yards or runs down a long street is not. Each post is
## 0.33 m inside such a corner (the path grid needs its cell centre over 0.3 m from the wall, so a
## patrol point, which a droid walks to, is a cell centre). B6 and B10 have one usable corner each,
## and the B10 corner cell itself is taken by a dish, so that post is one cell north of it.
## tests/droid_roles.gd asserts each of these sees enough street.
const SNIPER_ROOFS := {
	# South-west corner: west over the courtyard by B1 and down the main alley to the west.
	"B3": [Vector3(20.82, 9.6, 21.18), [Vector3(20.82, 9.6, 21.18)], Vector3(-1, 0, -0.05)],
	# South-east corner: east over the workshop yard and B11's courtyard; the north-west corner
	# (behind the stair box) looks over the yards by the shed and B1's courtyard instead.
	"B9": [Vector3(29.18, 9.6, 37.82), [Vector3(29.0, 9.6, 37.8), Vector3(21.0, 9.6, 26.2)], Vector3(1, 0, 0.15)],
	# South-west corner: west along the main alley, over the courtyard wall.
	"B6": [Vector3(53.68, 9.6, 21.18), [Vector3(53.68, 9.6, 21.18)], Vector3(-1, 0, 0.12)],
	# South-east corner: over B11's courtyard, where its light partner waits.
	"B10": [Vector3(46.32, 9.6, 35.55), [Vector3(46.32, 9.6, 35.55)], Vector3(0.85, 0, 0.53)],
}

## Where the orange team starts in team games. It used to come from the droid post farthest from
## the player spawn, which was the old B6 sniper post; it stays there now that the sniper moved.
var orange_base := Vector3(58.5, 9.6, 6.0)

func _spawns() -> void:
	droid_spawns = []
	# Inside: the main room of every storey, patrolling along its long side. The houses next to the
	# player's courtyard keep their ground floors empty.
	var skip_ground := ["B7", "B8"]
	var roofs := ["B3", "B5", "B9", "B11"]
	for bd in BUILDINGS:
		if not bd.enter:
			continue
		var f: Dictionary = bd.frame
		var room := _crect(f, CORE_W + TC, 0.0, f.iw, f.id).grow(-0.9)
		for k in range(0, bd.n + 1):
			if k == 0 and bd.id in skip_ground:
				continue
			if k == bd.n and bd.id not in roofs:
				continue
			# Every other storey, so a house never holds a column of droids.
			if (k + int(bd.id.substr(1))) % 2 == 1:
				continue
			if k == bd.n and SNIPER_ROOFS.has(bd.id):
				droid_spawns.append(SNIPER_ROOFS[bd.id].duplicate(true))
				continue
			var y := k * STOREY
			# Alternate ends so stacked droids don't stand in one column.
			var a := room.position if k % 2 == 0 else room.end
			var b := room.end if k % 2 == 0 else room.position
			if room.size.x > room.size.y:
				a.y = room.get_center().y
				b.y = room.get_center().y
			else:
				a.x = room.get_center().x
				b.x = room.get_center().x
			var pa := Vector3(a.x, y, a.y)
			var pb := Vector3(b.x, y, b.y)
			droid_spawns.append([pa.lerp(pb, 0.25), [pa, pb]])
	# Roofs of the solid blocks.
	droid_spawns.append(SNIPER_ROOFS["B6"].duplicate(true))
	droid_spawns.append([Vector3(44.0, 3.2, 45.0), [Vector3(36.0, 3.2, 45.0), Vector3(46.5, 3.2, 45.0)]])
	# Streets and yards.
	for s in [[Vector3(31.5, 0, 4.0), Vector3(31.5, 0, 19.0)], [Vector3(20.0, 0, 23.7), Vector3(28.0, 0, 23.7)],
			[Vector3(42.0, 0, 23.7), Vector3(55.0, 0, 23.7)], [Vector3(48.0, 0, 14.0), Vector3(48.0, 0, 20.0)],
			[Vector3(24.0, 0, 2.0), Vector3(28.0, 0, 4.0)], [Vector3(55.6, 0, 43.3), Vector3(62.0, 0, 45.0)],
			[Vector3(25.0, 0, 41.0), Vector3(27.0, 0, 46.0)], [Vector3(31.5, 0, 32.0), Vector3(31.5, 0, 44.0)]]:
		droid_spawns.append([s[0], [s[0], s[1]]])
	# Spread into the gaps between the houses, on the ground and the roofs.
	for s in [[Vector3(3.0, 0.0, 20.0), Vector3(9.0, 0.0, 20.0)],
			[Vector3(62.0, 9.6, 19.0), Vector3(56.0, 9.6, 19.0)],
			[Vector3(23.0, 6.4, 8.0), Vector3(23.0, 6.4, 14.0)],
			[Vector3(4.0, 9.6, 2.0), Vector3(4.0, 9.6, 8.0)],
			[Vector3(37.0, 9.6, 21.0), Vector3(37.0, 9.6, 27.0)],
			[Vector3(62.0, 0.0, 24.0), Vector3(56.0, 0.0, 24.0)],
			[Vector3(51.0, 6.4, 27.0), Vector3(57.0, 6.4, 27.0)],
			# The bomber paired with the heavy at the alley's east end: at the mouth of the gap
			# between B10 and B11, with a clear lob down the alley, and back into the gap for cover.
			[Vector3(48.2, 0.0, 24.6), Vector3(48.2, 0.0, 30.6)],
			[Vector3(18.0, 6.4, 28.0), Vector3(12.0, 6.4, 28.0)],
			[Vector3(42.0, 0.0, 2.0), Vector3(36.0, 0.0, 2.0)],
			[Vector3(15.0, 0.0, 14.0), Vector3(15.0, 0.0, 20.0)]]:
		droid_spawns.append([s[0], [s[0], s[1]]])
	droid_spawns.append(SNIPER_ROOFS["B10"].duplicate(true))
	# Med kits are not listed here: main.gd scatters them anew every round.
	pickups = [["armor", Vector3(25.0, 9.6 + 0.4, 15.0)], ["ammo", Vector3(40.0, 0.4, 39.0)],
		["ammo", Vector3(14.5, 6.4 + 0.4, 6.0)], ]

# Detail batches. Instance colours are linear multipliers of the baked vertex paint.
var _kit := {}
var _instances := {}
var _windows := {}
var _details := Geo.new()
var _contact := Geo.new()

func _load_kit() -> void:
	var finish := ShaderMaterial.new()
	finish.shader = preload("res://scripts/tehran_finish.gdshader")
	finish.set_shader_parameter("grain", load("res://assets/textures/tehran/concrete_color.jpg"))
	_mats["trim"] = finish
	var city := ShaderMaterial.new()
	city.shader = preload("res://scripts/tehran_city.gdshader")
	city.set_shader_parameter("brick", load("res://assets/textures/tehran/brick_color.jpg"))
	city.set_shader_parameter("plaster", load("res://assets/textures/tehran/concrete_color.jpg"))
	_mats["city"] = city
	var root := (load("res://assets/models/tehran/props.glb") as PackedScene).instantiate()
	for part in root.find_children("*", "MeshInstance3D", true, false):
		var key := String(part.name).get_slice("_", 1)
		if not _kit.has(key): _kit[key] = []
		_kit[key].append([part.mesh, String(part.name).get_slice("_", 0)])
	root.free()

func _instance(mesh: Mesh, xf: Transform3D, mat: Material, tint: Color, distance: float, shadows: bool) -> void:
	# Split short-range batches into small cells so they can be occluded and range culled.
	var cell := Vector2i.ZERO
	if distance > 0.0:
		var size := 12.0 if distance < 26 else 24.0
		cell = Vector2i(floor(xf.origin.x/size), floor(xf.origin.z/size))
	var key := [mesh, mat, cell, distance, shadows]
	if not _instances.has(key): _instances[key] = []
	_instances[key].append([xf, tint])

func _flush_instances() -> void:
	for key in _instances:
		var items: Array = _instances[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = key[0]
		mm.instance_count = items.size()
		for i in items.size():
			mm.set_instance_transform(i, items[i][0])
			mm.set_instance_color(i, items[i][1])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = key[1]
		mi.visibility_range_end = key[3]
		mi.visibility_range_end_margin = 2
		if not key[4]: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	_instances.clear()

const PATINA := Color(.048,.22,.21,.42)
const IRON := Color(.045,.058,.068,.72)
const BRASS := Color(.48,.25,.08,.7)
const SAND := Color(.56,.39,.24,.14)
const ENAMEL := {
	"galv":Color(.42,.52,.58,.7), "steel":IRON, "dark":Color(.055,.145,.19,.56),
	"poly":Color(.69,.76,.78,.35), "white":Color(.76,.72,.65,.46), "iron":IRON,
	"paint":PATINA, "brass":BRASS, "china":Color(.75,.72,.65,.7), "fabric":Color(.41,.055,.04,.02),
	"leaf":Color(1,1,1,.1), "bark":Color(.38,.31,.25,.05), "flower":Color(1,1,1,.1), "cloth":Color(1,1,1,.02)
}

func _item(key: String, p: Vector3, yaw := 0.0, scale_factor := 1.0, tint := Color.WHITE, distance := 0.0, shadows := false) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale_factor), p)
	for part in _kit[key]:
		if part[1]=="crown":
			_instance(part[0],xf,_mat("crown"),tint,distance,shadows)
			continue
		var c: Color = ENAMEL[part[1]] * tint
		_instance(part[0], xf, _mat("trim"), c, distance, shadows)

func _occlude_prop(p: Vector3, size: Vector3) -> void:
	_shape(size, p + Vector3.UP * size.y * .5)
	var r := Rect2(Vector2(p.x-size.x*.5, p.z-size.z*.5), Vector2(size.x,size.z))
	if p.y < .1: _prop(r)
	else: blockers.append({"rect":r, "y":p.y})

# A reusable window kit, authored facing +Z at the outside face. Real open lower lights;
# glazed fans, sandstone archivolt with separate voussoirs and stepped sill.
func _surround(o: Dictionary) -> Mesh:
	var w: float = o.u1-o.u0
	var r := w*.5
	var h: float = o.sp-o.lo
	var door: bool = o.lo == 0.0
	var key := "%s_%.2f_%.2f" % [o.arch,w,h]
	if _windows.has(key): return _windows[key]
	var g := Geo.new()
	var trim := .19 if door else .13
	g.color = SAND
	for side in [-1,1]:
		g.box("trim",Vector3((r+trim*.5)*side,h*.5,.023),Vector3(trim,h,.072))
		g.box("trim",Vector3((r+trim*.5)*side,h,.055),Vector3(trim+.065,.09,.125))
		g.color = PATINA
		g.box("trim",Vector3((r-.027)*side,h*.5,-.105),Vector3(.06,h,.105))
		g.color = SAND
	if not door:
		g.bbox("trim", Vector3(0,-.048,.018),Vector3(w+.45,.11,.35),.019)
		g.color = IRON
		g.box("trim",Vector3(0,-.145,.04),Vector3(w+.29,.082,.15))
		g.color = PATINA
		g.box("trim",Vector3(0,.032,-.1),Vector3(w,.064,.1))
		g.box("trim",Vector3(0,h*.5,-.1),Vector3(.064,h,.084))
		for side in [-1,1]:
			g.box("trim",Vector3(side*r*.5,h*.5,-.118),Vector3(.023,h,.042))
		g.box("trim",Vector3(0,h*.61,-.107),Vector3(w,.037,.053))
		if h < .95:
			g.color = IRON
			for i in 9:
				g.box("trim",Vector3((i-4)*w/9,h*.48,.067),Vector3(.02,h*.96,.023))
			g.box("trim",Vector3(0,h*.49,.067),Vector3(w+.18,.036,.031))
	g.color = PATINA
	g.box("trim",Vector3(0,h,-.105),Vector3(w,.075,.112))
	var peak: float = _op_apex(o) - o.sp
	if peak > .04:
		var apex := Vector3(0,h,-.15)
		var count := 14 if peak > .24 else 8
		for i in count:
			var x0 := -r*cos(PI*i/count)
			var x1 := -r*cos(PI*(i+1)/count)
			var p0 := Vector3(x0, _op_top(o,clampf(x0+o.u0+r,o.u0,o.u1))-o.lo,.071)
			var p1 := Vector3(x1, _op_top(o,clampf(x1+o.u0+r,o.u0,o.u1))-o.lo,.071)
			var q0 := p0 + Vector3(x0/r,(p0.y-h)/peak,0)*trim
			var q1 := p1 + Vector3(x1/r,(p1.y-h)/peak,0)*trim
			g.color = SAND * rng.randf_range(.62,1.18)
			g.quad("trim",p0,p1,q1,q0,Vector3.BACK)
			var normal := Vector3(p1.y-p0.y,x0-x1,0).normalized()
			g.quad("trim",p0,p1,p1+Vector3.FORWARD*.09,p0+Vector3.FORWARD*.09,normal)
			g.quad("trim",q0,q1,q1+Vector3.FORWARD*.09,q0+Vector3.FORWARD*.09,-normal)
			g.color = IRON
			var a := p0+Vector3.FORWARD*.221
			var b := p1+Vector3.FORWARD*.221
			g.color = Color(.022,.095,.122,.28) if i%3 else Color(.18,.062,.017,.35)
			g.tri("trim",a,b,apex,Vector3.BACK)
			g.color = BRASS
			if i%2:
				var v := a-apex
				var crossbar := Vector3(v.y,-v.x,0).normalized()*.011
				var hub := apex+Vector3.BACK*.026
				g.quad("trim",hub-crossbar,hub+crossbar,hub+v+crossbar,hub+v-crossbar,Vector3.BACK)
			g.color = PATINA
			g.cyl("trim",a,b,.033,5,false)
	else:
		g.color = SAND
		g.box("trim",Vector3(0,h+.09,0),Vector3(w+.42,.18,.19))
	_windows[key] = g.commit(_mat)
	return _windows[key]

func _facade(sw: Dictionary, ops: Array, H: float, n: int, visible_side: bool) -> void:
	var face := Vector3(sw.out.x,0,sw.out.y)
	var along := Vector3(absf(face.z),0,absf(face.x))
	var ori := Basis(Vector3.UP.cross(face),Vector3.UP,face)
	var p := Vector3(sw.a.x,0,sw.a.y)+face*T*.5
	var l: float = sw.a.distance_to(sw.b)
	var tone := Color.WHITE
	if rng.randf() < .38: tone = Color(.64,.81,.88)
	for o in ops:
		var center: Vector3 = p+along*((o.u0+o.u1)*.5)+Vector3.UP*o.lo
		_instance(_surround(o),Transform3D(ori,center),_mat("trim"),tone,44,false)
		if o.lo == 0:
			for dir in [-1,1]:
				var hinge: Vector3 = center+ori.x*(o.u1-o.u0)*.5*dir+face*.102
				_item("door",hinge,ori.get_euler().y+(PI if dir<0 else 0.)-dir*.045,1.,tone,37)
		if o.lo > .5 and rng.randf() < .24:
			# Half-open painted plank shutter, straps and battens.
			var xf := Transform3D(ori,center+ori.x*((o.u1-o.u0)*.5+.062)+face*.127)
			for j in 6:
				_details.color = Color(.049,.13,.128,.12)*rng.randf_range(.6,1.35)
				_details.obox("trim",xf.translated_local(Vector3(.042+j*.084,.5,0)),Vector3(.081,1.,.046))
			_details.color = IRON
			for y in [.14,.85]:
				_details.obox("trim",xf.translated_local(Vector3(.244,y,.031)),Vector3(.55,.039,.016))
	if not visible_side: return
	var mid := p + along*l*.5
	for k in n:
		var y := H-STOREY*k
		_details.color = Color(.29,.2,.132,.12)
		_details.obox("trim",Transform3D(ori,mid+Vector3.UP*(y-.089)),Vector3(l,.151,.16))
		_details.color = SAND
		_details.obox("trim",Transform3D(ori,mid+Vector3.UP*(y+.014)),Vector3(l+.12,.072,.26))
		if k==0:
			_details.color = PATINA
			_details.obox("trim",Transform3D(ori,mid+Vector3.UP*(y+.09)),Vector3(l,.084,.11))
			for j in int(l/.34):
				_details.color = SAND*rng.randf_range(.61,1.1)
				_details.obox("trim",Transform3D(ori,p+along*(j*.34+.18)+Vector3.UP*(y-.17)),Vector3(.185,.145,.22))
	# Downpipe offset around the parapet, coupling bands and a parallel conduit.
	var pipe := p+along*.31+face*.145
	_details.color = Color(.165,.165,.14,.6)
	_details.cyl("trim",pipe+Vector3.UP*.16,pipe+Vector3.UP*(H+.28),.064,9)
	_details.cyl("trim",pipe+Vector3.UP*(H+.28),pipe+Vector3.UP*(H+.45)-face*.18,.066,9)
	_details.color = IRON
	for j in int(H/1.4)+1:
		var c := pipe+Vector3.UP*(j*1.4+.17)
		_details.cyl("trim",c,c+Vector3.UP*.061,.083,8)
	_details.cyl("trim",pipe+along*.17,pipe+along*.17+Vector3.UP*(H+.48),.021,6)
	_wire(p+Vector3.UP*(H-.24)+face*.14,p+along*l+Vector3.UP*(H-.26)+face*.14,.35)

func _wire(a: Vector3,b: Vector3,sag: float) -> void:
	var before := a
	_details.color = Color(.021,.018,.014,.18)
	for i in range(1,13):
		var f := i/12.
		var v := a.lerp(b,f)+Vector3.DOWN*4*f*(1-f)*sag
		_details.cyl("trim",before,v,.014,4,false)
		before = v

# The roof plant doubles as cover; keep clean strips through all the link landings.
func _roof_plant() -> void:
	var equipment := [
		["cooler",6,5], ["tank",3,8], ["dish",8.9,2],
		["tanks",17.4,2.3], ["cooler",15.8,5.1], ["dish",11,10],
		["cooler",26.9,13.4], ["cooler",25.7,13.5], ["tank",21.5,18.3], ["dish",28.6,20.6],
		["tanks",36,12.3], ["cooler",40.9,14.6], ["tank",34.7,19.6], ["dish",41.9,11.1],
		["cooler",45.5,5.1], ["tank",48,3.6], ["dish",51,10.8],
		["tanks",56,3.7], ["cooler",61,8], ["cooler",61,9.9], ["tank",55.4,16.2], ["dish",59.1,20.8],
		["cooler",4.4,30], ["tank",6.65,34.8], ["dish",1.3,27.1],
		["cooler",13.6,33.5], ["tanks",14.2,27.6], ["dish",18.7,26.4],
		["tanks",25.6,31.6], ["tank",28.4,36.9], ["cooler",22,28.6], ["dish",21.5,36],
		["cooler",40.3,30.2], ["cooler",39.1,30.2], ["tanks",44.2,27.3], ["tank",37.4,35.3], ["dish",45.8,35.9],
		["cooler",53,29.5], ["tank",59,31.1], ["dish",55,35.4], ["tanks",61.9,34.8],
		["tank",34.8,46.5], ["cooler",42,44], ["dish",47.6,47]]
	for row in equipment:
		var pt := Vector2(row[1],row[2])
		var h := 0.
		for bd in BUILDINGS:
			if bd.r.has_point(pt): h = bd.H
		var p := Vector3(pt.x,h,pt.y)
		var key: String = row[0]
		var size: Vector3 = {"tanks":Vector3(1.64,1.05,.81),"cooler":Vector3(.97,1.22,.96),"tank":Vector3(1.01,1.37,1.01),"dish":Vector3(.36,1.3,.35)}[key]
		var tint := Color.WHITE
		if key == "cooler":
			tint = [Color(.38,.79,1),Color(.6,.94,.9),Color(.94,.74,.59)][rng.randi_range(0,2)]
			_occlude_prop(p+Vector3.FORWARD*.79,Vector3(.44,.91,.69))
		if key == "tank" and rng.randf() < .48: tint = Color(.079,.32,.54)
		_item(key,p,rng.randf_range(-.45,.18) if key=="dish" else 0.,1.,tint,0.,key!="dish")
		_occlude_prop(p,size)
		_shadow(p,size)
		if key == "tank":
			_details.color = Color(.14,.18,.19,.54)
			_details.cyl("trim",p+Vector3(0,.09,.71),p+Vector3(0,.09,1.03),.031)
			_details.cyl("trim",p+Vector3(0,0,1.03),p+Vector3(0,.1,1.03),.032)
	for bd in BUILDINGS:
		if not bd.enter: continue
		var f: Dictionary = bd.frame
		var h: float = bd.H+BOX_H+.2
		_item("antenna",_cp(f,1.12,h,2.),rng.randf_range(-1.2,1.4),rng.randf_range(.75,1.38))
		for j in rng.randi_range(1,3):
			_item("flueb" if j==0 else "flue",_cp(f,.16+.46*j,h,.43),rng.randf_range(-PI,PI),rng.randf_range(.82,1.28))
		if rng.randf() < .7: _item("dish",_cp(f,1.64,h,3.82),-.48,1.28)
		var normal: Vector3 = f.U
		var orient := Basis(Vector3.UP.cross(normal),Vector3.UP,normal)
		var door := _cp(f, CORE_W+TC,bd.H, .675)
		_details.color = PATINA
		for i in [-1,1]:
			_details.box("trim",door+f.W*.61*i+Vector3.UP*1.06,Vector3(.093,2.13,.093))
		_details.obox("trim",Transform3D(orient,door+Vector3.UP*2.18),Vector3(1.4,.11,.15))
		_details.color = IRON
		_details.obox("trim",Transform3D(orient,door+Vector3.UP*2.36+normal*.31),Vector3(1.64,.061,.73))
		# Bolt-on exterior maintenance ladder on the closed end of the stair box.
		var foot := _cp(f,1.,bd.H,CORE_D+TC+.17)
		_details.color = Color(.15,.113,.071,.75)
		for x in [-.3,.3]:
			var bottom: Vector3 = foot+f.U*x
			_details.cyl("trim",bottom,bottom+Vector3.UP*3.35,.026)
			_details.cyl("trim",bottom+Vector3.UP*3.35,bottom+Vector3.UP*3.35-f.W*.32,.027)
		for j in 9:
			var a := foot+Vector3.UP*(.29+j*.315)
			_details.cyl("trim",a-f.U*.3,a+f.U*.3,.021,6,false)
	# Street cable looms and spans between service poles.
	for x in [6,14,22,29,36,45,56,61]:
		for j in 3:
			_wire(Vector3(x+j*.16,4.9+j*.13,22 if x>19 else 21.9),Vector3(x+1.8+j*.12,5.35,25.5),.58+.14*j)
	for z in [10.,18.,28.,35.]:
		for i in 3: _wire(Vector3(30,5.3+i*.09,z),Vector3(33,4.8,z+.45+i*.16),.44+i*.09)
	for z in [22.18,25.3]:
		for x in [3.,13.,26.,38.,51.,62.]:
			_details.color = IRON
			_details.cyl("trim",Vector3(x,0,z),Vector3(x,5.6,z),.068,9)
			_details.box("trim",Vector3(x,5.3,z),Vector3(.096,.096,.68))
		for x in [3.,13.,26.,38.,51.]:
			var x2: float = {3.:13.,13.:26.,26.:38.,38.:51.,51.:62.}[x]
			for i in 3:
				_wire(Vector3(x,5.39,z+i*.12),Vector3(x2,5.39,z+i*.12),rng.randf_range(.35,.95))

func _city() -> void:
	# Instanced perimeter blocks, farther apartments and towers in the smog.
	var city_mesh := Geo.new()
	city_mesh.box("city",Vector3(0,.5,0),Vector3.ONE,55)
	city_mesh.box("city",Vector3(0,1.,0),Vector3(1.035,.025,1.035))
	city_mesh.color = Color(.74,.72,.69,.25)
	city_mesh.box("city",Vector3(.23,1.055,-.22),Vector3(.29,.132,.31))
	var mesh := city_mesh.commit(_mat)
	# Keep skyline variation independent of the later foliage and room placement rolls.
	var skyline := RandomNumberGenerator.new()
	skyline.seed = 2137
	var finishes := [Color(1.,.64,.43), Color(.64,.74,.81), Color(1.,.95,.82), Color(.78,.56,.49)]
	for x in range(-17,23):
		for z in range(-17,21):
			if x>=0 and x<6 and z>=0 and z<4: continue
			var p := Vector3(x*11.+5,0,z*12.+6)
			var dist := p.distance_to(Vector3(32,0,24))
			var high := dist>113 and rng.randf()<.07
			var height := 3.15*rng.randi_range(2,4) if not high else 3.15*rng.randi_range(5,9)
			if dist<49: height = rng.randi_range(2,3)*3.15
			if dist>60: height += .023*(dist-60.)
			if x<0 and z<0 and absf(float(x)/z-1.)<.4:
				height = 6.3 # Keep the sightline to Milad Tower.
			elif dist>52:
				height = maxf(4.2, height + 3.15*skyline.randi_range(-1,2))
			var sz := Vector3(rng.randf_range(7.1,10.8),height,rng.randf_range(9.2,11.6))
			var finish := Color(.94,.83,.74)
			if dist>49: finish = finishes[skyline.randi_range(0,finishes.size()-1)]
			var color := finish*rng.randf_range(.55,1.)
			color.a = 1
			var yaw := rng.randf_range(-.18,.18) if dist>52 else 0.
			# Half turns move the roof hut without turning the window UVs edge-on.
			if dist>71 and skyline.randf()<.5: yaw += PI
			var rot := Basis(Vector3.UP,yaw)
			_instance(mesh,Transform3D(rot*Basis.IDENTITY.scaled(sz),p),_mat("city"),color,0,false)
			if dist<71:
				_item("antenna",p+Vector3(2.7,height*1.12,-2.5),rng.randf_range(0,PI))
				if x%2==0: _item("tank",p+Vector3(-2.3,height*1.01,1.5),0.,1.,Color(.68,.62,.51))

# Poly Haven glTFs. Fuse the submeshes of each appliance by finish, once,
# preserving author normals, UVs and textures. Canonical foot is centre of footprint.
var _stock := {}
func _stock_mesh(key: String) -> Mesh:
	if _stock.has(key): return _stock[key]
	var src: Node = load("res://assets/models/%s/%s.gltf" % [key,key]).instantiate()
	var tools := {}
	for obj in src.find_children("*", "MeshInstance3D", true, false):
		var xf: Transform3D = obj.transform
		var parent: Node = obj.get_parent()
		while parent != src:
			xf = parent.transform * xf
			parent = parent.get_parent()
		for i in obj.mesh.get_surface_count():
			var mat: Material = obj.get_active_material(i)
			if not tools.has(mat):
				if key=="plastic_monobloc_chair_01":
					var paint := mat.duplicate() as StandardMaterial3D
					paint.albedo_color = Color(.57,.51,.42)
					paint.roughness = .84
					paint.metallic_specular = .15
					mat = paint
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				st.set_material(mat)
				tools[mat] = st
			tools[mat].append_from(obj.mesh,i,xf)
	var mesh := ArrayMesh.new()
	for mat in tools:
		tools[mat].commit(mesh)
	_stock[key] = mesh
	src.free()
	return mesh

func _furnish(key: String, p: Vector3, forward: Vector3, height: float, solid := true, distance := 19.) -> Vector3:
	var m := _stock_mesh(key)
	var bb := m.get_aabb()
	var s := height/bb.size.y
	var basis := Basis(Vector3.UP,atan2(forward.x,forward.z)).scaled(Vector3.ONE*s)
	var center := bb.get_center()
	center.y = bb.position.y
	var xf := Transform3D(basis,p-basis*center)
	_instance(m,xf,null,Color.WHITE,distance,key=="plastic_monobloc_chair_01")
	var sz := (xf*bb).size
	if solid:
		_occlude_prop(p,sz*Vector3(.91,1,.91))
		_shadow(p,sz)
	return sz

func _shadow(p: Vector3, size: Vector3) -> void:
	var x := Vector3.RIGHT*(size.x*.66+.13)
	var z := Vector3.BACK*(size.z*.66+.13)
	p.y += .028
	_contact.quad_uv("shade",p-x-z,p+x-z,p+x+z,p-x+z,Vector3.UP,Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN)

func _textiles() -> void:
	var rug := StandardMaterial3D.new()
	rug.albedo_texture = load("res://assets/textures/tehran/medallion.png")
	rug.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	rug.vertex_color_use_as_albedo = true
	rug.roughness = .91
	rug.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats["rug"] = rug
	var shade := ShaderMaterial.new()
	shade.shader = Shader.new()
	shade.shader.code = """shader_type spatial;
render_mode unshaded, blend_mix;
void fragment(){
	vec2 d=abs(UV-vec2(.5))*2.;
	ALPHA=.72*(1.-smoothstep(.35,1.,max(d.x,d.y)+dot(d,d)*.12));
	ALBEDO=vec3(.009,.006,.004);
}"""
	_mats["shade"] = shade
	var glow := StandardMaterial3D.new()
	glow.emission_enabled = true
	glow.emission = Color(1.,.66,.27)
	glow.emission_energy_multiplier = 5.0
	_mats["glow"] = glow

func _carpet(p: Vector3, axis: Vector3, w: float, tint: Color) -> void:
	var z := axis*w*.75
	var x := axis.cross(Vector3.UP)*w*.5
	_details.color = tint
	p.y += .017
	_details.quad_uv("rug",p-x-z,p+x-z,p+x+z,p-x+z,Vector3.UP,Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN)
	_details.color = Color(.57,.46,.35,.1)
	for side in [-1,1]:
		var edge: Vector3 = p+z*side
		for i in 65:
			var a := edge+x*(i/32.-1.)
			var b: Vector3 = a+axis*side*rng.randf_range(.04,.08)
			_details.quad("trim",a,a+x*.019,b+x*.014,b,Vector3.UP)

func _room(bd: Dictionary, floor_index: int) -> void:
	var y := STOREY*floor_index
	var f: Dictionary = bd.frame
	var u: Vector3 = f.U
	var w: Vector3 = f.W
	var width: float = f.iw
	var depth: float = f.id
	var at := func(x: float,z: float) -> Vector3: return _cp(f,x,y,z)
	var choice := rng.randi_range(0,2)
	var c := (width+CORE_W+TC)*.5
	var rug_tint: Color = [Color.WHITE, Color(.79,.69,.48),Color(.63,.79,1)][choice]
	_carpet(at.call(c,depth*.51),w,minf(4.55,depth*.51),rug_tint)
	# Kitchen occupies the return of the L, leaving both stair and street approach clear.
	var stove: Vector3 = at.call(.46,CORE_D+1.14)
	if floor_index==0 and bd.id in ["B3", "B9", "B10"]:
		stove = at.call(.46,CORE_D+1.02)
	_furnish("electric_stove",stove,u,.91,true,14.)
	var cab: Vector3 = at.call(.39,CORE_D+2.38)
	_furnish("painted_wooden_cabinet",cab,u,1.08)
	_item("samovar",cab+Vector3.UP*1.08,atan2(u.x,u.z),.81,Color.WHITE,14)
	var shelf: Vector3 = at.call(CORE_W+TC+.21,2.47)
	_furnish("Shelf_01",shelf,u,2.06)
	# Stacks of old cloth-bound books, irregular heights and brass spine labels.
	for h in [.11,.495,.886,1.28,1.68]:
		var j := -.43
		while j<.4:
			var thick := rng.randf_range(.028,.093)
			var ht := rng.randf_range(.18,.325)
			var book: Vector3 = shelf+w*j+u*.055+Vector3.UP*(h+ht*.5)
			_details.color = [IRON,Color(.21,.045,.021,.04),Color(.21,.18,.067,.1),PATINA][rng.randi_range(0,3)]
			_details.box("trim",book,w.abs()*thick+u.abs()*.19+Vector3.UP*ht)
			_details.color = BRASS
			_details.box("trim",book+u*.097+Vector3.UP*.051,w.abs()*(thick-.006)+u.abs()*.005+Vector3.UP*.016,51)
			j += thick+.006
	# Sitting room. Keep a metre-clear path either side of the droid patrol axis.
	var long_side := width-CORE_W-TC < depth
	var sofa: Vector3 = at.call(width-.57,depth*.47) if long_side else at.call(c,depth-.53)
	var forward := -u if long_side else -w
	if bd.id == "B9" and floor_index==0: sofa -= w*1.94
	if choice!=2:
		_furnish("Sofa_01",sofa,forward,1.03)
	else:
		var yaw := atan2(forward.x,forward.z)
		_item("toshak",sofa,yaw,1.26,rug_tint,21)
		for i in [-1,0,1]:
			_item("poshti",sofa+forward.cross(Vector3.UP)*i*.76-forward*.22+Vector3.UP*.111,yaw,1.2,rug_tint,19)
		_occlude_prop(sofa,forward.abs()*.78+forward.cross(Vector3.UP).abs()*2.33+Vector3.UP*.39)
		_shadow(sofa,forward.abs()*.78+forward.cross(Vector3.UP).abs()*2.33)
	var table := sofa+forward*1.18
	_furnish("WoodenTable_01",table,forward,.5)
	_item("samovar",table+Vector3.UP*.5+forward.cross(Vector3.UP)*.5,1.5,.85,Color.WHITE,15)
	var chair := sofa+forward.cross(Vector3.UP)*1.78+forward*.65
	if floor_index>0 and choice!=2:
		_furnish("ArmChair_01",chair,(sofa-chair+forward*2.).normalized(),1.02,true,14)
	var lamp: Vector3 = at.call(c,depth*.53)
	_pendant(lamp,choice)
	# Deep rooms have a second seating bay under the end windows.
	if depth > 11.3 and floor_index>0:
		var end: Vector3 = at.call(2.7,depth-1.15)
		_carpet(end-w*.82,u,2.4,Color(.82,.68,.49))
		_furnish("Sofa_01",end,-w,1.01)
		var tea := end-w*1.19
		_furnish("WoodenTable_01",tea,-w,.46)
		_item("samovar",tea+Vector3.UP*.46,atan2(-w.x,-w.z),.73,Color.WHITE,15)
		_furnish("ArmChair_01",tea-u*1.62,u-w*.34,1.08)
		_furnish("ArmChair_01",tea+u*1.62,-u-w*.23,1.08)
		_pendant(tea,1)
		var console: Vector3 = at.call(width-.39,depth-2.7)
		_furnish("painted_wooden_cabinet",console,-u,1.13)
		_furnish("Television_01",console+Vector3.UP*1.13,-u,.54,false)
		var h: Vector3 = at.call(width-.07,1.81)+Vector3.UP*1.71
		_tapestry(h,w,1.12)
	if not bd.win.has("e" if u.x>0 else "w") or bd.win.get("e" if u.x>0 else "w",0)>floor_index:
		_tapestry(sofa-forward*.49+Vector3.UP*1.85,w,1.32)
	# Soft drapes flank the windows; folds turn toward the tie-backs.
	if floor_index>0:
		var wall_z: float = bd.r.end.y-T-.103 if w.z>0 else bd.r.position.y+T+.103
		if bd.win.has("s" if w.z>0 else "n"):
			var a := Vector3(bd.r.position.x+.56,y+2.74,wall_z)
			var b := Vector3(bd.r.end.x-.56,y+2.74,wall_z)
			_details.color = BRASS
			_details.cyl("trim",a,b,.024)
			for j in 4:
				var anchor := a.lerp(b,float(j)/3.)
				for i in 18:
					var x := (i-9)*.052
					var a1 := anchor+Vector3.RIGHT*x+w*sin(i*1.74)*.074
					var a2 := anchor+Vector3.RIGHT*(x+.052)+w*sin((i+1)*1.74)*.074
					var b1 := a1-Vector3.UP*2.32-w*.034+Vector3.RIGHT*x*.17
					var b2 := a2-Vector3.UP*2.32-w*.034+Vector3.RIGHT*(x+.052)*.17
					_details.color = Color(.4,.275,.153,.12)*(.86+.28*cos(i*1.74))
					_details.quad("trim",a1,a2,b2,b1,(a2-a1).cross(b1-a1).normalized())
					_details.color = Color(.33,.061,.031,.06)
					_details.quad("trim",b1-w*.004,b2-w*.004,b2-w*.004+Vector3.UP*.08,b1-w*.004+Vector3.UP*.08,-w)
	# Stained timber skirting / plaster cornice.
	var r: Rect2 = bd.r.grow(-T)
	var ctr := Vector3(r.get_center().x,y,r.get_center().y)
	for dir in [Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]:
		var size := Vector3(r.size.x,0,r.size.y)
		var wall: Vector3 = ctr+dir*size*.5
		var run: Vector3 = dir.cross(Vector3.UP).abs()*size
		_details.color = Color(.43,.37,.31,.25)
		_details.box("trim",wall+Vector3.UP*2.909,run+dir.abs()*.17+Vector3.UP*.13)
		_details.color = Color(.12,.061,.031,.17)
		_details.box("trim",wall+Vector3.UP*2.819,run+dir.abs()*.093+Vector3.UP*.047)
		if floor_index>0:
			_details.box("trim",wall+Vector3.UP*.084,run+dir.abs()*.124+Vector3.UP*.192)

func _pendant(p: Vector3,variant: int) -> void:
	var a := p+Vector3.UP*2.35
	_details.color = IRON
	_details.cyl("trim",a,a+Vector3.UP*.65,.012)
	_details.cyl("trim",a+Vector3.UP*.56,a+Vector3.UP*.63,.085)
	_details.color = BRASS if variant==1 else PATINA
	_details.lathe("trim",a,PackedVector2Array([Vector2(.27,.04),Vector2(.28,.065),Vector2(.13,.19),Vector2(.059,.21),Vector2(.049,.28)]),14,false)
	_details.color = Color.WHITE
	_details.lathe("glow",a,PackedVector2Array([Vector2(.02,-.08),Vector2(.083,-.048),Vector2(.106,.01),Vector2(.09,.09)]),12)
	_local_lamp(a-Vector3.UP*.34,4.1,3.35,Color(1.,.65,.34))

func _local_lamp(at: Vector3, radius: float, power: float, tint := Color(1.,.69,.39)) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = at
	lamp.light_color = tint
	lamp.light_energy = power
	lamp.omni_range = radius
	lamp.omni_attenuation = 1.43
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 14
	lamp.distance_fade_length = 6
	add_child(lamp)

func _pool(p: Vector3,x: float,z: float) -> void:
	var dims := Vector3(x+.05,.473,z+.05)
	_occlude_prop(p,dims)
	var footprint := Rect2(p.x-dims.x*.5,p.z-dims.z*.5,dims.x,dims.z)
	blockers.append({"rect":footprint,"y":p.y})
	for spawn in droid_spawns:
		for pt in [spawn[0]]+spawn[1]:
			assert(absf(pt.y-p.y)>.5 or not footprint.grow(.32).has_point(Vector2(pt.x,pt.z)),"Spawn or patrol inside howz")
	_shadow(p,dims)
	_details.color = Color.WHITE
	_details.box("pooltile",p+Vector3.UP*.18,Vector3(x,.36,z))
	for dir in [Vector3.FORWARD,Vector3.BACK,Vector3.LEFT,Vector3.RIGHT]:
		var c: Vector3 = p+dir*(dims*.5-Vector3.ONE*.09)
		var axis: Vector3 = dir.cross(Vector3.UP).abs()
		var edge: Vector3 = axis*(dims-Vector3.ONE*(.35 if abs(dir.x)>.5 else .0))
		var pieces := ceili(edge.length()/.53)
		for j in pieces:
			var mid := c+edge*((j+.5)/pieces-.5)+Vector3.UP*.41
			_details.color = Color(.6,.64,.56,.31)*rng.randf_range(.8,1.16)
			_details.bbox("trim",mid,edge/pieces-axis*.006+dir.abs()*.225+Vector3.UP*.12,.013)
	_details.color = Color.WHITE
	var u := Vector3.RIGHT*(x*.5-.15)
	var v := Vector3.BACK*(z*.5-.15)
	var surface := p+Vector3.UP*.384
	var half := Vector2(u.x,v.z)
	_details.quad_uv("water",surface-u-v,surface+u-v,surface+u+v,surface-u+v,Vector3.UP,-half,Vector2(half.x,-half.y),half,Vector2(-half.x,half.y))
	_details.color = BRASS
	_details.lathe("trim",p,PackedVector2Array([Vector2(.125,.38),Vector2(.085,.49),Vector2(.063,.53),Vector2(.055,.61)]),12)
	for i in 10:
		var dir := Vector3.BACK.rotated(Vector3.UP,TAU*i/10.)
		for j in 6:
			var a := j/6.
			var b := (j+1)/6.
			_details.cyl("stream",p+dir*a*.66+Vector3.UP*(.59+.99*a-1.21*a*a),p+dir*b*.66+Vector3.UP*(.59+.99*b-1.21*b*b),.008,4,false)

func _line(a: Vector3,b: Vector3) -> void:
	_wire(a,b,.36)
	var flat := (b-a)*Vector3(1,0,1)
	var n := int(flat.length()/1.11)
	var yaw := atan2(-flat.z,flat.x)
	for i in range(1,n):
		var t := float(i)/n
		var p := a.lerp(b,t)-Vector3.UP*t*(1.-t)*1.44
		var key: String = ["towel","trousers","shirt","shirt","sheet"][rng.randi_range(0,4)]
		if key=="sheet" and i%2==1: key="shirt"
		var tint: Color = [Color(.89,.86,.78),Color(.38,.047,.038),Color(.055,.125,.21),Color(.34,.45,.47),Color(.84,.51,.17)][rng.randi_range(0,4)]
		_item(key,p,yaw+rng.randf_range(-.14,.14),.94,tint,37)
		_details.color = Color(.51,.33,.19,.14)
		for k in [-1,1]:
			_details.box("trim",p+flat.normalized()*k*.19,Vector3(.023,.085,.04))

func _garden() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/tehran_water.gdshader")
	mat.set_shader_parameter("ripples",load("res://assets/textures/tehran/concrete_normal.jpg"))
	mat.set_shader_parameter("tile",load("res://assets/textures/tehran/tiles_color.jpg"))
	_mats["water"] = mat
	var jet := StandardMaterial3D.new()
	jet.albedo_color = Color(.27,.5,.55)
	jet.roughness = .45
	_mats["stream"] = jet
	_pool(Vector3(5.32,0,16.5),3.85,2.7)
	_pool(Vector3(2.84,0,40.),3.33,2.25)
	_pool(Vector3(58.8,0,40.7),4.25,2.5)
	for tree in [["tree0",1.75,13.5,1.12],["tree1",8.52,14.15,1.],["cypress",1.48,19.64,.98],
			["tree0",1.45,37.86,1.12],["cypress",1.4,45.,1.1],["tree1",51.22,19.81,1.1],
			["tree1",54,41.,1.3],["cypress",62.3,38.,1.],["tree0",23.7,44.7,1.1],["cypress",17.7,16.3,1.03]]:
		var p := Vector3(tree[1],0,tree[2])
		_item(tree[0],p,rng.randf_range(-PI,PI),tree[3],Color.WHITE,39,true)
		_occlude_prop(p,Vector3(.71,2.4,.71))
		_details.color = Color(.24,.137,.074,.23)
		_details.lathe("trim",p,PackedVector2Array([Vector2(.58,0),Vector2(.61,.23),Vector2(.65,.27),Vector2(.65,.32),Vector2(.53,.33),Vector2(.51,.23)]),16)
		_shadow(p,Vector3(1.48,.34,1.48))
	for row in [[1.8,17.8],[2.4,18.1],[2.1,17.44],[7.82,12.],[7.28,12.1],[6.87,12.15],[7.75,18.21],
			[3.31,37.05],[3.94,37.1],[4.35,37.36],[7.19,37.31],[7.06,38.1],[7.59,37.76],[1.01,42.4],
			[51.3,14.43],[51.85,15.12],[57.3,43.5],[56.7,43.65],[21.6,19.5],[22.2,19.36]]:
		var p := Vector3(row[0],0,row[1])
		if row[0]>20 and row[0]<23: p.y = 9.6
		var s := rng.randf_range(1.,1.76)
		_details.color = Color(.37,.114,.054,.21)*rng.randf_range(.61,1.28)
		_details.lathe("trim",p,PackedVector2Array([Vector2(.12*s,0.),Vector2(.161*s,.238*s),Vector2(.18*s,.24*s),Vector2(.18*s,.29*s),Vector2(.154*s,.29*s),Vector2(.15*s,.26*s)]),12)
		_item("geranium",p+Vector3.UP*.25*s,0,s,Color.WHITE,21)
		_shadow(p,Vector3(.28*s,.1,.28*s))
	for pair in [[Vector3(.3,5.34,40),Vector3(9.8,5.78,38.45)], [Vector3(1.,4.56,16.),Vector3(9.9,4.27,13.7)],
			[Vector3(10,6.06,19.5),Vector3(20,6.58,16.8)], [Vector3(15,5.1,22),Vector3(16.5,4.44,25.5)],
			[Vector3(22,5.15,22),Vector3(24.,5.5,25.5)],[Vector3(38,5.5,22),Vector3(41,5.35,25.5)],
			[Vector3(30,5.95,12.9),Vector3(33,5.48,10.52)],[Vector3(30,5.15,28.46),Vector3(33,5.21,27.91)],
			[Vector3(43,4.5,18.9),Vector3(53.,5.1,20.71)],[Vector3(26.,10.55,8.),Vector3(21.,10.57,6.22)]]:
		_line(pair[0],pair[1])
	for p in [Vector3(1.33,0,16), Vector3(2.55,0,13.23), Vector3(8.92,0,19.03),Vector3(2.7,0,45.4),Vector3(52,9.6,34.65),Vector3(5.1,6.4,27.6)]:
		_furnish("plastic_monobloc_chair_01",p,Vector3.BACK.rotated(Vector3.UP,rng.randf_range(-PI,PI)),.91,true,21)

func _tapestry(center: Vector3, axis: Vector3, width: float) -> void:
	var x := axis*width*.5
	var y := Vector3.UP*width*.67
	_details.color = Color(.83,.8,.74)
	_details.quad_uv("rug",center-x+y,center+x+y,center+x-y,center-x-y,Vector3.RIGHT,Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN)
	_details.color = BRASS
	_details.cyl("trim",center-x*1.19+y,center+x*1.19+y,.026)
	_details.cyl("trim",center-x*1.04-y,center+x*1.04-y,.017)

# Wall.gd still owns the cells, damage, collision and grid updates. Its mesh is
# regenerated after each cut; reapply our worn masonry instead of the sci-fi finish.
func _partition(a: Vector2,b: Vector2,level_y: float,inside := false) -> void:
	_wall(a,b,"drywall" if inside else "brick","bar",[],STOREY if inside else 2.8)
	var wall: Wall = walls.back()
	wall.position.y = level_y
	var mat := _mat("screen" if inside else "brick")
	var panel: MeshInstance3D = wall.find_children("*", "MeshInstance3D", true, false)[0]
	var skin := func(_w): panel.material_override = mat
	skin.call(wall)
	wall.changed.connect(skin)

func _breaches() -> void:
	# Thin sections in the yard walls give the alley a second way in.
	_partition(Vector2(11.,21.85),Vector2(14.6,21.85),0.)
	_partition(Vector2(44.,21.85),Vector2(46.6,21.85),0.)
	_partition(Vector2(20.,40.),Vector2(20.,43.6),0.)
	_partition(Vector2(29.85,39.2),Vector2(29.85,42.2),0.)
	# Short, destructible kitchen screens. No permanent trim across the opening.
	for bd in BUILDINGS:
		if not bd.id in ["B1","B3","B4","B8","B9","B10","B11"]: continue
		var f: Dictionary = bd.frame
		for k in [0,1]:
			var a := _cp(f,CORE_W+.07,k*STOREY,CORE_D+TC)
			var b: Vector3 = a + f.W*3.4
			_partition(Vector2(a.x,a.z),Vector2(b.x,b.z),a.y,true)

# Small street hardware in one finish; ornamental enamel number plates, conduit,
# perforated light shades and gas connections along the base of the wall.
func _sconce(p: Vector3,n: Vector3,hot := true) -> void:
	var a := p+n*.29
	var g := _details
	g.color = IRON
	g.cyl("trim",p-n*.02,p+n*.073,.102,10)
	g.cyl("trim",p,a,.027,6)
	g.cyl("trim",a+Vector3.UP*.024,a-Vector3.UP*.17,.033)
	g.color = Color(.12,.09,.06,.7)
	g.lathe("trim",a,PackedVector2Array([Vector2(.2,-.188),Vector2(.205,-.168),Vector2(.093,-.071),Vector2(.052,-.058)]),12,false)
	g.lathe("trim",a,PackedVector2Array([Vector2(.024,-.44),Vector2(.093,-.381),Vector2(.1,-.365)]),12)
	for i in 6:
		var d := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/6.)
		g.cyl("trim",a+d*.092-Vector3.UP*.37,a+d*.126-Vector3.UP*.16,.008,4,false)
	g.color = Color.WHITE
	g.lathe("glow",a,PackedVector2Array([Vector2(.069,-.38),Vector2(.107,-.185)]),10)
	if hot: _local_lamp(a+n*.12-Vector3.UP*.37,3.46,1.63)

func _address(p: Vector3,n: Vector3,idx: int) -> void:
	var x := Vector3.UP.cross(n)
	var xf := Transform3D(Basis(x,Vector3.UP,n),p+n*.042)
	_details.color = Color(.61,.61,.55,.26)
	_details.obox("trim",xf,Vector3(.37,.219,.032))
	_details.color = Color(.018,.067,.23,.52)
	_details.obox("trim",xf.translated_local(Vector3(0,0,.018)),Vector3(.34,.197,.013))
	# Hand-drawn numerals ۱ ۲ ۵ ۷ ۸ ۹
	var strokes := [[[2,4],[2.6,2],[2.9,0]],[[.5,3],[.9,2.7],[1.4,2.8],[1.9,3.8],[1.45,2.25],[.9,2.76],[1.35,0]],[[2,3.9],[.5,1.6],[.6,.35],[1.4,.3],[2,.85],[2.5,.28],[3.38,.5],[3.4,1.4],[2,3.9]],[[.2,3.8],[2,.18],[3.8,3.8]],[[.2,.2],[2,3.78],[3.8,.2]],[[2.9,.18],[1.95,3.6],[.92,3.1],[.77,2.06],[1.54,1.68],[2.47,1.78]]]
	_details.color = Color(.82,.86,.79,.14)
	for k in 2:
		var path: Array = strokes[(idx+3*k)%6]
		var last := Vector3.ZERO
		for pt in path:
			var next := xf*Vector3((pt[0]-2)*.032+.071*(2*k-1),(pt[1]-2)*.03,.028)
			if last!=Vector3.ZERO: _details.cyl("trim",last,next,.01,5)
			last = next

func _gas(p: Vector3, n: Vector3) -> void:
	var x := Vector3.UP.cross(n)
	var g := _details
	p += n*.116
	var col := Color(.41,.245,.052,.35)
	g.color = col
	g.cyl("trim",p,p+Vector3.UP*1.26,.034)
	g.cyl("trim",p+Vector3.UP*1.25,p+Vector3.UP*1.25+x*.71,.032)
	g.cyl("trim",p+x*.696+Vector3.UP*1.25,p+x*.696+Vector3.UP*2.88,.03)
	g.cyl("trim",p+x*.696+Vector3.UP*2.88,p+x*.696-n*.129+Vector3.UP*2.88,.03)
	for h in [.27,.97,1.17]:
		g.cyl("trim",p+Vector3.UP*h,p+Vector3.UP*(h+.041),.054,7)
	var c := p+x*.324+Vector3.UP*1.15
	g.color = Color(.23,.275,.28,.59)
	g.bbox("trim",c,x.abs()*.312+n.abs()*.187+Vector3.UP*.367,.026)
	g.color = IRON
	g.cyl("trim",c,c+n*.118,.113,14)
	g.color = Color(.43,.392,.355,.21)
	g.cyl("trim",c+n*.118,c+n*.125,.087,14)
	g.color = IRON
	g.cyl("trim",c+n*.13,c+n*.13+x*.061+Vector3.UP*.031,.008,4)
	g.color = Color(.31,.022,.01,.45)
	g.cyl("trim",p+Vector3.UP*.67,p+Vector3.UP*.67+n*.094,.025)
	g.cyl("trim",p+Vector3.UP*.67+n*.094-x*.094,p+Vector3.UP*.67+n*.094+x*.094,.017)

func _streets() -> void:
	var i := 0
	for bd in BUILDINGS:
		for d in bd.doors:
			var sw := _side_wall(bd.r,d[0])
			var n := Vector3(sw.out.x,0,sw.out.y)
			var x := Vector3.UP.cross(n)
			var p: Vector3 = Vector3(sw.a.x,0,sw.a.y)+n*T*.5+x.abs()*(d[1]-sw.start)
			var side := -1. if i%3==0 else 1.
			if bd.id=="B7": side = -1.
			var lamp := p+x*1.01*side+Vector3.UP*2.44
			_sconce(lamp,n)
			_address(lamp-Vector3.UP*.68,n,i)
			i+=1
			_details.color = Color(.22,.205,.18,.1)
			_details.bbox("trim",p+n*.136+Vector3.UP*.025,x.abs()*1.64+n.abs()*.358+Vector3.UP*.051,.013)
	for a in [Vector3(15.86,2.75,22),Vector3(45.1,2.88,22),Vector3(3.79,2.69,22),Vector3(52.3,2.58,22)]:
		_sconce(a,Vector3.BACK)
	for a in [Vector3(18.13,0,22),Vector3(7.2,0,22),Vector3(25.51,0,22),Vector3(34.21,0,22),Vector3(49.3,0,22),Vector3(3.21,0,36.5),Vector3(2,0,11),Vector3(8.,0,11)]:
		_gas(a,Vector3.BACK)
	for a in [Vector3(16.47,0,25.5),Vector3(8.35,0,25.5),Vector3(22.41,0,25.5),Vector3(37.66,0,25.5)]:
		_gas(a,Vector3.FORWARD)
	# Open steel drains, grates with a dark channel between, uneven stone edging.
	for z in [22.37,25.13]:
		var c := Vector3(32,.011,z)
		_details.color = Color(.027,.023,.018,.25)
		_details.box("trim",c,Vector3(64,.008,.27),4)
		for j in 96:
			var q := Vector3(j*2./3.+.33,.027,z)
			if j%4==0:
				_details.color = IRON
				for k in 9:
					_details.box("trim",q+Vector3.RIGHT*(k-4)*.073,Vector3(.034,.029,.294),55)
			for side in [-1,1]:
				_details.color = Color(.24,.225,.206,.11)*rng.randf_range(.53,1.24)
				_details.box("trim",q+Vector3.BACK*side*.19,Vector3(.661,.051,.127),55)
	for col in [Vector3(10.27,0,22.41),Vector3(17.64,0,24.76),Vector3(14.23,0,22.66),Vector3(27.91,0,22.51),Vector3(40.62,0,24.93),Vector3(52.17,0,22.51),Vector3(31.,0,10.3),Vector3(32.52,0,32.26),Vector3(59,0,46.9)]:
		_stack(col)
	# Painted steel roll-up shutters on the workshop.
	for x in [34.84,37.56,47.42]:
		_furnish("rollershutter_door",Vector3(x,0,41.89),Vector3.FORWARD,2.74,false,32.)
	for row in [[18.89,0,18.8],[30.26,0,10.58],[33.28,0,4.76],[9.68,0,17.03],[49.9,0,40.78],]:
		var p := Vector3(row[0],row[1],row[2])
		_furnish("utility_box_01",p,Vector3.RIGHT,1.28,false,22.)
		_shadow(p,Vector3(.45,1,.66))
	_litter()

func _stack(p: Vector3) -> void:
	# Timber packing cases, lath sides, corner cleats and a faded stripe.
	var count := 1 if rng.randf()<.45 and p.x>19. else 2
	var mesh := _case_mesh()
	for i in count:
		var xf := Transform3D(Basis(Vector3.UP,rng.randf_range(-.14,.14)),p+Vector3.UP*i*.56)
		_instance(mesh,xf,null,Color.WHITE,33.,true)
	_occlude_prop(p,Vector3(.96,count*.56,.7))
	_shadow(p,Vector3(1.,.52,.76))

var _packing_case: Mesh
func _case_mesh() -> Mesh:
	if _packing_case!=null: return _packing_case
	var g := Geo.new()
	for i in 4:
		g.color = Color(.84,.76,.57)*(.79+i*.063)
		g.box("plank",Vector3(0,.069+i*.14,0),Vector3(.903,.132,.65))
	for x in [-.397,.397]:
		for z in [-.35,.35]:
			g.color = Color(.77,.73,.59)
			g.box("plank",Vector3(x,.28,z),Vector3(.096,.56,.06))
			g.color = IRON
			for y in [.072,.49]:
				g.cyl("trim",Vector3(x,y,z),Vector3(x,y,z*1.097),.016,6)
	for z in [-.346,.346]:
		g.color = Color(.67,.61,.49)
		g.obox("plank",Transform3D(Basis(Vector3.BACK,.56),Vector3(0,.28,z)),Vector3(.745,.099,.048))
	_packing_case = g.commit(_mat)
	return _packing_case

func _litter() -> void:
	# Small windrows of leaf litter, mortar fragments and grit, grouped by alley section.
	var chips := Geo.new()
	var leaves := Geo.new()
	chips.color = Color(.31,.225,.139,.04)
	chips.lathe("trim",Vector3.ZERO,PackedVector2Array([Vector2(.035,0),Vector2(.043,.013),Vector2(.013,.033)]),5)
	leaves.color = Color(.41,.18,.04,.05)
	for i in [-1,1]:
		leaves.quad("trim",Vector3(-.061,.007,0),Vector3(-.016,.016,.032*i),Vector3(.048,.026,.022*i),Vector3(.073,.014,0),Vector3.UP)
	var models := [chips.commit(_mat),leaves.commit(_mat)]
	for j in 226:
		var p := Vector3(rng.randf_range(0,64),.012,22.2 if j%2==0 else 25.28)
		if j%4==0: p = Vector3(30.31 if j%8==0 else 32.72,.013,rng.randf_range(0,48))
		if j%3==0: p = Vector3(rng.randf_range(.3,9.85),.014,rng.randf_range(11.3,21.69) if j%2==1 else rng.randf_range(36.9,47.7))
		for k in rng.randi_range(5,18):
			var xf := Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*rng.randf_range(.34,1.1)),p+Vector3(rng.randfn(0,.39),0,rng.randfn(0,.27)))
			var tint := Color(.87,1.,.77)*rng.randf_range(.28,1.04)
			_instance(models[k%2],xf,_mat("trim"),tint,17,false)

func _roof_finish() -> void:
	for bd in BUILDINGS:
		if not bd.enter: continue
		var f: Dictionary = bd.frame
		var n: Vector3 = f.U
		var w: Vector3 = f.W
		var h: float = bd.H
		var door := _cp(f,CORE_W+TC,h,.68)
		_sconce(door+w*1.18+Vector3.UP*2.19,n)
		_gas(door+w*2.22,n)
		var back := _cp(f,CORE_W+TC,h,3.81)
		_furnish("utility_box_01",back+n*.16,n,1.06,false,30.)
		# Overlapping sheet-metal flashing below the eaves. Dark bitumen patching along the foot.
		_details.color = IRON
		var fascia := _cp(f,CORE_W+TC,h+2.73,2.17)
		_details.box("trim",fascia,w.abs()*4.86+n.abs()*.201+Vector3.UP*.109)
		_details.box("trim",_cp(f,1.03,h+2.73,CORE_D+TC),w.abs()*.201+n.abs()*2.91+Vector3.UP*.109)
		_details.color = Color(.081,.068,.062,.12)
		_details.box("trim",_cp(f,CORE_W+TC,h+.107,2.91),w.abs()*3.28+n.abs()*.075+Vector3.UP*.214)
		_details.box("trim",_cp(f,1.04,h+.107,CORE_D+TC),w.abs()*.075+n.abs()*2.81+Vector3.UP*.214)
		# Lines are clipped to the wall at each end, with a shallow droop.
		_wire(door+w*1.18+n*.14+Vector3.UP*2.19,back+n*.095+Vector3.UP*2.48,.25)
		_wire(back+n*.095+Vector3.UP*2.48,back+n*.095+Vector3.UP*.89,.08)
		var rect: Rect2 = bd.r.grow(-T)
		var ct := Vector3(rect.get_center().x,h,rect.get_center().y)
		for dir in [Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]:
			var span := Vector3(rect.size.x,0,rect.size.y)
			var axis: Vector3 = dir.cross(Vector3.UP).abs()
			var ln := axis.dot(span)
			var a: Vector3 = ct+dir*span*.5-axis*ln*.5
			for i in ceili(ln):
				_shadow(a+axis*(i+.5),axis*1.54+dir.abs()*.66)
	for p in [Vector3(38.1,9.6,30.28),Vector3(42.35,9.6,27.38),Vector3(22.59,9.6,17.47),Vector3(16.88,6.4,27.29),Vector3(49.86,6.4,2.41),Vector3(6.72,9.6,8.51),Vector3(57.71,9.6,34.7)]:
		_stack(p)
	for path in [[Vector3(40.3,9.6,30.2),Vector3(43.32,9.6,27.41),.55],[Vector3(39.1,9.6,30.2),Vector3(36.1,9.6,33.2),.18],[Vector3(26.9,9.6,13.5),Vector3(28.43,9.6,11.07),.39],[Vector3(6.,9.6,5.),Vector3(3.91,9.6,6.55),.38]]:
		var previous: Vector3 = path[0]+Vector3.UP*.031
		for i in range(1,29):
			var p: Vector3 = path[0].lerp(path[1],i/28.)+Vector3.UP*.031+Vector3(sin(i*.83)*.1,0,sin(i*.3)*path[2])
			_details.color = IRON
			_details.cyl("trim",previous,p,.022,6,false)
			previous = p
	# Supply and overflow lines. Saddle clamps tie the galvanised tanks to sleepers.
	for entry in [[17.4,6.4,2.3],[36,9.6,12.3],[56,9.6,3.7],[14.2,6.4,27.6],[25.6,9.6,31.6],[44.2,9.6,27.3],[61.9,9.6,34.8]]:
		var c := Vector3(entry[0],entry[1],entry[2])
		_details.color = IRON
		for side in [-1,1]:
			var v: Vector3 = c+Vector3.RIGHT*side*.486
			_details.bbox("trim",v+Vector3.UP*.058,Vector3(.215,.116,1.01),.02)
			for i in 16:
				var ang := PI*i/16.
				var pt := v+Vector3.UP*.62
				var a := Vector3(0,sin(ang),cos(ang))
				var b := Vector3(0,sin(ang+PI/16.),cos(ang+PI/16.))
				var half := Vector3.RIGHT*.022
				_details.quad("trim",pt+a*.442-half,pt+b*.442-half,pt+b*.442+half,pt+a*.442+half,a)
			for k in [-1,1]:
				_details.box("trim",v+Vector3(0,.36,k*.44),Vector3(.044,.52,.017))
		var valve := c+Vector3(-1.117,.49,0)
		_details.color = Color(.22,.125,.045,.58)
		_details.cyl("trim",valve,c+Vector3(-.73,.49,0),.046,9)
		_details.cyl("trim",valve-Vector3.UP*.48,valve+Vector3.UP*.028,.043,9)
		_details.color = IRON
		_details.cyl("trim",valve+Vector3.RIGHT*.085,valve+Vector3.RIGHT*.146,.092,8)
		_details.cyl("trim",valve+Vector3.RIGHT*.118,valve+Vector3(.118,.174,0),.024,7)
		_details.color = Color(.33,.013,.007,.34)
		_details.cyl("trim",valve+Vector3(-.006,.174,0),valve+Vector3(.244,.174,0),.024,7)
	# Cover over the exposed service ducts and a hazard label on each cooler.
	for x in [39.1,40.3]:
		var c := Vector3(x,9.6,30.2)
		_details.color = Color(.21,.25,.27,.57)
		_details.bbox("trim",c+Vector3(0,1.229,0),Vector3(.99,.056,.99),.018)
		_details.color = IRON
		_details.box("trim",c+Vector3(.21,.57,.509),Vector3(.254,.128,.017))
		_details.color = Color(.86,.43,.044,.41)
		_details.box("trim",c+Vector3(.21,.59,.519),Vector3(.228,.052,.006))
		_details.color = Color(.78,.73,.58,.33)
		for i in 3: _details.box("trim",c+Vector3(.21,.521+i*.014,.519),Vector3(.209-i*.042,.007,.006))
		for z in [-.47,.47]:
			for side in [-1,1]:
				var v := c+Vector3(.47*side,.279,z)
				_details.color = Color(.058,.081,.078,.59)
				_details.cyl("trim",v,v+Vector3.UP*.95,.022,5,false)

# The forks of each tree are fixed by the seed in tehrangen. Drape little curved
# sprays on the twigs, rather than putting individual leaves in mid air.
func _foliage() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/tehran_bough.gdshader")
	mat.set_shader_parameter("leaves",load("res://assets/textures/tehran/spray.png"))
	_mats["crown"] = mat
	var random := RandomNumberGenerator.new()
	random.seed = 627
	for i in 2:
		var g := Geo.new()
		var tips: Array = (load("res://assets/models/tehran/bough%d.tres" % i) as Resource).get_meta("twigs")
		for tip in tips:
			var root := Vector3(tip[0],tip[1],tip[2])
			var d := Vector3(tip[3],tip[4],tip[5])
			for j in 3:
				var axis := d.rotated(Vector3.UP,TAU*j/3.+random.randf_range(-.37,.37))
				axis.y = random.randf_range(-.75,.57) if j!=0 else d.y
				axis = axis.normalized()
				var span := axis.cross(Vector3.UP).normalized().rotated(axis,random.randf_range(-1.35,1.35))
				var s := random.randf_range(.69,1.32)
				var up := Vector3.UP
				var n := (root-Vector3(0,3.15,0)).normalized().lerp(up,.58).normalized()
				g.color = Color(1.,1.,.83)*random.randf_range(.65,1.22)
				for k in 2:
					var a := root+axis*s*(k*.5-.15)-up*(.064*k*k)
					var b := root+axis*s*(k*.5+.35)-up*(.064*(k+1)*(k+1))
					var x := span*s*.5
					g.quad_uv("crown",a-x,a+x,b+x,b-x,n,Vector2(0,1.-k*.5),Vector2(1,1.-k*.5),Vector2(1,.5-k*.5),Vector2(0,.5-k*.5))
		var key := "tree%d"%i
		_kit[key] = _kit[key].filter(func(part): return part[1]=="bark")
		_kit[key].append([g.commit(_mat),"crown"])

# Unbridged shortcuts for sprint jumps. The balconies are contiguous floor,
# not nav links: droids take the nearby plank rather than walking off the edge.
func _jump_lips() -> void:
	var g := Geo.new()
	for jump in [[30.,33.,18.45],[47.,49.5,28.63]]:
		for i in 2:
			var edge: float = jump[i]
			var z: float = jump[2]
			var side := 1. if i==0 else -1.
			var lip := Vector3(edge+side*.09,9.6,z)
			var size := Vector3(.88,.16,1.52)
			g.bbox("coping",lip-Vector3.UP*.08,size,.022)
			_shape(size,lip-Vector3.UP*.08)
			_floor(Rect2(lip.x-.44,z-.76,.88,1.52),9.6)
			for offset in [-.56,.56]:
				var p := Vector3(edge,9.42,z+offset)
				g.box("steel",p+Vector3.RIGHT*.23*side,Vector3(.48,.074,.09))
				g.cyl("steel",p+Vector3.RIGHT*.41*side,p-Vector3.UP*.41,.042,6,false)
			for j in 8:
				g.color = Color(.83,.47,.034,.24) if j%2 else IRON
				g.box("trim",lip+Vector3(.394*side,.003,(j-3.5)*.185),Vector3(.072,.006,.183),4)
			g.color = Color.WHITE
	_commit(g,"Cantilevers")

# Courtyard services and the small glazed-brick niches for pots. Wall-bound
# fragments (not walkable surfaces), joined into the same batch as drainpipes.
func _niches() -> void:
	for p in [Vector3(.31,0,41.82),Vector3(.31,0,17.32),Vector3(9.835,0,18.32),Vector3(9.835,0,13.75)]:
		var n := Vector3.LEFT if p.x>5. else Vector3.RIGHT
		var t := Vector3.UP.cross(n)
		var ori := Basis(t,Vector3.UP,n)
		var xf := Transform3D(ori,p)
		# Recessed glazed mosaic inlay, brick arch, and offset cream border.
		var g := _details
		g.color = Color(.031,.12,.14,.51)
		g.obox("trim",xf.translated_local(Vector3(0,1.45,.017)),Vector3(1.46,1.24,.053))
		for side in [-1,1]:
			g.color = SAND
			g.obox("trim",xf.translated_local(Vector3(.812*side,1.42,.06)),Vector3(.17,1.4,.138))
			g.color = IRON
			g.obox("trim",xf.translated_local(Vector3(.812*side,2.09,.073)),Vector3(.22,.073,.171))
		for j in 17:
			var a0 := PI*j/17.
			var a1 := PI*(j+1)/17.
			var a := t*cos(a0)+Vector3.UP*sin(a0)
			var b := t*cos(a1)+Vector3.UP*sin(a1)
			var center: Vector3 = p+Vector3.UP*2.07+n*.044
			g.color = Color(.023,.147,.184,.55)
			g.tri("trim",center,center+a*.735,center+b*.735,n)
			var u := center+n*.067
			g.color = SAND*(.75+.22*sin(j*1.6))
			g.quad("trim",u+a*.722,u+a*.897,u+b*.897,u+b*.722,n)
			g.quad("trim",u+a*.722,u+b*.722,u+b*.722-n*.11,u+a*.722-n*.11,-a)
			g.quad("trim",u+a*.897,u+b*.897,u+b*.897-n*.11,u+a*.897-n*.11,a)
		for j in 9:
			for k in 11:
				var x := (j-4)*.157
				var y := 1.+k*.156
				if y>2. and Vector2(x,y-2.04).length()>.67: continue
				var c: Vector3 = p+t*x+Vector3.UP*y+n*.053
				var col := Color(.04,.28,.35,.63) if (j+k)%2 else Color(.57,.41,.18,.31)
				for i in 8:
					var axis := Vector3.UP.rotated(n,(PI/4)*i)
					var side := axis.cross(n)
					g.color = col
					g.tri("trim",c+axis*.083,c+side*.022,c-side*.022,n)
				g.color = Color(.02,.073,.138,.44)
				g.quad("trim",c+t*.03+n*.002,c+Vector3.UP*.03+n*.002,c-t*.03+n*.002,c-Vector3.UP*.03+n*.002,n)
		g.color = Color(.41,.36,.278,.18)
		g.bbox("trim",Vector3(0,.827,.131),Vector3(1.95,.123,.34),.019,xf)
		for j in [-1,0,1]:
			var foot: Vector3 = p+t*j*.53+Vector3.UP*.887+n*.179
			g.color = Color(.4,.112,.051,.16) if j else Color(.016,.182,.211,.56)
			g.lathe("trim",foot,PackedVector2Array([Vector2(.095,0),Vector2(.14,.18),Vector2(.154,.19),Vector2(.154,.24),Vector2(.129,.24),Vector2(.129,.21)]),12)
			_item("geranium",foot+Vector3.UP*.21,j*1.61,1.2,Color.WHITE,23.)
		_local_lamp(p+n*.31+Vector3.UP*2.49,1.53,.39)
	for p in [Vector3(.31,0,39.48),Vector3(.31,0,15.43),Vector3(9.84,0,16.14)]:
		var n := Vector3.LEFT if p.x>5 else Vector3.RIGHT
		_sconce(p+Vector3.UP*2.69,n)
		_gas(p,n)
	# Edge damp beneath the plaster coping. Don't cross any of the passages.
	for span in [[.33,36.58,47.66],[.33,11.1,21.6],[9.76,12.,21.61],[9.76,37.2,47.6],[49.76,37.4,38.67],[63.6,36.7,47.74]]:
		var n := ceili(span[2]-span[1])
		for i in n:
			var p := Vector3(span[0],.01,lerpf(span[1],span[2],(i+.5)/n))
			_shadow(p,Vector3(.61,.24,1.36))
