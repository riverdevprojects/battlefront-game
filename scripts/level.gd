extends Node3D
## "Night Shift": a ramen bar on a rainy street, held by droids.

const Wall := preload("res://scripts/wall.gd")

var walls: Array = []
var props: Array[Rect2] = []
var droid_spawns: Array = []
var pickups: Array = []
var player_spawn := Vector3(6.4, 0.05, 17.0)

const BRICK := Color(0.45, 0.22, 0.18)
const PLASTER := Color(0.78, 0.72, 0.62)
const TEAL := Color(0.22, 0.42, 0.42)
const WOOD := Color(0.42, 0.26, 0.14)
const STEEL := Color(0.55, 0.58, 0.6)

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
	w.setup(a, b, kind, color)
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

func _solid(size: Vector3, pos: Vector3, color: Color, rough := 0.7, metal := 0.0, grain := 0.2, block := true) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	Fx.box(body, size, Vector3.ZERO, Fx.mat(color, rough, metal, 0.0, grain))
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	body.add_child(shape)
	add_child(body)
	if block and pos.y - size.y * 0.5 < 1.0:
		props.append(Rect2(pos.x - size.x * 0.5, pos.z - size.z * 0.5, size.x, size.z))

func _ground() -> void:
	_solid(Vector3(24, 0.2, 12), Vector3(12, -0.1, 8), Color(0.3, 0.2, 0.13), 0.6, 0.0, 0.35, false)
	_solid(Vector3(30, 0.2, 8), Vector3(12, -0.1, 18), Color(0.09, 0.1, 0.12), 0.25, 0.3, 0.3, false)
	_solid(Vector3(30, 0.2, 4), Vector3(12, -0.1, 0), Color(0.12, 0.12, 0.13), 0.4, 0.1, 0.3, false)
	for x in [-0.1, 24.1]:
		_solid(Vector3(0.2, 4.0, 22), Vector3(x, 2.0, 9), Color(0.1, 0.1, 0.12), 0.9, 0.0, 0.3, false)
	for z in [-0.1, 18.1]:
		_solid(Vector3(24.4, 4.0, 0.2), Vector3(12, 2.0, z), Color(0.1, 0.1, 0.12), 0.9, 0.0, 0.3, false)
	# Ceiling.
	_solid(Vector3(20.3, 0.15, 12.3), Vector3(12, 3.08, 8), Color(0.16, 0.13, 0.11), 0.9, 0.0, 0.3, false)
	for x in range(4, 22, 3):
		Fx.box(self, Vector3(0.18, 0.18, 12), Vector3(x, 2.93, 8), Fx.mat(WOOD.darkened(0.4), 0.8, 0.0, 0.0, 0.3))
	# Puddles on the street.
	for p in [[5.0, 16.0, 1.3], [11.5, 15.4, 0.8], [15.0, 17.0, 1.6], [20.0, 15.6, 1.0], [2.0, 17.0, 0.9]]:
		var mi := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = p[2]
		c.bottom_radius = p[2]
		c.height = 0.005
		mi.mesh = c
		mi.material_override = Fx.mat(Color(0.12, 0.17, 0.25, 0.8), 0.03, 0.85)
		mi.position = Vector3(p[0], 0.005, p[1])
		mi.scale.z = 0.6
		add_child(mi)

func _furniture() -> void:
	# Ramen counter with stools, pots and bowls.
	_solid(Vector3(6.0, 1.05, 0.7), Vector3(5.6, 0.525, 9.6), WOOD, 0.45)
	Fx.box(self, Vector3(6.2, 0.07, 0.85), Vector3(5.6, 1.085, 9.6), Fx.mat(Color(0.65, 0.45, 0.25), 0.3, 0.0, 0.0, 0.2))
	for i in 6:
		var x := 3.0 + i * 1.05
		_cyl(0.19, 0.09, Vector3(x, 0.66, 10.35), Color(0.6, 0.08, 0.06))
		_cyl(0.04, 0.62, Vector3(x, 0.31, 10.35), STEEL)
		_cyl(0.14, 0.09, Vector3(x + 0.2, 1.17, 9.55), Color(0.92, 0.9, 0.85))
	# Booth tables.
	for p in [Vector2(3.4, 12.6), Vector2(9.2, 11.8), Vector2(5.6, 12.6)]:
		_solid(Vector3(1.1, 0.08, 0.8), Vector3(p.x, 0.76, p.y), WOOD)
		_cyl(0.07, 0.74, Vector3(p.x, 0.37, p.y), STEEL)
		props.append(Rect2(p.x - 0.55, p.y - 0.4, 1.1, 0.8))
		_cyl(0.15, 0.1, Vector3(p.x, 0.85, p.y), Color(0.15, 0.18, 0.3))
	# Kitchen: range, stock pots, prep table, fridge.
	_solid(Vector3(3.0, 0.95, 0.8), Vector3(4.0, 0.475, 2.6), STEEL, 0.3, 0.8, 0.1)
	for i in 3:
		_cyl(0.28, 0.45, Vector3(3.0 + i, 1.18, 2.6), STEEL.darkened(0.2))
	_solid(Vector3(2.2, 0.9, 0.9), Vector3(6.0, 0.45, 5.2), STEEL.lightened(0.1), 0.35, 0.7, 0.1)
	_solid(Vector3(0.9, 2.1, 0.9), Vector3(10.4, 1.05, 2.7), Color(0.7, 0.74, 0.76), 0.3, 0.5, 0.1)
	# Storage crates.
	for p in [Vector3(14.0, 0.45, 6.2), Vector3(20.9, 0.45, 8.0), Vector3(15.2, 0.6, 10.6), Vector3(18.0, 0.45, 12.4), Vector3(21.0, 0.6, 3.0)]:
		_solid(Vector3(0.9, p.y * 2.0, 0.9), p, Color(0.34, 0.27, 0.16), 0.8, 0.0, 0.4)
	_solid(Vector3(1.6, 0.78, 0.8), Vector3(19.8, 0.39, 4.6), WOOD.darkened(0.2))
	_solid(Vector3(2.4, 0.75, 1.1), Vector3(17.6, 0.375, 10.2), Color(0.3, 0.08, 0.08))
	# Street cover: a parked speeder and a vending machine.
	_solid(Vector3(2.6, 0.8, 1.1), Vector3(13.0, 0.6, 16.4), Color(0.6, 0.35, 0.08), 0.25, 0.7)
	_solid(Vector3(0.9, 1.9, 0.6), Vector3(3.2, 0.95, 14.55), Color(0.1, 0.25, 0.55), 0.4, 0.2)
	Fx.box(self, Vector3(0.6, 1.1, 0.02), Vector3(3.2, 1.15, 14.87), Fx.mat(Color(0.55, 0.85, 1.0), 0.2, 0.0, 1.5))
	# Loot.
	pickups = [["stim", Vector3(10.4, 0.4, 7.4)], ["stim", Vector3(21.2, 0.4, 13.2)], ["armor", Vector3(20.8, 0.4, 5.6)], ["ammo", Vector3(3.0, 0.4, 6.8)]]

func _cyl(radius: float, height: float, pos: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	mi.mesh = c
	mi.material_override = Fx.mat(color, 0.35, 0.4)
	mi.position = pos
	add_child(mi)

func _lamp(pos: Vector3, color: Color, energy: float, reach: float, shadow := false) -> void:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = reach
	l.shadow_enabled = shadow
	add_child(l)

func _lights() -> void:
	var warm := Color(1.0, 0.72, 0.42)
	for p in [Vector3(4.5, 2.4, 11.0), Vector3(8.5, 2.4, 11.0), Vector3(17.5, 2.6, 10.5), Vector3(15.0, 2.6, 4.5), Vector3(20.0, 2.6, 4.5)]:
		_lamp(p, warm, 1.6, 7.0, true)
		Fx.box(self, Vector3(0.45, 0.3, 0.45), p + Vector3(0, 0.3, 0), Fx.mat(Color(0.95, 0.3, 0.15), 0.6, 0.0, 1.8))
	_lamp(Vector3(6.0, 2.6, 4.6), Color(0.75, 0.88, 1.0), 1.5, 8.0, true)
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
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	e.glow_intensity = 0.6
	e.ssao_enabled = true
	e.ssr_enabled = true
	e.fog_enabled = true
	e.fog_light_color = Color(0.08, 0.1, 0.16)
	e.fog_density = 0.008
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
