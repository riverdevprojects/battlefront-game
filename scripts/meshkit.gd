extends RefCounted
## Procedural mesh builder shared by the droid and the first-person weapons.
##
## Parts are written straight into one SurfaceTool per material and baked into a single
## multi-surface ArrayMesh, so a whole limb or gun body is one MeshInstance3D. Finished meshes
## and materials are cached by key, so every droid (and every round restart) reuses the same
## GPU resources. Nothing here allocates per frame.
##
## Winding is derived from the outward normal of every triangle, so callers never have to
## think about vertex order, and mirrored (negative scale) base transforms just work.

static var _meshes := {}
static var _mats := {}
static var _grain_tex := {}

## Transform applied to every part added after it is set (sub-assemblies, mirroring).
var base := Transform3D.IDENTITY
var _tools := {}
var _used := {}
var _order: Array[Material] = []

# --- cache -------------------------------------------------------------------------------

static func cached(key: String) -> ArrayMesh:
	var m: ArrayMesh = _meshes.get(key, null)
	return m

static func store(key: String, m: ArrayMesh) -> ArrayMesh:
	_meshes[key] = m
	return m

## Shared material. Grain adds a subtle object-space noise so panels don't look like flat
## plastic; it is object-space so it doesn't swim on moving parts.
static func mat(color: Color, rough := 0.6, metal := 0.0, emit := 0.0, grain := 0.0, scale := 6.0) -> StandardMaterial3D:
	var key := "%s|%s|%s|%s|%s|%s" % [color.to_html(), rough, metal, emit, grain, scale]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.5
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emit
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if grain > 0.0:
		m.albedo_texture = _grain(grain)
		m.uv1_triplanar = true
		m.uv1_world_triplanar = false
		m.uv1_scale = Vector3(scale, scale, scale)
	_mats[key] = m
	return m

## Unshaded additive material for muzzle flashes and the like.
static func glow_mat(color: Color) -> StandardMaterial3D:
	var key := "glow|%s" % color.to_html()
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = color
	m.no_depth_test = false
	_mats[key] = m
	return m

static func _grain(amount: float) -> NoiseTexture2D:
	var key := snappedf(amount, 0.01)
	if _grain_tex.has(key):
		return _grain_tex[key]
	var n := FastNoiseLite.new()
	n.frequency = 0.035
	n.fractal_octaves = 4
	var tex := NoiseTexture2D.new()
	tex.noise = n
	tex.seamless = true
	tex.width = 256
	tex.height = 256
	var g := Gradient.new()
	g.set_color(0, Color(1.0 - amount, 1.0 - amount, 1.0 - amount))
	g.set_color(1, Color.WHITE)
	tex.color_ramp = g
	_grain_tex[key] = tex
	return tex

# --- building ----------------------------------------------------------------------------

func build() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for m in _order:
		var st: SurfaceTool = _tools[m]
		if not _used.has(st):
			continue
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, m)
	return mesh

func _st(m: Material) -> SurfaceTool:
	if _tools.has(m):
		return _tools[m]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tools[m] = st
	_order.append(m)
	return st

## One triangle. Godot treats clockwise (seen from the front) as the front face, so the order
## is flipped whenever the geometric normal disagrees with the supplied outward normals.
func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3) -> void:
	var f := (b - a).cross(c - a)
	if f.length_squared() < 1e-18:
		return
	if f.dot(na + nb + nc) > 0.0:
		var t := b
		b = c
		c = t
		var tn := nb
		nb = nc
		nc = tn
	st.set_normal(na)
	st.add_vertex(a)
	st.set_normal(nb)
	st.add_vertex(b)
	st.set_normal(nc)
	st.add_vertex(c)
	_used[st] = true

func _axis_basis(axis: int) -> Basis:
	if axis == 0:
		return Basis(Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1))
	if axis == 2:
		return Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0))
	return Basis.IDENTITY

func _xf(pos: Vector3, rot: Vector3, axis: int) -> Transform3D:
	return base * Transform3D(Basis.from_euler(rot) * _axis_basis(axis), pos)

## Transform whose local +Y runs from a to b (used for rods, cables and pistons).
func _between(a: Vector3, b: Vector3) -> Transform3D:
	var y := (b - a).normalized()
	var ref := Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.FORWARD
	var x := y.cross(ref).normalized()
	var z := x.cross(y)
	return base * Transform3D(Basis(x, y, z), (a + b) * 0.5)

func _ring(hx: float, hz: float, c: float, o: Vector2, y: float, eight: bool) -> PackedVector3Array:
	hx = maxf(hx, 0.0002)
	hz = maxf(hz, 0.0002)
	var r := PackedVector3Array()
	if not eight:
		r.append(Vector3(hx + o.x, y, -hz + o.y))
		r.append(Vector3(hx + o.x, y, hz + o.y))
		r.append(Vector3(-hx + o.x, y, hz + o.y))
		r.append(Vector3(-hx + o.x, y, -hz + o.y))
		return r
	c = clampf(c, 0.0, minf(hx, hz) * 0.9)
	r.append(Vector3(hx + o.x, y, -hz + c + o.y))
	r.append(Vector3(hx + o.x, y, hz - c + o.y))
	r.append(Vector3(hx - c + o.x, y, hz + o.y))
	r.append(Vector3(-hx + c + o.x, y, hz + o.y))
	r.append(Vector3(-hx + o.x, y, hz - c + o.y))
	r.append(Vector3(-hx + o.x, y, -hz + c + o.y))
	r.append(Vector3(-hx + c + o.x, y, -hz + o.y))
	r.append(Vector3(hx - c + o.x, y, -hz + o.y))
	return r

## Box with chamfered edges, optionally tapered and sheared toward its +axis end.
## size is in the part's own axes; axis picks the direction the taper runs along
## (0 = x, 1 = y, 2 = z). lo/hi scale the two cross-section half sizes at the -/+ ends,
## shift moves the +end cross-section sideways (wedges, sloped plates).
func block(m: Material, pos: Vector3, size: Vector3, rot := Vector3.ZERO, bevel := 0.0, axis := 1, lo := Vector2.ONE, hi := Vector2.ONE, shift := Vector2.ZERO) -> void:
	var h := size.y
	var cx := size.x
	var cz := size.z
	if axis == 0:
		h = size.x
		cx = size.y
		cz = size.z
	elif axis == 2:
		h = size.z
		cx = size.x
		cz = size.y
	var hx := cx * 0.5
	var hz := cz * 0.5
	var hh := h * 0.5
	var b := minf(bevel, minf(minf(hx * minf(lo.x, hi.x), hz * minf(lo.y, hi.y)), hh) * 0.45)
	var eight := b > 0.0
	# [height, inset]
	var spec: Array = [[-hh, 0.0], [hh, 0.0]]
	if eight:
		spec = [[-hh, b], [-hh + b, 0.0], [hh - b, 0.0], [hh, b]]
	var t := _xf(pos, rot, axis)
	var rings: Array[PackedVector3Array] = []
	var centres: Array[Vector3] = []
	for s in spec:
		var y: float = s[0]
		var inset: float = s[1]
		var k := (y + hh) / h
		var sc := lo.lerp(hi, k)
		var o := shift * k
		var ring := _ring(hx * sc.x - inset, hz * sc.y - inset, b, o, y, eight)
		for i in ring.size():
			ring[i] = t * ring[i]
		rings.append(ring)
		centres.append(t * Vector3(o.x, y, o.y))
	var st := _st(m)
	var n_pts: int = rings[0].size()
	for r in rings.size() - 1:
		var mid: Vector3 = (centres[r] + centres[r + 1]) * 0.5
		var r0: PackedVector3Array = rings[r]
		var r1: PackedVector3Array = rings[r + 1]
		for j in n_pts:
			var j1: int = (j + 1) % n_pts
			var a: Vector3 = r0[j]
			var bb: Vector3 = r0[j1]
			var c: Vector3 = r1[j1]
			var d: Vector3 = r1[j]
			var n: Vector3 = (c - a).cross(d - bb)
			if n.length_squared() < 1e-18:
				n = (bb - a).cross(d - a)
			if n.dot((a + bb + c + d) * 0.25 - mid) < 0.0:
				n = -n
			n = n.normalized()
			_tri(st, a, bb, c, n, n, n)
			_tri(st, a, c, d, n, n, n)
	_cap(st, rings[0], centres[0], centres[1])
	_cap(st, rings[rings.size() - 1], centres[centres.size() - 1], centres[centres.size() - 2])

func _cap(st: SurfaceTool, ring: PackedVector3Array, c: Vector3, other: Vector3) -> void:
	var n := Vector3.ZERO
	for j in ring.size():
		n += (ring[j] - c).cross(ring[(j + 1) % ring.size()] - c)
	if n.dot(c - other) < 0.0:
		n = -n
	n = n.normalized()
	for j in ring.size():
		_tri(st, c, ring[j], ring[(j + 1) % ring.size()], n, n, n)

## Cylinder or cone (r2 = radius at the +axis end). flat = faceted normals (hex nuts etc).
func cyl(m: Material, pos: Vector3, r: float, h: float, rot := Vector3.ZERO, axis := 1, segs := 12, r2 := -1.0, flat := false) -> void:
	_cyl_t(m, _xf(pos, rot, axis), r, r if r2 < 0.0 else r2, h, segs, flat, true)

## Rod from a to b (cables, pistons, struts).
func rod(m: Material, a: Vector3, b: Vector3, r: float, segs := 6, r2 := -1.0) -> void:
	_cyl_t(m, _between(a, b), r, r if r2 < 0.0 else r2, a.distance_to(b), segs, false, true)

## Cable through a list of points; joints get a small ball so bends look continuous.
func cable(m: Material, pts: PackedVector3Array, r: float, segs := 6) -> void:
	for i in pts.size() - 1:
		_cyl_t(m, _between(pts[i], pts[i + 1]), r, r, pts[i].distance_to(pts[i + 1]), segs, false, false)
		if i > 0:
			sphere(m, pts[i], Vector3.ONE * r, Vector3.ZERO, segs, 3)

func _cyl_t(m: Material, t: Transform3D, r: float, r2: float, h: float, segs: int, flat: bool, caps: bool) -> void:
	var st := _st(m)
	var nb := t.basis.inverse().transposed()
	var slope := (r - r2) / maxf(h, 0.0001)
	var hh := h * 0.5
	var bot := t * Vector3(0, -hh, 0)
	var top := t * Vector3(0, hh, 0)
	var n_bot := (nb * Vector3.DOWN).normalized()
	var n_top := (nb * Vector3.UP).normalized()
	for i in segs:
		var a0 := TAU * float(i) / segs
		var a1 := TAU * float(i + 1) / segs
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var p0 := t * (d0 * r + Vector3(0, -hh, 0))
		var p1 := t * (d1 * r + Vector3(0, -hh, 0))
		var q0 := t * (d0 * r2 + Vector3(0, hh, 0))
		var q1 := t * (d1 * r2 + Vector3(0, hh, 0))
		var n0 := (nb * (d0 + Vector3(0, slope, 0))).normalized()
		var n1 := (nb * (d1 + Vector3(0, slope, 0))).normalized()
		if flat:
			n0 = (n0 + n1).normalized()
			n1 = n0
		_tri(st, p0, p1, q1, n0, n1, n1)
		_tri(st, p0, q1, q0, n0, n1, n0)
		if caps:
			_tri(st, bot, p0, p1, n_bot, n_bot, n_bot)
			_tri(st, top, q0, q1, n_top, n_top, n_top)

## Hollow cylinder (muzzle devices, scope bells, rings).
func tube(m: Material, pos: Vector3, r_out: float, r_in: float, h: float, rot := Vector3.ZERO, axis := 1, segs := 14) -> void:
	var t := _xf(pos, rot, axis)
	var st := _st(m)
	var nb := t.basis.inverse().transposed()
	var hh := h * 0.5
	var n_bot := (nb * Vector3.DOWN).normalized()
	var n_top := (nb * Vector3.UP).normalized()
	for i in segs:
		var a0 := TAU * float(i) / segs
		var a1 := TAU * float(i + 1) / segs
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var o0 := t * (d0 * r_out + Vector3(0, -hh, 0))
		var o1 := t * (d1 * r_out + Vector3(0, -hh, 0))
		var o2 := t * (d1 * r_out + Vector3(0, hh, 0))
		var o3 := t * (d0 * r_out + Vector3(0, hh, 0))
		var i0 := t * (d0 * r_in + Vector3(0, -hh, 0))
		var i1 := t * (d1 * r_in + Vector3(0, -hh, 0))
		var i2 := t * (d1 * r_in + Vector3(0, hh, 0))
		var i3 := t * (d0 * r_in + Vector3(0, hh, 0))
		var n0 := (nb * d0).normalized()
		var n1 := (nb * d1).normalized()
		_tri(st, o0, o1, o2, n0, n1, n1)
		_tri(st, o0, o2, o3, n0, n1, n0)
		_tri(st, i0, i2, i1, -n0, -n1, -n1)
		_tri(st, i0, i3, i2, -n0, -n0, -n1)
		_tri(st, o0, i0, i1, n_bot, n_bot, n_bot)
		_tri(st, o0, i1, o1, n_bot, n_bot, n_bot)
		_tri(st, o3, i2, i3, n_top, n_top, n_top)
		_tri(st, o3, o2, i2, n_top, n_top, n_top)

## Ellipsoid with radii r.
func sphere(m: Material, pos: Vector3, r: Vector3, rot := Vector3.ZERO, segs := 10, rings := 6) -> void:
	var t := base * Transform3D(Basis.from_euler(rot) * Basis.from_scale(r), pos)
	var nb := t.basis.inverse().transposed()
	var st := _st(m)
	for j in rings:
		var v0 := PI * float(j) / rings - PI * 0.5
		var v1 := PI * float(j + 1) / rings - PI * 0.5
		for i in segs:
			var u0 := TAU * float(i) / segs
			var u1 := TAU * float(i + 1) / segs
			var a := Vector3(cos(v0) * cos(u0), sin(v0), cos(v0) * sin(u0))
			var b := Vector3(cos(v0) * cos(u1), sin(v0), cos(v0) * sin(u1))
			var c := Vector3(cos(v1) * cos(u1), sin(v1), cos(v1) * sin(u1))
			var d := Vector3(cos(v1) * cos(u0), sin(v1), cos(v1) * sin(u0))
			var na := (nb * a).normalized()
			var nbb := (nb * b).normalized()
			var nc := (nb * c).normalized()
			var nd := (nb * d).normalized()
			_tri(st, t * a, t * b, t * c, na, nbb, nc)
			_tri(st, t * a, t * c, t * d, na, nc, nd)

## Muzzle flash shape along local -Z (use with glow_mat, which draws both sides): crossed
## tapering blades for the side view plus a spiky star facing back along +Z for the view
## from behind the gun.
func flash_star(m: Material, length: float, width: float, petals := 3, spikes := 5, spike_len := -1.0) -> void:
	var st := _st(m)
	for k in petals:
		var ang := PI * float(k) / petals
		var side := Vector3(cos(ang), sin(ang), 0) * width
		var a := base * (-side)
		var b := base * side
		var c := base * (side * 0.25 + Vector3(0, 0, -length))
		var d := base * (-side * 0.25 + Vector3(0, 0, -length))
		var n := (base.basis * Vector3(-sin(ang), cos(ang), 0)).normalized()
		_tri(st, a, b, c, n, n, n)
		_tri(st, a, c, d, n, n, n)
	if spikes <= 0:
		return
	var r_out := width * 2.2 if spike_len < 0.0 else spike_len
	var nz := (base.basis * Vector3(0, 0, 1)).normalized()
	var centre := base * Vector3(0, 0, -length * 0.08)
	for k in spikes:
		var a0 := TAU * (float(k) + 0.5) / spikes
		var tip := base * Vector3(cos(a0) * r_out, sin(a0) * r_out, -length * 0.08)
		var l := base * Vector3(cos(a0 - 0.35) * width * 0.6, sin(a0 - 0.35) * width * 0.6, -length * 0.08)
		var r := base * Vector3(cos(a0 + 0.35) * width * 0.6, sin(a0 + 0.35) * width * 0.6, -length * 0.08)
		_tri(st, centre, l, tip, nz, nz, nz)
		_tri(st, centre, tip, r, nz, nz, nz)
