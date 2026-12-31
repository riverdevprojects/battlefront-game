extends Node3D
## "Night Shift": a ramen bar on a rainy off-world street, held by droids.

const Wall := preload("res://scripts/wall.gd")
const Style := preload("res://scripts/style.gd")
const MK := preload("res://scripts/meshkit.gd")

var walls: Array = []
var props: Array[Rect2] = []
var droid_spawns: Array = []
var pickups: Array = []
var player_spawn := Vector3(6.4, 0.05, 17.0)
var environment: Environment
var extent := Vector2(24, 18)
var screen_fx := true
## Multi-storey maps only. Walkable areas as {"rect": Rect2 (x, z), "y": height}, and the ways
## between them (stairs, ramps, planks) as {"a": Vector3, "b": Vector3} foot and head points.
var floors: Array = []
var links: Array = []
## Things on upper floors and roofs that droids walk around, as {"rect": Rect2, "y": height}.
## (props does the same job at ground level.)
var blockers: Array = []
var objective := "CLEAR THE RAMEN BAR"

const PUDDLE := """
shader_type spatial;
render_mode blend_mix, specular_schlick_ggx;
uniform vec2 size;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	vec2 world = UV * size * 3.0;
	vec2 slope = vec2(0.0);
	for (int i = 0; i < 2; i++) {
		vec2 p = world + float(i) * 0.53;
		vec2 cell = floor(p);
		float phase = fract(TIME * 0.9 + hash(cell + float(i)));
		vec2 d = fract(p) - 0.5;
		float r = length(d);
		float ring = sin((r - phase * 0.5) * 60.0) * smoothstep(0.08, 0.0, abs(r - phase * 0.5)) * (1.0 - phase);
		slope += normalize(d + 0.0001) * ring;
	}
	vec2 e = UV * 2.0 - 1.0;
	float wobble = 0.12 * sin(atan(e.y, e.x) * 5.0) + 0.08 * sin(atan(e.y, e.x) * 9.0);
	ALPHA = smoothstep(1.0, 0.75, length(e) + wobble) * 0.85;
	ALBEDO = vec3(0.05, 0.04, 0.10);
	ROUGHNESS = 0.04;
	METALLIC = 0.7;
	NORMAL_MAP = vec3(slope * 0.4 + 0.5, 1.0);
}
"""

const CYAN := Color(0.25, 0.92, 1.0)
const ORANGE := Color(1.0, 0.52, 0.12)
const PINK := Color(1.0, 0.25, 0.6)
const RED := Color(0.82, 0.16, 0.14)
const GOLD := Color(1.0, 0.76, 0.25)
const NAVY := Color(0.13, 0.16, 0.30)
const SLATE := Color(0.30, 0.34, 0.46)
const CREAM := Color(0.93, 0.86, 0.72)
const WOOD := Color(0.62, 0.32, 0.16)
const STEEL := Color(0.66, 0.72, 0.80)

func build() -> void:
	_environment()
	_ground()
	_walls()
	_corner_posts()
	_bar()
	_kitchen()
	_rooms()
	_street()
	_skyline()
	_lights()
	_rain()
	# [position, patrol points]
	droid_spawns = [
		[Vector3(7.0, 0, 10.8), [Vector3(4.0, 0, 11.2), Vector3(11.0, 0, 10.8)]],
		[Vector3(11.5, 0, 12.6), [Vector3(11.5, 0, 12.6), Vector3(9.5, 0, 8.9)]],
		[Vector3(5.0, 0, 4.0), [Vector3(3.6, 0, 3.6), Vector3(9.0, 0, 6.0)]],
		[Vector3(16.0, 0, 4.0), [Vector3(13.6, 0, 3.8), Vector3(20.5, 0, 3.8)]],
		[Vector3(19.5, 0, 11.6), [Vector3(20.3, 0, 12.8), Vector3(16.0, 0, 9.0)]],
		[Vector3(12.0, 0, 7.5), [Vector3(12.0, 0, 3.4), Vector3(12.0, 0, 11.0)]],
	]
	pickups = [["stim", Vector3(10.4, 0.4, 7.4)], ["stim", Vector3(21.2, 0.4, 13.2)], ["armor", Vector3(20.8, 0.4, 5.6)], ["ammo", Vector3(3.0, 0.4, 6.8)]]

# --- walls and ground ----------------------------------------------------------------------

func _wall(a: Vector2, b: Vector2, kind: String, style: String, cuts: Array = [], height := 3.0) -> void:
	var w := Wall.new()
	w.height = height
	w.setup(a, b, kind, Color.WHITE, style)
	add_child(w)
	for c in cuts:
		w.cut(c[0], c[1], c[2], c[3])
	var trim := _paint(ORANGE if style == "hull" else (NAVY if style == "bar" else CYAN), 0.4, 0.3, 0.0 if style != "lab" else 0.8)
	for c in cuts:
		w.add_frame(c[0], c[1], c[2], c[3], trim)
	walls.append(w)

## Where two walls meet at a corner, each stops at the other's centre line, which leaves a
## square notch outside. A post fills it.
func _corner_posts() -> void:
	var ends := {}
	for w in walls:
		for p in [w.a, w.b]:
			var k: Vector2 = p.snapped(Vector2.ONE * 0.05)
			if not ends.has(k):
				ends[k] = []
			ends[k].append(w)
	for k in ends:
		if ends[k].size() < 2:
			continue
		var t := 0.0
		for w in ends[k]:
			t = maxf(t, w.thickness)
		var post := Fx.box(self, Vector3(t + 0.02, 3.02, t + 0.02), Vector3(k.x, 1.51, k.y), _paint(NAVY, 0.4, 0.3))
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = post.mesh.size
		shape.shape = box
		body.add_child(shape)
		post.add_child(body)

func _walls() -> void:
	# Outer shell. Front door and windows face the street.
	_wall(Vector2(2, 14), Vector2(22, 14), "brick", "hull", [[5.2, 6.6, 0.0, 2.4], [1.0, 3.4, 1.0, 2.2], [8.4, 9.8, 1.0, 2.2], [14.0, 17.0, 1.0, 2.2]])
	_wall(Vector2(2, 2), Vector2(22, 2), "brick", "hull", [[16.0, 17.4, 0.0, 2.4]])
	_wall(Vector2(2, 2), Vector2(2, 14), "brick", "hull")
	_wall(Vector2(22, 2), Vector2(22, 14), "brick", "hull", [[8.0, 9.4, 0.0, 2.4]])
	# Kitchen and storage behind the dining room.
	_wall(Vector2(2, 8), Vector2(11, 8), "drywall", "bar", [[6.8, 8.2, 0.0, 2.4], [1.6, 4.8, 1.2, 2.0]])
	# Tight service corridor down the middle.
	_wall(Vector2(11, 2), Vector2(11, 14), "drywall", "lab", [[3.0, 4.2, 0.0, 2.4], [8.2, 9.6, 0.0, 2.4]])
	_wall(Vector2(13, 2), Vector2(13, 14), "drywall", "lab", [[1.0, 2.2, 0.0, 2.4], [9.4, 10.6, 0.0, 2.4]])
	# Office and private room on the east side.
	_wall(Vector2(13, 7), Vector2(22, 7), "drywall", "bar", [[5.4, 6.8, 0.0, 2.4]])
	_wall(Vector2(17.6, 2), Vector2(17.6, 7), "drywall", "bar", [[2.0, 3.2, 0.0, 2.4]])

func _slab(size: Vector3, pos: Vector3, material: Material, solid := true) -> void:
	Fx.box(self, size, pos, material)
	if solid:
		_collide(size, pos, false)

func _ground() -> void:
	_slab(Vector3(24, 0.2, 12), Vector3(12, -0.1, 8), Style.floor_tiles(Color(0.50, 0.23, 0.17), Color(0.42, 0.18, 0.15), 1.0, 0.3))
	Fx.box(self, Vector3(8.9, 0.006, 5.9), Vector3(6.5, 0.003, 5.0), Style.floor_tiles(Color(0.82, 0.84, 0.88), Color(0.20, 0.24, 0.38), 0.6, 0.25))
	Fx.box(self, Vector3(1.85, 0.006, 11.9), Vector3(12, 0.003, 8.0), Style.floor_tiles(Color(0.16, 0.30, 0.36), Color(0.14, 0.26, 0.32), 0.9, 0.2))
	Fx.box(self, Vector3(8.9, 0.006, 11.9), Vector3(17.5, 0.003, 8.0), Style.floor_tiles(Color(0.24, 0.20, 0.40), Color(0.21, 0.17, 0.35), 1.2, 0.3))
	_slab(Vector3(30, 0.2, 8), Vector3(12, -0.1, 18), Style.floor_tiles(Color(0.12, 0.12, 0.22), Color(0.10, 0.10, 0.19), 2.0, 0.18))
	_slab(Vector3(30, 0.2, 4), Vector3(12, -0.1, 0), Style.floor_tiles(Color(0.13, 0.13, 0.22), Color(0.11, 0.11, 0.20), 2.0, 0.25))
	# Low barrier walls with a light strip; the city shows above them.
	for x in [-0.1, 24.1]:
		_slab(Vector3(0.2, 2.6, 22), Vector3(x, 1.3, 9), _paint(NAVY, 0.6))
		_collide(Vector3(0.2, 3.0, 22), Vector3(x, 4.0, 9), false)
		Fx.box(self, Vector3(0.24, 0.06, 22), Vector3(x, 2.45, 9), _paint(PINK, 0.4, 0.0, 2.0))
	for z in [-0.1, 18.1]:
		_slab(Vector3(24.4, 2.6, 0.2), Vector3(12, 1.3, z), _paint(NAVY, 0.6))
		_collide(Vector3(24.4, 3.0, 0.2), Vector3(12, 4.0, z), false)
		Fx.box(self, Vector3(24.4, 0.06, 0.24), Vector3(12, 2.45, z), _paint(CYAN, 0.4, 0.0, 2.0))
	# Ceiling, ribs and light strips.
	_slab(Vector3(20.3, 0.15, 12.3), Vector3(12, 3.08, 8), _paint(Color(0.16, 0.17, 0.27), 0.7))
	for x in range(4, 22, 3):
		var rib := MK.new()
		rib.block(_paint(SLATE, 0.45, 0.4), Vector3.ZERO, Vector3(0.24, 0.2, 12.0), Vector3.ZERO, 0.05)
		_place(rib, Vector3(x, 2.94, 8))
	for p in [Vector2(5.5, 11.0), Vector2(8.5, 11.0), Vector2(6.0, 4.8), Vector2(15.0, 4.5), Vector2(20.0, 4.5), Vector2(17.5, 10.5)]:
		Fx.box(self, Vector3(1.4, 0.03, 0.32), Vector3(p.x, 2.99, p.y), _paint(Color(1.0, 0.9, 0.72), 0.5, 0.0, 2.6))
	var shader := Style.shader(PUDDLE)
	for p in [[5.0, 16.0, 1.3], [9.5, 15.2, 0.8], [15.5, 17.3, 1.6], [20.0, 15.6, 1.0], [2.0, 17.0, 0.9], [8.6, 17.4, 0.7]]:
		var mi := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(p[2] * 2.0, p[2] * 1.3)
		mi.mesh = plane
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("size", plane.size)
		mi.material_override = m
		mi.position = Vector3(p[0], 0.008, p[1])
		add_child(mi)

# --- helpers ---------------------------------------------------------------------------------

func _paint(color: Color, rough := 0.5, metal := 0.1, emit := 0.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = MK.mat(color, rough, metal, emit)
	if emit == 0.0:
		m.rim_enabled = true
		m.rim = 0.35
		m.rim_tint = 0.6
	return m

func _place(kit, pos: Vector3, yaw := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = kit.build()
	mi.position = pos
	mi.rotation.y = deg_to_rad(yaw)
	add_child(mi)
	return mi

## Invisible solid box. With `blocks`, droids also path around it.
func _collide(size: Vector3, pos: Vector3, blocks := true) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	body.add_child(shape)
	add_child(body)
	if blocks:
		props.append(Rect2(pos.x - size.x * 0.5, pos.z - size.z * 0.5, size.x, size.z))

# --- furniture -------------------------------------------------------------------------------

func _stool(pos: Vector3) -> void:
	var k := MK.new()
	k.cyl(_paint(NAVY, 0.4, 0.5), Vector3(0, 0.03, 0), 0.2, 0.06, Vector3.ZERO, 1, 16, 0.15)
	k.cyl(_paint(STEEL, 0.25, 0.8), Vector3(0, 0.34, 0), 0.035, 0.58)
	k.tube(_paint(CYAN, 0.3, 0.0, 1.8), Vector3(0, 0.3, 0), 0.15, 0.13, 0.025)
	k.cyl(_paint(NAVY, 0.4, 0.5), Vector3(0, 0.64, 0), 0.19, 0.06, Vector3.ZERO, 1, 16)
	k.cyl(_paint(RED, 0.35), Vector3(0, 0.71, 0), 0.21, 0.09, Vector3.ZERO, 1, 16, 0.17)
	_place(k, pos)

func _table(pos: Vector3) -> void:
	var k := MK.new()
	k.cyl(_paint(NAVY, 0.4, 0.5), Vector3(0, 0.04, 0), 0.3, 0.08, Vector3.ZERO, 1, 18, 0.2)
	k.cyl(_paint(STEEL, 0.25, 0.8), Vector3(0, 0.38, 0), 0.06, 0.66, Vector3.ZERO, 1, 10, 0.1)
	k.cyl(_paint(NAVY, 0.4, 0.5), Vector3(0, 0.73, 0), 0.52, 0.06, Vector3.ZERO, 1, 24, 0.55)
	k.cyl(_paint(CREAM, 0.25), Vector3(0, 0.775, 0), 0.52, 0.03, Vector3.ZERO, 1, 24, 0.5)
	k.tube(_paint(ORANGE, 0.3, 0.0, 1.0), Vector3(0, 0.735, 0), 0.565, 0.54, 0.018, Vector3.ZERO, 1, 24)
	_place(k, pos)
	_collide(Vector3(1.0, 0.8, 1.0), pos + Vector3(0, 0.4, 0))

func _chair(pos: Vector3, yaw: float) -> void:
	var k := MK.new()
	for x in [-0.17, 0.17]:
		for z in [-0.17, 0.17]:
			k.rod(_paint(STEEL, 0.3, 0.8), Vector3(x, 0.44, z), Vector3(x * 1.25, 0.0, z * 1.25), 0.022)
	k.block(_paint(NAVY, 0.4, 0.4), Vector3(0, 0.46, 0), Vector3(0.46, 0.06, 0.46), Vector3.ZERO, 0.025)
	k.block(_paint(RED, 0.4), Vector3(0, 0.52, 0.01), Vector3(0.4, 0.08, 0.4), Vector3.ZERO, 0.035)
	k.block(_paint(NAVY, 0.4, 0.4), Vector3(0, 0.82, -0.23), Vector3(0.44, 0.44, 0.07), Vector3(-0.12, 0, 0), 0.03)
	k.block(_paint(RED, 0.4), Vector3(0, 0.84, -0.185), Vector3(0.34, 0.3, 0.04), Vector3(-0.12, 0, 0), 0.018)
	_place(k, pos, yaw)

func _bowl(pos: Vector3) -> void:
	var k := MK.new()
	k.cyl(_paint(RED, 0.25), Vector3(0, 0.045, 0), 0.07, 0.09, Vector3.ZERO, 1, 16, 0.13)
	k.tube(_paint(CREAM, 0.25), Vector3(0, 0.1, 0), 0.14, 0.12, 0.022, Vector3.ZERO, 1, 16)
	k.cyl(_paint(GOLD, 0.4), Vector3(0, 0.088, 0), 0.118, 0.012, Vector3.ZERO, 1, 16)
	k.sphere(_paint(Color(1.0, 0.93, 0.8), 0.5), Vector3(0.04, 0.1, 0.02), Vector3(0.035, 0.02, 0.035))
	k.block(_paint(Color(0.2, 0.55, 0.25), 0.6), Vector3(-0.04, 0.1, -0.02), Vector3(0.05, 0.012, 0.05), Vector3(0, 0.5, 0), 0.004)
	_place(k, pos, pos.x * 70.0)

func _pot(pos: Vector3, r: float) -> void:
	var k := MK.new()
	k.cyl(_paint(STEEL, 0.22, 0.85), Vector3(0, r * 0.7, 0), r * 0.9, r * 1.4, Vector3.ZERO, 1, 18, r)
	k.tube(_paint(NAVY, 0.3, 0.6), Vector3(0, r * 1.42, 0), r * 1.08, r * 0.92, 0.035, Vector3.ZERO, 1, 18)
	for x in [-1.0, 1.0]:
		k.block(_paint(NAVY, 0.4), Vector3(x * r * 1.15, r, 0), Vector3(0.07, 0.035, 0.11), Vector3.ZERO, 0.012)
	_place(k, pos)

func _crate(pos: Vector3, size: Vector3, color: Color, yaw := 0.0, solid := true) -> void:
	var k := MK.new()
	var half := size * 0.5
	k.block(_paint(color, 0.45, 0.2), Vector3(0, half.y, 0), size - Vector3(0.06, 0.04, 0.06), Vector3.ZERO, 0.05)
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			k.block(_paint(NAVY, 0.35, 0.5), Vector3(x * (half.x - 0.06), half.y, z * (half.z - 0.06)), Vector3(0.13, size.y, 0.13), Vector3.ZERO, 0.035)
	k.block(_paint(NAVY, 0.35, 0.5), Vector3(0, half.y, 0), Vector3(size.x * 0.45, size.y * 0.45, size.z - 0.02), Vector3.ZERO, 0.03)
	k.block(_paint(CYAN, 0.3, 0.0, 1.6), Vector3(0, half.y, 0), Vector3(size.x * 0.3, 0.035, size.z + 0.005))
	_place(k, pos, yaw)
	if solid:
		var turned := size if absf(sin(deg_to_rad(yaw))) < 0.7 else Vector3(size.z, size.y, size.x)
		_collide(turned, pos + Vector3(0, half.y, 0))

func _canister(pos: Vector3, color: Color) -> void:
	var k := MK.new()
	k.cyl(_paint(color, 0.35, 0.4), Vector3(0, 0.56, 0), 0.34, 1.0, Vector3.ZERO, 1, 18)
	for y in [0.06, 1.08]:
		k.cyl(_paint(NAVY, 0.3, 0.6), Vector3(0, y, 0), 0.37, 0.12, Vector3.ZERO, 1, 18, 0.33)
	k.tube(_paint(GOLD, 0.3, 0.0, 1.4), Vector3(0, 0.72, 0), 0.352, 0.33, 0.05, Vector3.ZERO, 1, 18)
	_place(k, pos)
	_collide(Vector3(0.7, 1.14, 0.7), pos + Vector3(0, 0.57, 0))

func _plant(pos: Vector3) -> void:
	var k := MK.new()
	k.cyl(_paint(CREAM, 0.35), Vector3(0, 0.22, 0), 0.17, 0.44, Vector3.ZERO, 1, 12, 0.26, true)
	k.tube(_paint(ORANGE, 0.35), Vector3(0, 0.45, 0), 0.28, 0.22, 0.05, Vector3.ZERO, 1, 12)
	for i in 9:
		var a := i * 2.4
		var tip := Vector3(cos(a) * 0.28, 0.75 + (i % 3) * 0.2, sin(a) * 0.28)
		k.rod(_paint(Color(0.15, 0.45, 0.28), 0.7), Vector3(0, 0.42, 0), tip, 0.014)
		k.sphere(_paint(Color(0.2, 0.75, 0.45) if i % 2 else Color(0.12, 0.55, 0.4), 0.55), tip, Vector3(0.14, 0.045, 0.09), Vector3(0.3, -a, 0.4), 8, 4)
	_place(k, pos)

func _sign(text: String, pos: Vector3, yaw: float, color: Color, size := 40) -> void:
	var t := Label3D.new()
	t.text = text
	t.font_size = size
	t.pixel_size = 0.003
	t.modulate = color
	t.outline_size = 8
	t.outline_modulate = Color(color.r * 0.25, color.g * 0.25, color.b * 0.25, 0.9)
	t.position = pos
	t.rotation.y = deg_to_rad(yaw)
	add_child(t)

func _holo_mesh(mesh: Mesh, pos: Vector3, color: Color, power := 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Style.holo(color, power)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

# --- rooms -------------------------------------------------------------------------------------

func _bar() -> void:
	var k := MK.new()
	k.block(_paint(NAVY, 0.4, 0.3), Vector3(0, 0.5, 0), Vector3(5.9, 1.0, 0.62), Vector3.ZERO, 0.06)
	for i in 6:
		var x := -2.45 + i * 0.98
		k.block(_paint(RED, 0.3), Vector3(x, 0.55, 0.3), Vector3(0.84, 0.7, 0.07), Vector3.ZERO, 0.03)
		k.block(_paint(GOLD, 0.3, 0.6), Vector3(x, 0.55, 0.34), Vector3(0.3, 0.3, 0.02), Vector3(0, 0, PI / 4), 0.008)
	k.block(_paint(WOOD, 0.22), Vector3(0, 1.07, 0.02), Vector3(6.25, 0.1, 0.9), Vector3.ZERO, 0.04)
	k.block(_paint(ORANGE, 0.3, 0.0, 2.2), Vector3(0, 0.1, 0.33), Vector3(5.8, 0.03, 0.02))
	k.block(_paint(CYAN, 0.3, 0.0, 1.5), Vector3(0, 1.0, 0.45), Vector3(6.1, 0.02, 0.012))
	_place(k, Vector3(5.6, 0, 9.6))
	_collide(Vector3(6.0, 1.1, 0.8), Vector3(5.6, 0.55, 9.6))
	for i in 6:
		_stool(Vector3(3.0 + i * 1.05, 0, 10.45))
	for i in 5:
		_bowl(Vector3(3.1 + i * 1.05, 1.12, 9.75))
	for p in [Vector2(3.4, 12.6), Vector2(9.4, 12.0), Vector2(5.8, 12.6)]:
		_table(Vector3(p.x, 0, p.y))
		_chair(Vector3(p.x - 0.78, 0, p.y), 90.0)
		_chair(Vector3(p.x + 0.78, 0, p.y + 0.1), -100.0)
		_bowl(Vector3(p.x, 0.79, p.y))
	# Holographic ramen bowl turning above the counter.
	var holo := Node3D.new()
	holo.position = Vector3(5.6, 2.25, 9.6)
	add_child(holo)
	var cup := CylinderMesh.new()
	cup.top_radius = 0.42
	cup.bottom_radius = 0.2
	cup.height = 0.26
	var rim := TorusMesh.new()
	rim.inner_radius = 0.41
	rim.outer_radius = 0.45
	for pair in [[cup, Vector3.ZERO, CYAN], [rim, Vector3(0, 0.14, 0), PINK]]:
		var mi := _holo_mesh(pair[0], pair[1], pair[2], 0.9)
		mi.reparent(holo, false)
	for i in 2:
		var stick := BoxMesh.new()
		stick.size = Vector3(0.03, 0.03, 0.8)
		var mi := _holo_mesh(stick, Vector3(0.05 + i * 0.1, 0.3, 0), GOLD)
		mi.rotation = Vector3(0.55, 0.3 + i * 0.12, 0)
		mi.reparent(holo, false)
	var spin := holo.create_tween().set_loops()
	spin.tween_property(holo, "rotation:y", TAU, 9.0).from(0.0)
	# Holo menu on the west wall.
	var menu := ["SHIO\n9 cr", "MISO\n10 cr", "SHOYU\n9 cr", "TONKOTSU\n11 cr", "GYOZA\n5 cr"]
	for i in 5:
		var z := 10.2 + i * 0.7
		var card := BoxMesh.new()
		card.size = Vector3(0.015, 0.8, 0.6)
		_holo_mesh(card, Vector3(2.2, 1.95, z), CYAN if i % 2 == 0 else PINK, 0.35)
		_sign(menu[i], Vector3(2.23, 1.95, z), 90.0, Color(0.95, 1.0, 1.0), 36)

func _kitchen() -> void:
	for i in 4:
		var x := 3.0 + i * 0.6
		var k := MK.new()
		k.block(_paint(STEEL, 0.25, 0.75), Vector3(0, 0.44, 0), Vector3(0.58, 0.88, 0.62), Vector3.ZERO, 0.04)
		k.block(_paint(NAVY, 0.2, 0.5), Vector3(0, 0.4, 0.31), Vector3(0.44, 0.42, 0.03), Vector3.ZERO, 0.012)
		k.block(_paint(ORANGE, 0.3, 0.0, 1.6), Vector3(0, 0.66, 0.33), Vector3(0.36, 0.025, 0.02))
		k.tube(_paint(ORANGE, 0.3, 0.0, 2.5), Vector3(0, 0.89, 0), 0.2, 0.15, 0.015)
		_place(k, Vector3(x, 0, 2.45))
		_pot(Vector3(x, 0.9, 2.45), 0.17 if i % 2 else 0.21)
	_collide(Vector3(2.4, 0.9, 0.65), Vector3(3.9, 0.45, 2.45))
	var island := MK.new()
	island.block(_paint(SLATE, 0.3, 0.5), Vector3(0, 0.42, 0), Vector3(2.05, 0.84, 0.78), Vector3.ZERO, 0.05)
	island.block(_paint(STEEL, 0.18, 0.8), Vector3(0, 0.88, 0), Vector3(2.25, 0.08, 0.92), Vector3.ZERO, 0.03)
	island.block(_paint(CYAN, 0.3, 0.0, 1.4), Vector3(0, 0.75, 0.4), Vector3(1.8, 0.025, 0.02))
	_place(island, Vector3(6.0, 0, 5.2))
	_collide(Vector3(2.2, 0.92, 0.9), Vector3(6.0, 0.46, 5.2))
	_pot(Vector3(5.5, 0.92, 5.2), 0.14)
	_bowl(Vector3(6.4, 0.92, 5.1))
	_bowl(Vector3(6.7, 0.92, 5.35))
	var fridge := MK.new()
	fridge.block(_paint(CREAM, 0.25, 0.3), Vector3(0, 1.05, 0), Vector3(0.9, 2.1, 0.9), Vector3.ZERO, 0.1)
	fridge.block(_paint(NAVY, 0.3, 0.5), Vector3(0, 1.3, 0.45), Vector3(0.8, 0.02, 0.02))
	fridge.block(_paint(CYAN, 0.3, 0.0, 2.0), Vector3(-0.28, 1.6, 0.46), Vector3(0.05, 0.4, 0.02))
	_place(fridge, Vector3(10.4, 0, 2.7))
	_collide(Vector3(0.9, 2.1, 0.9), Vector3(10.4, 1.05, 2.7))
	_crate(Vector3(2.45, 0, 4.6), Vector3(0.5, 1.4, 1.2), SLATE)

func _rooms() -> void:
	for p in [Vector3(14.0, 0, 6.2), Vector3(20.9, 0, 8.0), Vector3(18.0, 0, 12.4)]:
		_crate(p, Vector3(1.2, 0.55, 0.7), ORANGE)
		_crate(p + Vector3(0.05, 0.55, 0), Vector3(0.95, 0.45, 0.6), SLATE, 7.0, false)
		_collide(Vector3(0.95, 0.45, 0.6), p + Vector3(0.05, 0.78, 0))
	_canister(Vector3(15.2, 0, 10.6), RED)
	_canister(Vector3(15.95, 0, 11.0), SLATE)
	_canister(Vector3(21.0, 0, 3.0), RED)
	# Office desk with a floating screen.
	var desk := MK.new()
	desk.block(_paint(CREAM, 0.25, 0.2), Vector3(0, 0.74, 0), Vector3(1.75, 0.08, 0.82), Vector3.ZERO, 0.035)
	for x in [-0.7, 0.7]:
		desk.block(_paint(NAVY, 0.35, 0.5), Vector3(x, 0.36, 0), Vector3(0.24, 0.72, 0.7), Vector3.ZERO, 0.05)
	_place(desk, Vector3(19.8, 0, 4.6))
	_collide(Vector3(1.75, 0.8, 0.82), Vector3(19.8, 0.4, 4.6))
	var screen := BoxMesh.new()
	screen.size = Vector3(0.8, 0.45, 0.01)
	_holo_mesh(screen, Vector3(19.8, 1.15, 4.6), CYAN, 0.5)
	_sign("SECTOR 9\nINTRUDER ALERT", Vector3(19.8, 1.15, 4.62), 0.0, Color(1.0, 0.85, 0.5), 26)
	_crate(Vector3(15.3, 0, 2.55), Vector3(1.9, 1.9, 0.55), SLATE)
	# Sofa in the private room.
	var sofa := MK.new()
	sofa.block(_paint(NAVY, 0.45, 0.3), Vector3(0, 0.15, 0), Vector3(2.1, 0.3, 0.9), Vector3.ZERO, 0.08)
	for x in [-0.46, 0.46]:
		sofa.block(_paint(PINK.darkened(0.35), 0.5), Vector3(x, 0.4, 0.06), Vector3(0.9, 0.22, 0.72), Vector3.ZERO, 0.09)
		sofa.block(_paint(PINK.darkened(0.35), 0.5), Vector3(x, 0.72, -0.28), Vector3(0.9, 0.5, 0.24), Vector3(-0.15, 0, 0), 0.1)
	for x in [-1.05, 1.05]:
		sofa.block(_paint(NAVY, 0.45, 0.3), Vector3(x, 0.42, 0), Vector3(0.22, 0.56, 0.9), Vector3.ZERO, 0.09)
	_place(sofa, Vector3(17.6, 0, 10.2), 180.0)
	_collide(Vector3(2.3, 0.85, 0.95), Vector3(17.6, 0.43, 10.2))
	_plant(Vector3(21.3, 0, 9.9))
	_plant(Vector3(2.7, 0, 13.35))
	_plant(Vector3(13.6, 0, 13.3))
	_crate(Vector3(21.55, 0, 12.0), Vector3(0.45, 1.5, 1.1), SLATE)
	_crate(Vector3(12.6, 0, 6.6), Vector3(0.38, 0.34, 0.45), ORANGE, 15.0, false)
	_sign("STAFF ONLY", Vector3(11.1, 2.62, 10.9), 90.0, ORANGE, 44)
	_sign("VAULT 9", Vector3(13.1, 2.62, 12.0), 90.0, CYAN, 44)

func _street() -> void:
	# Parked hover speeder.
	var k := MK.new()
	k.block(_paint(ORANGE, 0.25, 0.5), Vector3(0, 0.72, 0), Vector3(1.5, 0.42, 3.4), Vector3.ZERO, 0.16, 1, Vector2(0.8, 0.9), Vector2.ONE)
	k.block(_paint(CREAM, 0.25, 0.4), Vector3(0, 0.98, -0.55), Vector3(1.2, 0.16, 1.9), Vector3.ZERO, 0.07, 1, Vector2.ONE, Vector2(0.7, 0.8))
	k.block(_paint(NAVY, 0.3, 0.6), Vector3(0, 0.74, 2.0), Vector3(1.1, 0.3, 0.8), Vector3.ZERO, 0.12, 1, Vector2.ONE, Vector2(0.6, 0.7))
	k.sphere(_paint(Color(0.12, 0.55, 0.75), 0.05, 0.9), Vector3(0, 1.02, 0.55), Vector3(0.45, 0.32, 0.75), Vector3.ZERO, 16, 8)
	for x in [-0.92, 0.92]:
		k.cyl(_paint(SLATE, 0.3, 0.7), Vector3(x, 0.62, -1.25), 0.3, 1.5, Vector3.ZERO, 2, 18, 0.36)
		k.tube(_paint(CYAN, 0.3, 0.0, 3.0), Vector3(x, 0.62, -2.02), 0.3, 0.2, 0.05, Vector3.ZERO, 2, 18)
		k.block(_paint(ORANGE, 0.25, 0.5), Vector3(x * 0.82, 0.66, -0.9), Vector3(0.36, 0.1, 0.9), Vector3.ZERO, 0.04)
	k.block(_paint(CYAN, 0.3, 0.0, 2.0), Vector3(0, 0.46, 0.1), Vector3(0.7, 0.03, 2.6))
	_place(k, Vector3(13.0, 0, 16.4), 90.0)
	_collide(Vector3(4.4, 1.2, 1.9), Vector3(13.0, 0.6, 16.4))
	# Vending machine.
	var vend := MK.new()
	vend.block(_paint(Color(0.14, 0.35, 0.75), 0.3, 0.4), Vector3(0, 0.95, 0), Vector3(0.95, 1.9, 0.62), Vector3.ZERO, 0.09)
	vend.block(_paint(Color(0.6, 0.9, 1.0), 0.2, 0.0, 1.3), Vector3(-0.08, 1.2, 0.315), Vector3(0.62, 1.0, 0.012))
	for row in 3:
		for col in 3:
			vend.cyl(_paint([RED, ORANGE, Color(0.25, 0.8, 0.4)][(row + col) % 3], 0.3), Vector3(-0.27 + col * 0.19, 0.89 + row * 0.33, 0.34), 0.055, 0.2)
	_place(vend, Vector3(3.2, 0, 14.55))
	_collide(Vector3(0.95, 1.9, 0.62), Vector3(3.2, 0.95, 14.55))
	for x in [3.6, 19.0]:
		var lamp := MK.new()
		lamp.cyl(_paint(NAVY, 0.3, 0.7), Vector3(0, 1.7, 0), 0.09, 3.4, Vector3.ZERO, 1, 10, 0.05)
		lamp.block(_paint(NAVY, 0.3, 0.7), Vector3(0, 3.4, -0.3), Vector3(0.14, 0.1, 0.75), Vector3.ZERO, 0.03)
		lamp.block(_paint(CYAN, 0.3, 0.0, 3.0), Vector3(0, 3.33, -0.55), Vector3(0.1, 0.03, 0.34))
		_place(lamp, Vector3(x, 0, 17.6))
	for x in [0.6, 23.4]:
		_crate(Vector3(x, 0, 15.6), Vector3(0.6, 0.9, 1.6), SLATE)
	_crate(Vector3(21.0, 0, 14.6), Vector3(1.4, 0.95, 0.65), Color(0.2, 0.5, 0.45))
	_canister(Vector3(19.6, 0, 14.55), SLATE)
	# Door lanterns and the sign.
	for x in [6.75, 9.05]:
		var l := MK.new()
		l.sphere(_paint(Color(1.0, 0.3, 0.16), 0.5, 0.0, 2.2), Vector3.ZERO, Vector3(0.18, 0.23, 0.18), Vector3.ZERO, 14, 8)
		for y in [-0.23, 0.23]:
			l.cyl(_paint(NAVY, 0.4, 0.5), Vector3(0, y, 0), 0.09, 0.06)
		_place(l, Vector3(x, 2.05, 14.34))
	Fx.box(self, Vector3(3.3, 0.66, 0.08), Vector3(7.9, 2.74, 14.2), _paint(NAVY, 0.4))
	Fx.box(self, Vector3(3.36, 0.035, 0.1), Vector3(7.9, 3.09, 14.2), _paint(PINK, 0.3, 0.0, 2.5))
	Fx.box(self, Vector3(3.36, 0.035, 0.1), Vector3(7.9, 2.39, 14.2), _paint(CYAN, 0.3, 0.0, 2.5))
	_sign("RAMEN  •  NIGHT SHIFT", Vector3(7.9, 2.74, 14.27), 0.0, Color(1.0, 0.65, 0.8), 64)
	_sign("DOCK 4  >>", Vector3(18.8, 2.55, 14.18), 0.0, ORANGE, 70)

## Towers and passing ships beyond the barriers.
func _skyline() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var glass := [_paint(Color(1.0, 0.78, 0.45), 0.5, 0.0, 1.4), _paint(CYAN, 0.5, 0.0, 1.2), _paint(PINK, 0.5, 0.0, 1.2)]
	var tower := _paint(Color(0.09, 0.09, 0.2), 0.8)
	for i in 34:
		var side := i % 4
		var along := rng.randf_range(-6.0, 30.0)
		var out := rng.randf_range(5.0, 16.0)
		var p := [Vector2(along, 18.0 + out), Vector2(along, -out), Vector2(-out, along - 4.0), Vector2(24.0 + out, along - 4.0)][side] as Vector2
		var size := Vector3(rng.randf_range(2.0, 4.5), rng.randf_range(6.0, 17.0), rng.randf_range(2.0, 4.5))
		var k := MK.new()
		k.block(tower, Vector3(0, size.y * 0.5, 0), size, Vector3.ZERO, 0.4)
		var light: Material = glass[rng.randi() % 3]
		var y := 2.0
		while y < size.y - 0.5:
			if rng.randf() < 0.65:
				k.block(light, Vector3(0, y, 0), Vector3(size.x * rng.randf_range(0.3, 0.85), 0.14, size.z + 0.04))
				k.block(light, Vector3(0, y, 0), Vector3(size.x + 0.04, 0.14, size.z * rng.randf_range(0.3, 0.85)))
			y += rng.randf_range(0.8, 1.6)
		_place(k, Vector3(p.x, 0, p.y))
	for i in 3:
		var k := MK.new()
		k.block(_paint(SLATE, 0.3, 0.7), Vector3.ZERO, Vector3(1.0, 0.35, 2.6), Vector3.ZERO, 0.14, 1, Vector2.ONE, Vector2(0.6, 0.7))
		k.block(_paint(NAVY, 0.3, 0.7), Vector3(0, 0, -0.5), Vector3(3.0, 0.08, 0.8), Vector3.ZERO, 0.03)
		k.block(_paint(ORANGE, 0.3, 0.0, 4.0), Vector3(0, 0, -1.33), Vector3(0.5, 0.14, 0.04))
		var ship := _place(k, Vector3(-30, 10 + i * 2.2, 22 + i * 5.0), 90.0)
		var fly := ship.create_tween().set_loops()
		fly.tween_property(ship, "position:x", 55.0, 9.0 + i * 3.0).from(-30.0 - i * 14.0)

# --- light, air, weather ---------------------------------------------------------------------

func _lamp(pos: Vector3, color: Color, energy: float, reach: float, shadow := false) -> void:
	var l := OmniLight3D.new()
	l.shadow_blur = 1.5
	if shadow:
		l.add_to_group("shadow_lamps")
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = reach
	l.shadow_enabled = shadow
	add_child(l)

func _lights() -> void:
	var warm := Color(1.0, 0.82, 0.6)
	for p in [Vector3(4.5, 2.6, 11.0), Vector3(8.5, 2.6, 11.0), Vector3(17.5, 2.6, 10.5), Vector3(15.0, 2.6, 4.5), Vector3(20.0, 2.6, 4.5)]:
		_lamp(p, warm, 1.7, 7.5, true)
	_lamp(Vector3(6.0, 2.6, 4.6), Color(0.78, 0.9, 1.0), 1.6, 8.0, true)
	_lamp(Vector3(12.0, 2.5, 4.0), Color(0.35, 0.95, 0.9), 1.0, 5.0)
	_lamp(Vector3(12.0, 2.5, 11.0), Color(0.35, 0.95, 0.9), 1.0, 5.0)
	# Coloured fill so shadows lean blue and pink instead of black.
	_lamp(Vector3(2.8, 1.8, 11.5), Color(0.35, 0.6, 1.0), 0.8, 6.0)
	_lamp(Vector3(21.0, 1.8, 11.0), Color(1.0, 0.3, 0.65), 1.0, 6.0)
	_lamp(Vector3(9.8, 1.8, 6.6), Color(1.0, 0.45, 0.2), 0.8, 5.0)
	_lamp(Vector3(7.9, 2.6, 15.4), PINK, 2.4, 8.0, true)
	_lamp(Vector3(17.0, 3.2, 16.5), Color(0.25, 0.6, 1.0), 2.2, 9.0, true)

func _environment() -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = Style.shader(Style.SKY)
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.55, 0.82)
	e.ambient_light_energy = 0.75
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 0.95
	e.glow_enabled = true
	e.glow_intensity = 0.7
	e.glow_bloom = 0.04
	e.ssao_enabled = true
	e.ssao_intensity = 2.0
	e.ssil_enabled = true
	e.ssr_enabled = true
	e.fog_enabled = true
	e.fog_light_color = Color(0.22, 0.12, 0.32)
	e.fog_density = 0.006
	e.fog_sky_affect = 0.0
	e.adjustment_enabled = true
	e.adjustment_contrast = 1.05
	e.adjustment_saturation = 1.12
	environment = e
	we.environment = e
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.6, 0.65, 1.0)
	moon.light_energy = 0.6
	moon.rotation_degrees = Vector3(-55, 25, 0)
	moon.shadow_enabled = true
	add_child(moon)

func _rain() -> void:
	for spot in [[Vector3(12, 5.0, 16.4), Vector3(12, 0.1, 1.9), 700], [Vector3(12, 5.0, 0.2), Vector3(12, 0.1, 1.5), 300]]:
		var p := CPUParticles3D.new()
		p.amount = spot[2]
		p.lifetime = 0.55
		p.preprocess = 1.0
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		p.emission_box_extents = spot[1]
		p.direction = Vector3.DOWN
		p.spread = 2.0
		p.initial_velocity_min = 9.0
		p.initial_velocity_max = 11.0
		var m := BoxMesh.new()
		m.size = Vector3(0.005, 0.2, 0.005)
		m.material = Fx.mat(Color(0.65, 0.75, 1.0, 0.4), 0.2, 0.0, 0.5)
		p.mesh = m
		p.position = spot[0]
		add_child(p)
	var audio := AudioStreamPlayer3D.new()
	audio.stream = Fx.rain_loop()
	audio.position = Vector3(12, 2, 16)
	audio.unit_size = 6.0
	audio.volume_db = -10.0
	audio.autoplay = true
	add_child(audio)
