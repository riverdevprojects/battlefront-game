extends Node3D
## "Night Shift": a ramen bar on a rainy street, held by droids.

const Wall := preload("res://scripts/wall.gd")

var walls: Array = []
var props: Array[Rect2] = []
var droid_spawns: Array = []
var pickups: Array = []
var player_spawn := Vector3(6.4, 0.05, 17.0)
var environment: Environment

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
	ALBEDO = vec3(0.015, 0.022, 0.035);
	ROUGHNESS = 0.04;
	METALLIC = 0.6;
	NORMAL_MAP = vec3(slope * 0.4 + 0.5, 1.0);
}
"""

const BRICK := Color(0.85, 0.8, 0.78)
const PLASTER := Color(0.95, 0.9, 0.82)
const TEAL := Color(0.3, 0.55, 0.55)
const WOOD := Color(0.75, 0.55, 0.4)
const STEEL := Color(0.75, 0.78, 0.8)

func build() -> void:
	_environment()
	_ground()
	_walls()
	_furniture()
	_lights()
	_rain()
	# [position, patrol points]
	droid_spawns = [
		[Vector3(7.0, 0, 10.2), [Vector3(4.0, 0, 10.6), Vector3(11.0, 0, 10.6)]],
		[Vector3(11.5, 0, 12.6), [Vector3(11.5, 0, 12.6), Vector3(9.5, 0, 9.0)]],
		[Vector3(5.0, 0, 4.0), [Vector3(3.6, 0, 3.4), Vector3(9.0, 0, 6.0)]],
		[Vector3(16.0, 0, 4.0), [Vector3(13.6, 0, 3.6), Vector3(20.5, 0, 3.6)]],
		[Vector3(19.5, 0, 11.0), [Vector3(20.5, 0, 12.8), Vector3(16.0, 0, 9.0)]],
		[Vector3(12.0, 0, 7.5), [Vector3(12.0, 0, 3.4), Vector3(12.0, 0, 11.0)]],
	]

func _wall(a: Vector2, b: Vector2, kind: String, color: Color, cuts: Array = []) -> void:
	var w := Wall.new()
	var surface := "brick" if kind == "brick" else ("paint" if color == TEAL else "plaster")
	w.setup(a, b, kind, color, surface)
	add_child(w)
	for c in cuts:
		w.cut(c[0], c[1], c[2], c[3])
	walls.append(w)

func _walls() -> void:
	# Outer shell (brick). Front door and two windows face the street.
	_wall(Vector2(2, 14), Vector2(22, 14), "brick", BRICK, [[5.2, 6.6, 0.0, 2.4], [1.0, 3.4, 1.0, 2.2], [8.4, 9.8, 1.0, 2.2], [14.0, 17.0, 1.0, 2.2]])
	_wall(Vector2(2, 2), Vector2(22, 2), "brick", BRICK, [[16.0, 17.4, 0.0, 2.4]])
	_wall(Vector2(2, 2), Vector2(2, 14), "brick", BRICK)
	_wall(Vector2(22, 2), Vector2(22, 14), "brick", BRICK, [[8.0, 9.4, 0.0, 2.4]])
	# Kitchen and storage behind the dining room.
	_wall(Vector2(2, 8), Vector2(11, 8), "drywall", PLASTER, [[6.8, 8.2, 0.0, 2.4], [1.6, 4.8, 1.2, 2.0]])
	# Tight service corridor down the middle.
	_wall(Vector2(11, 2), Vector2(11, 14), "drywall", TEAL, [[3.0, 4.2, 0.0, 2.4], [8.2, 9.6, 0.0, 2.4]])
	_wall(Vector2(13, 2), Vector2(13, 14), "drywall", TEAL, [[1.0, 2.2, 0.0, 2.4], [9.4, 10.6, 0.0, 2.4]])
	# Office and private room on the east side.
	_wall(Vector2(13, 7), Vector2(22, 7), "drywall", PLASTER, [[5.4, 6.8, 0.0, 2.4]])
	_wall(Vector2(17.6, 2), Vector2(17.6, 7), "drywall", PLASTER, [[2.0, 3.2, 0.0, 2.4]])

func _solid(size: Vector3, pos: Vector3, material: Material, block := true) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	Fx.box(body, size, Vector3.ZERO, material)
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	body.add_child(shape)
	add_child(body)
	if block and pos.y - size.y * 0.5 < 1.0:
		props.append(Rect2(pos.x - size.x * 0.5, pos.z - size.z * 0.5, size.x, size.z))

func _bounds(n: Node, t: Transform3D, out: Array) -> void:
	if n is Node3D:
		t = t * (n as Node3D).transform
	if n is MeshInstance3D:
		var b: AABB = t * (n as MeshInstance3D).get_aabb()
		out[0] = b if out[0] == null else (out[0] as AABB).merge(b)
	for c in n.get_children():
		_bounds(c, t, out)

## Places a scanned model. Solid ones get a collision box and block droid paths.
func _prop(asset: String, pos: Vector3, yaw := 0.0, s := 1.0, solid := false) -> Node3D:
	var node: Node3D = load("res://assets/models/%s/%s.gltf" % [asset, asset]).instantiate()
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation.y = deg_to_rad(yaw)
	holder.scale = Vector3.ONE * s
	holder.add_child(node)
	add_child(holder)
	if solid:
		var out := [null]
		_bounds(node, Transform3D.IDENTITY, out)
		var local: AABB = out[0]
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		var world := Transform3D(Basis(Vector3.UP, holder.rotation.y).scaled(Vector3.ONE * s), pos) * local
		bs.size = world.size
		shape.shape = bs
		body.position = world.get_center()
		body.add_child(shape)
		add_child(body)
		if world.position.y < 1.0 and world.end.y > 0.25:
			props.append(Rect2(world.position.x, world.position.z, world.size.x, world.size.z))
	return holder

func _ground() -> void:
	_solid(Vector3(24, 0.2, 12), Vector3(12, -0.1, 8), Fx.pbr("floor", Color(0.8, 0.7, 0.62), 0.45, 0.75), false)
	Fx.box(self, Vector3(8.9, 0.006, 5.9), Vector3(6.5, 0.003, 5.0), Fx.pbr("tile", Color(0.8, 0.82, 0.8), 0.6, 0.5))
	Fx.box(self, Vector3(1.85, 0.006, 11.9), Vector3(12, 0.003, 8.0), Fx.pbr("concrete", Color(0.55, 0.58, 0.6), 0.5, 0.6))
	_solid(Vector3(30, 0.2, 8), Vector3(12, -0.1, 18), Fx.pbr("asphalt", Color(0.5, 0.52, 0.58), 0.35, 0.35, 0.2), false)
	_solid(Vector3(30, 0.2, 4), Vector3(12, -0.1, 0), Fx.pbr("asphalt", Color(0.5, 0.52, 0.55), 0.35, 0.4, 0.15), false)
	var fence := Fx.pbr("concrete", Color(0.32, 0.33, 0.38), 0.4)
	for x in [-0.1, 24.1]:
		_solid(Vector3(0.2, 4.0, 22), Vector3(x, 2.0, 9), fence, false)
	for z in [-0.1, 18.1]:
		_solid(Vector3(24.4, 4.0, 0.2), Vector3(12, 2.0, z), fence, false)
	# Ceiling and beams.
	_solid(Vector3(20.3, 0.15, 12.3), Vector3(12, 3.08, 8), Fx.pbr("ceiling", Color(0.5, 0.42, 0.36), 0.4), false)
	for x in range(4, 22, 3):
		Fx.box(self, Vector3(0.18, 0.2, 12), Vector3(x, 2.93, 8), Fx.pbr("wood", Color(0.35, 0.25, 0.18), 0.8))
	# Puddles with rain rings.
	var shader := Shader.new()
	shader.code = PUDDLE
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

func _furniture() -> void:
	var wood := Fx.pbr("wood", WOOD, 0.8, 0.6)
	var steel := Fx.pbr("metal", STEEL, 0.9, 0.55, 0.7)
	# Ramen counter.
	_solid(Vector3(6.0, 1.05, 0.7), Vector3(5.6, 0.525, 9.6), Fx.pbr("wood", Color(0.5, 0.3, 0.2), 0.8, 0.7))
	Fx.box(self, Vector3(6.2, 0.07, 0.85), Vector3(5.6, 1.085, 9.6), Fx.pbr("wood", Color(0.95, 0.75, 0.55), 0.6, 0.3))
	for i in 25:
		Fx.box(self, Vector3(0.05, 0.98, 0.03), Vector3(2.72 + i * 0.24, 0.52, 9.965), wood)
	Fx.box(self, Vector3(6.0, 0.02, 0.02), Vector3(5.6, 0.06, 10.0), Fx.mat(Color(1.0, 0.45, 0.2), 0.5, 0.0, 3.0))
	for i in 6:
		_prop("bar_chair_round_01", Vector3(3.0 + i * 1.05, 0, 10.4), i * 47.0)
	for i in 5:
		_prop("wooden_bowl_01", Vector3(3.1 + i * 1.05, 1.12, 9.75), i * 30.0, 0.75)
	_prop("CashRegister_01", Vector3(8.2, 1.12, 9.55), 0.0, 0.8)
	_prop("tea_set_01", Vector3(4.6, 1.12, 9.4), 10.0, 0.8)
	# Tables.
	for p in [Vector2(3.4, 12.6), Vector2(9.4, 11.9), Vector2(5.8, 12.6)]:
		_prop("round_wooden_table_01", Vector3(p.x, 0, p.y), 0.0, 0.72, true)
		_prop("dining_chair_02", Vector3(p.x - 0.75, 0, p.y), 90.0)
		_prop("dining_chair_02", Vector3(p.x + 0.75, 0, p.y + 0.1), -100.0)
		_prop("brass_pot_01", Vector3(p.x, 0.73, p.y), 0.0, 0.55)
	# Kitchen.
	for i in 4:
		_prop("electric_stove", Vector3(3.0 + i * 0.55, 0, 2.45), 0.0, 1.05, true)
		_prop("brass_pot_01", Vector3(3.0 + i * 0.55, 0.91, 2.45), i * 70.0, 1.2)
	_solid(Vector3(2.2, 0.9, 0.9), Vector3(6.0, 0.45, 5.2), steel)
	_prop("brass_pan_01", Vector3(5.6, 0.9, 5.3), 70.0)
	_prop("wooden_bowl_01", Vector3(6.4, 0.9, 5.1))
	_solid(Vector3(0.9, 2.1, 0.9), Vector3(10.4, 1.05, 2.7), steel)
	_prop("wooden_display_shelves_01", Vector3(2.35, 0, 4.6), 0.0, 1.2, true)
	_prop("korean_fire_extinguisher_01", Vector3(10.7, 0, 6.2), -90.0)
	# Storage and office cover.
	for p in [Vector3(14.0, 0, 6.2), Vector3(20.9, 0, 8.0), Vector3(18.0, 0, 12.4)]:
		_prop("wooden_crate_02", p, 90.0, 1.05, true)
		_prop("wooden_crate_02", p + Vector3(0.05, 0.48, 0), 83.0, 0.95, true)
	_prop("Barrel_01", Vector3(15.2, 0, 10.6), 0.0, 1.3, true)
	_prop("Barrel_01", Vector3(15.9, 0, 11.0), 120.0, 1.3, true)
	_prop("Barrel_01", Vector3(21.0, 0, 3.0), 40.0, 1.3, true)
	_prop("metal_office_desk", Vector3(19.8, 0, 4.6), 0.0, 0.85, true)
	_prop("Television_01", Vector3(19.5, 0.68, 4.5), 0.0, 0.9)
	_prop("vintage_cabinet_01", Vector3(15.3, 0, 2.55), 0.0, 1.0, true)
	_prop("sofa_02", Vector3(17.6, 0, 10.2), 180.0, 1.15, true)
	_prop("potted_plant_01", Vector3(21.3, 0, 9.9), 0.0, 1.0)
	_prop("potted_plant_01", Vector3(2.7, 0, 13.3), 140.0, 0.9)
	_prop("wooden_display_shelves_01", Vector3(21.55, 0, 12.0), 180.0, 1.2, true)
	_prop("wine_bottles_01", Vector3(21.55, 0.99, 11.75), 90.0)
	_prop("plastic_crate_01", Vector3(12.55, 0, 6.6), 15.0, 1.2)
	_prop("trashbag", Vector3(11.45, 0, 2.5), 0.0, 1.0)
	_prop("utility_box_01", Vector3(12.88, 0.9, 7.6), -90.0, 0.8)
	_prop("security_camera_01", Vector3(12.85, 2.55, 3.0), -90.0)
	# Street.
	_prop("covered_car", Vector3(13.0, 0, 16.4), 90.0, 1.0, true)
	_prop("street_lamp_01", Vector3(3.6, 0, 17.6), 180.0)
	_prop("street_lamp_01", Vector3(19.0, 0, 17.6), 180.0)
	_prop("fire_hydrant", Vector3(16.6, 0, 17.4), 0.0, 1.0, true)
	_prop("concrete_road_barrier", Vector3(0.6, 0, 15.6), 90.0, 1.0, true)
	_prop("concrete_road_barrier", Vector3(23.4, 0, 15.6), 90.0, 1.0, true)
	_prop("metal_trash_can", Vector3(21.0, 0, 14.6), 0.0, 1.0, true)
	for p in [Vector3(19.7, 0, 14.5), Vector3(19.3, 0, 14.75), Vector3(4.3, 0, 14.45)]:
		_prop("trashbag", p, p.x * 40.0)
	_prop("exterior_aircon_unit", Vector3(20.0, 2.55, 14.33), 0.0, 0.8)
	_prop("water_manhole_cover", Vector3(10.0, 0.005, 16.6))
	_solid(Vector3(0.9, 1.9, 0.6), Vector3(3.2, 0.95, 14.55), Fx.pbr("metal", Color(0.15, 0.3, 0.6), 0.9, 0.5, 0.6))
	Fx.box(self, Vector3(0.6, 1.1, 0.02), Vector3(3.2, 1.15, 14.87), Fx.mat(Color(0.55, 0.85, 1.0), 0.2, 0.0, 1.5))
	for y in [0.85, 1.2, 1.55]:
		for x in 4:
			Fx.box(self, Vector3(0.08, 0.2, 0.01), Vector3(2.99 + x * 0.14, y, 14.885), Fx.mat([Color.RED, Color.ORANGE, Color.GREEN, Color.WHITE][x], 0.3, 0.2, 0.3))
	# Paper menu strips and a neon bowl.
	var english := ["SHIO 900", "MISO 950", "SHOYU 900", "TONKOTSU 1100", "GYOZA 500"]
	for i in 5:
		var x := 2.6 + i * 0.75
		Fx.box(self, Vector3(0.55, 0.75, 0.02), Vector3(x, 2.45, 8.1), Fx.mat(Color(0.93, 0.87, 0.72), 0.9))
		var t := Label3D.new()
		t.text = english[i].replace(" ", "\n")
		t.font_size = 40
		t.pixel_size = 0.0025
		t.modulate = Color(0.25, 0.08, 0.05)
		t.outline_size = 0
		t.position = Vector3(x, 2.45, 8.115)
		add_child(t)
	for spot in [Vector3(2.2, 1.9, 11.0), Vector3(21.8, 2.3, 5.0)]:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.36
		torus.outer_radius = 0.4
		ring.mesh = torus
		ring.material_override = Fx.mat(Color(0.2, 0.9, 1.0), 0.4, 0.0, 3.0)
		ring.rotation.z = PI / 2
		ring.position = spot
		add_child(ring)
		_lamp(spot + Vector3(0.3 if spot.x < 12 else -0.3, 0, 0), Color(0.2, 0.8, 1.0), 0.8, 4.0)
	# Loot.
	pickups = [["stim", Vector3(10.4, 0.4, 7.4)], ["stim", Vector3(21.2, 0.4, 13.2)], ["armor", Vector3(20.8, 0.4, 5.6)], ["ammo", Vector3(3.0, 0.4, 6.8)]]

func _lamp(pos: Vector3, color: Color, energy: float, reach: float, shadow := false) -> void:
	var l := OmniLight3D.new()
	l.light_volumetric_fog_energy = 1.6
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
	for p in [Vector3(4.5, 3.0, 11.0), Vector3(8.5, 3.0, 11.0), Vector3(17.5, 3.0, 10.5), Vector3(15.0, 3.0, 4.5), Vector3(20.0, 3.0, 4.5), Vector3(6.0, 3.0, 4.6)]:
		_prop("hanging_industrial_lamp", p, 0.0, 0.55)
		Fx.box(self, Vector3(0.1, 0.05, 0.1), p + Vector3(0, -0.72, 0), Fx.mat(Color(1.0, 0.8, 0.5), 0.5, 0.0, 6.0))
	for x in [6.8, 9.0]:
		_prop("wooden_lantern_01", Vector3(x, 1.75, 14.3), 0.0, 1.2)
		_lamp(Vector3(x, 2.0, 14.55), Color(1.0, 0.55, 0.25), 0.5, 2.5)
	var warm := Color(1.0, 0.72, 0.42)
	for p in [Vector3(4.5, 2.15, 11.0), Vector3(8.5, 2.15, 11.0), Vector3(17.5, 2.15, 10.5), Vector3(15.0, 2.15, 4.5), Vector3(20.0, 2.15, 4.5)]:
		_lamp(p, warm, 2.0, 7.5, true)
	_lamp(Vector3(6.0, 2.15, 4.6), Color(0.75, 0.88, 1.0), 1.5, 8.0, true)
	_lamp(Vector3(12.0, 2.6, 4.0), Color(0.4, 0.9, 0.7), 0.7, 5.0)
	_lamp(Vector3(12.0, 2.6, 11.0), Color(0.4, 0.9, 0.7), 0.7, 5.0)
	_lamp(Vector3(7.5, 2.8, 15.4), Color(1.0, 0.2, 0.45), 2.2, 8.0, true)
	_lamp(Vector3(17.0, 3.2, 16.5), Color(0.25, 0.55, 1.0), 1.8, 9.0, true)
	Fx.box(self, Vector3(3.2, 0.7, 0.08), Vector3(7.9, 2.72, 14.2), Fx.mat(Color(0.12, 0.02, 0.05), 0.5))
	var sign_label := Label3D.new()
	sign_label.text = "RAMEN  •  NIGHT SHIFT"
	sign_label.font_size = 72
	sign_label.pixel_size = 0.0038
	sign_label.modulate = Color(1.0, 0.45, 0.65)
	sign_label.position = Vector3(7.9, 2.72, 14.26)
	add_child(sign_label)

func _environment() -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.03, 0.045, 0.08)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.35, 0.4, 0.55)
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = 1.25
	e.ssil_enabled = true
	e.ssao_intensity = 3.0
	e.volumetric_fog_enabled = true
	e.volumetric_fog_density = 0.018
	e.volumetric_fog_albedo = Color(0.6, 0.65, 0.75)
	e.adjustment_enabled = true
	e.adjustment_contrast = 1.06
	e.adjustment_saturation = 1.08
	environment = e
	e.glow_enabled = true
	e.glow_intensity = 0.6
	e.ssao_enabled = true
	e.ssr_enabled = true
	e.fog_enabled = true
	e.fog_light_color = Color(0.08, 0.1, 0.16)
	e.fog_density = 0.004
	we.environment = e
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.5, 0.62, 0.9)
	moon.light_energy = 0.45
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
		m.size = Vector3(0.006, 0.22, 0.006)
		m.material = Fx.mat(Color(0.6, 0.75, 1.0, 0.45), 0.2, 0.0, 0.5)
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
