extends "res://scripts/level.gd"
## "Flooded Temple": built after the chosen concept art. Rain, waterfalls, wet stone,
## red banners, a carved guardian and a droid dropship overhead.

const STONE_DARK := Color(0.30, 0.33, 0.36)
const STONE_MID := Color(0.46, 0.49, 0.50)
const MOSS := Color(0.10, 0.20, 0.12)
const EMBER := Color(1.0, 0.55, 0.18)
const BANNER := Color(0.42, 0.04, 0.05)

const WATER := """
shader_type spatial;
render_mode blend_mix, specular_schlick_ggx;
uniform float rings = 0.4;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec2 p = wpos.xz;
	vec2 slope = vec2(noise(p * 1.7 + TIME * 0.4) - 0.5, noise(p * 1.7 - TIME * 0.33 + 9.0) - 0.5) * 0.35;
	for (int i = 0; i < 2; i++) {
		vec2 q = p * 0.95 + float(i) * 0.47;
		vec2 cell = floor(q);
		float phase = fract(TIME * 0.8 + hash(cell + float(i)));
		vec2 d = fract(q) - 0.5;
		float r = length(d);
		slope += normalize(d + 0.0001) * sin((r - phase * 0.5) * 55.0) * smoothstep(0.08, 0.0, abs(r - phase * 0.5)) * (1.0 - phase) * rings * 0.7;
	}
	ALBEDO = vec3(0.012, 0.03, 0.04);
	ALPHA = 0.66;
	ROUGHNESS = 0.03;
	METALLIC = 0.55;
	NORMAL_MAP = vec3(slope * 0.5 + 0.5, 1.0);
}
"""

const FALL := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
uniform float seed = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	float a = noise(vec2(UV.x * 26.0 + seed, UV.y * 3.0 - TIME * 3.2));
	float b = noise(vec2(UV.x * 61.0 - seed, UV.y * 7.0 - TIME * 5.0));
	float streak = smoothstep(0.35, 0.95, a * 0.65 + b * 0.45);
	float wobble = (noise(vec2(UV.y * 9.0 - TIME * 4.0, seed)) - 0.5) * 0.3;
	float x = UV.x + wobble * UV.y;
	float edge = smoothstep(0.0, 0.34, x) * smoothstep(1.0, 0.66, x);
	float gaps = smoothstep(0.2, 0.55, noise(vec2(UV.x * 9.0 + seed, UV.y * 2.0 - TIME * 2.0)));
	ALBEDO = mix(vec3(0.18, 0.30, 0.40), vec3(0.70, 0.82, 0.90), streak);
	ALPHA = edge * gaps * (0.12 + 0.68 * streak) * smoothstep(0.0, 0.08, UV.y) * smoothstep(1.0, 0.85, UV.y);
}
"""

const Stonework := preload("res://scripts/stonework.gd")

var rng := RandomNumberGenerator.new()
var stonework: RefCounted
var _flames: Array = []

func build() -> void:
	screen_fx = false
	extent = Vector2(32, 32)
	objective = "CLEAR THE TEMPLE"
	player_spawn = Vector3(12.3, 0.05, 29.8)
	rng.seed = 4
	stonework = Stonework.new()
	_sky()
	_floor_and_water()
	_cliffs()
	_facade()
	_chambers()
	_courtyard()
	_greenery()
	_braziers()
	_dropship()
	_weather()
	droid_spawns = [
		[Vector3(16.0, 0, 9.0), [Vector3(12.0, 0, 9.0), Vector3(20.0, 0, 9.0)]],
		[Vector3(13.0, 0, 14.0), [Vector3(12.5, 0, 16.5), Vector3(14.0, 0, 10.0)]],
		[Vector3(20.5, 0, 16.0), [Vector3(20.5, 0, 19.0), Vector3(19.0, 0, 11.0)]],
		[Vector3(5.0, 0, 13.0), [Vector3(4.0, 0, 12.0), Vector3(6.5, 0, 17.5)]],
		[Vector3(27.0, 0, 17.0), [Vector3(27.5, 0, 12.0), Vector3(26.0, 0, 17.5)]],
		[Vector3(27.5, 0, 6.5), [Vector3(26.0, 0, 7.0), Vector3(18.0, 0, 7.5)]],
		[Vector3(4.5, 0, 6.5), [Vector3(4.0, 0, 7.0), Vector3(12.0, 0, 7.5)]],
	]
	pickups = [["stim", Vector3(3.2, 0.4, 18.6)], ["stim", Vector3(29.0, 0.4, 11.4)], ["armor", Vector3(16.0, 0.4, 7.0)], ["ammo", Vector3(3.2, 0.4, 25.0)]]

# --- helpers ----------------------------------------------------------------------------------

func _rock_mat(tint: Color, rough := 0.5) -> StandardMaterial3D:
	return Fx.pbr("rock", tint, 0.45, rough)

## Scanned walls are warmer and brighter than the storm calls for; this cools them.
func _cool(tint: Color) -> Color:
	return Color(1, 1, 1) if tint == STONE_MID else Color(0.66, 0.69, 0.74)

## A solid stone block. `walk` adds it to the droids' path map.
func _stone(size: Vector3, pos: Vector3, tint := STONE_MID, solid := true, walk := true, tex := "block") -> void:
	if size.y >= 1.8 and maxf(size.x, size.z) >= 1.8:
		stonework.wall(self, size, pos, _cool(tint))
	else:
		stonework.blocks(self, size, pos, _rock_mat(tint.lightened(0.12), 0.55))
	if solid:
		_collide(size, pos, walk and pos.y - size.y * 0.5 < 1.0)

func _scan(asset: String, pos: Vector3, yaw := 0.0, s := 1.0, tint: Variant = null) -> Node3D:
	var node: Node3D = load("res://assets/models/%s/%s.gltf" % [asset, asset]).instantiate()
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation.y = deg_to_rad(yaw)
	holder.scale = Vector3.ONE * s
	holder.add_child(node)
	add_child(holder)
	if tint != null:
		for m in node.find_children("*", "MeshInstance3D", true, false):
			(m as MeshInstance3D).material_override = tint
	return holder

## Far scenery: no shadows, and the lighter mesh versions, so it costs little.
func _backdrop(asset: String, pos: Vector3, yaw: float, s: float) -> void:
	for m in _scan(asset, pos, yaw, s).find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).lod_bias = 0.15
		(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _quad(size: Vector2, pos: Vector3, code: String, params := {}, yaw := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	q.subdivide_depth = 0
	q.subdivide_width = 6
	mi.mesh = q
	var m := ShaderMaterial.new()
	m.shader = Style.shader(code)
	for k in params:
		m.set_shader_parameter(k, params[k])
	mi.material_override = m
	mi.position = pos
	mi.rotation.y = deg_to_rad(yaw)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

func _spray(pos: Vector3, box: Vector3, amount: int, size: float, color: Color, up: float, life: float, gravity := -4.0) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.preprocess = life
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = box
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = up * 0.4
	p.initial_velocity_max = up
	p.gravity = Vector3(0, gravity, 0)
	var m := SphereMesh.new()
	m.radius = size
	m.height = size * 2.0
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	m.material = mat
	p.mesh = m
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p

func _waterfall(x: float, z: float, width: float, top: float, bottom := 0.0, yaw := 0.0) -> void:
	_quad(Vector2(width, top - bottom), Vector3(x, (top + bottom) * 0.5, z), FALL, {"seed": x * 3.1}, yaw)
	_quad(Vector2(width * 0.7, top - bottom), Vector3(x + 0.1, (top + bottom) * 0.5, z + 0.12), FALL, {"seed": x * 7.7}, yaw)
	_spray(Vector3(x, bottom + 0.15, z + 0.4), Vector3(width * 0.45, 0.1, 0.3), 90, 0.05, Color(0.75, 0.86, 0.95, 0.35), 2.6, 0.9)
	var sound := AudioStreamPlayer3D.new()
	sound.stream = Fx.rain_loop()
	sound.position = Vector3(x, bottom + 1.0, z + 0.5)
	sound.unit_size = 4.0
	sound.volume_db = -8.0
	sound.pitch_scale = 0.55
	sound.autoplay = true
	add_child(sound)

# --- the place ----------------------------------------------------------------------------------

func _sky() -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := PanoramaSkyMaterial.new()
	sm.panorama = load("res://assets/sky/storm.hdr")
	sm.energy_multiplier = 0.2
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.38, 0.52, 0.68)
	e.ambient_light_energy = 0.8
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 1.15
	e.glow_enabled = true
	e.glow_intensity = 0.8
	e.glow_bloom = 0.05
	e.ssao_enabled = false
	e.ssao_intensity = 2.5
	e.ssil_enabled = false
	# Screen-space reflections are off: they smeared the image in test renders.
	e.ssr_enabled = false
	e.fog_enabled = true
	e.fog_light_color = Color(0.20, 0.29, 0.38)
	e.fog_density = 0.016
	e.fog_sky_affect = 0.3
	e.adjustment_enabled = true
	e.adjustment_contrast = 1.1
	e.adjustment_saturation = 0.92
	environment = e
	we.environment = e
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.62, 0.74, 0.92)
	moon.light_energy = 0.9
	moon.rotation_degrees = Vector3(-48, 32, 0)
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 60.0
	add_child(moon)

func _floor_and_water() -> void:
	Fx.box(self, Vector3(34, 0.2, 34), Vector3(16, -0.1, 16), Fx.pbr("floor", Color(0.34, 0.39, 0.43), 0.33, 0.3, 0.25))
	_collide(Vector3(34, 0.2, 34), Vector3(16, -0.1, 16), false)
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(15.0, 21.0)
	water.mesh = plane
	var m := ShaderMaterial.new()
	m.shader = Style.shader(WATER)
	water.material_override = m
	water.position = Vector3(16, 0.045, 15.5)
	add_child(water)
	# Stone kerb round the pool, with gaps to wade through.
	for z in [7.0, 12.0, 17.0, 22.0]:
		for x in [8.35, 23.65]:
			_stone(Vector3(0.4, 0.16, 3.2), Vector3(x, 0.08, z), STONE_DARK, false)

## Castle walls round the whole court, with towers, cliffs behind and water pouring over.
func _cliffs() -> void:
	var tint := Color(0.62, 0.66, 0.70)
	# [visual size, visual centre, collision size, collision centre]
	for side in [
			[Vector3(2.4, 6.4, 34), Vector3(-0.8, 3.2, 16), Vector3(0.8, 7, 34), Vector3(0.0, 3.5, 16)],
			[Vector3(2.4, 6.4, 34), Vector3(32.8, 3.2, 16), Vector3(0.8, 7, 34), Vector3(32.0, 3.5, 16)],
			[Vector3(34, 6.0, 2.4), Vector3(16, 3.0, 32.8), Vector3(34, 7, 0.8), Vector3(16, 3.5, 32.0)],
			[Vector3(34, 8.0, 2.4), Vector3(16, 4.0, -0.9), Vector3(34, 9, 0.8), Vector3(16, 4.5, 0.0)]]:
		stonework.wall(self, side[0], side[1], tint)
		_collide(side[2], side[3], true)
	for x in [-1.5, 33.5]:
		stonework.piece(self, "tower_round", Vector3(7.5, 12.5, 7.5), Vector3(x, 6.25, -0.5), tint)
		stonework.piece(self, "tower_round", Vector3(5.5, 9.0, 5.5), Vector3(x, 4.5, 21.0), tint)
	for i in 4:
		var z := 1.0 + i * 10.0
		for x in [-7.0, 39.0]:
			_backdrop("namaqualand_cliff_01", Vector3(x, rng.randf_range(2.0, 4.0), z + rng.randf_range(-2.0, 2.0)), 90.0 if x < 16 else -90.0, rng.randf_range(2.0, 2.7))
		_backdrop("namaqualand_cliff_01", Vector3(-2.0 + i * 12.0, 3.0, 40.0), 180.0, rng.randf_range(2.0, 2.6))
	# Mountains behind the temple.
	for m in [[-18.0, -30.0, 4.2, 25.0], [8.0, -42.0, 5.2, -5.0], [34.0, -34.0, 4.6, -30.0], [56.0, -18.0, 4.0, -55.0], [-26.0, 2.0, 3.6, 70.0]]:
		_backdrop("mountainside", Vector3(m[0], -3.0, m[1]), m[3], m[2])
	_waterfall(0.75, 23.0, 2.4, 6.4, 0.0, 90.0)
	_waterfall(31.25, 8.0, 3.0, 6.4, 0.0, -90.0)
	_waterfall(31.25, 25.0, 1.8, 6.4, 0.0, -90.0)

## The temple front: stepped tiers, the great doorway, banners, windows and the guardian.
func _facade() -> void:
	# Tiers, each set further back and higher.
	for tier in [[2.6, 0.0, 5.2, 24.0, 2.2], [1.7, 5.2, 4.0, 19.0, 1.4], [1.0, 9.2, 3.4, 13.0, 0.9], [0.6, 12.6, 3.0, 7.0, 0.6]]:
		var depth: float = tier[4]
		var z: float = tier[0]
		var y: float = tier[1]
		var h: float = tier[2]
		var w: float = tier[3]
		for x in [16.0 - w * 0.5 + (w * 0.5 - 2.6) * 0.5, 16.0 + w * 0.5 - (w * 0.5 - 2.6) * 0.5]:
			_stone(Vector3(w * 0.5 - 2.6, h, depth), Vector3(x, y + h * 0.5, z), STONE_MID if y < 5.0 else STONE_DARK, y < 1.0, true, "block")
		if y > 3.0:
			_stone(Vector3(5.2, h, depth * 0.8), Vector3(16, y + h * 0.5, z - 0.2), STONE_DARK, false)
		# Cornice and pilasters.
		_stone(Vector3(w + 0.5, 0.35, depth + 0.5), Vector3(16, y + h, z), STONE_DARK, false, false, "stone")
		var n := int(w / 3.0)
		for i in n + 1:
			var px := 16.0 - w * 0.5 + 0.3 + i * (w - 0.6) / n
			if absf(px - 16.0) > 2.9:
				_stone(Vector3(0.55, h - 0.2, 0.35), Vector3(px, y + h * 0.5, z + depth * 0.5 + 0.1), STONE_MID, false)
	# Great doorway with a warm hall behind it.
	for x in [13.0, 19.0]:
		_stone(Vector3(0.9, 5.4, 1.2), Vector3(x, 2.7, 3.7), STONE_MID, true, true, "stone")
	_stone(Vector3(7.4, 0.9, 1.4), Vector3(16, 5.5, 3.7), STONE_DARK, false, false, "stone")
	Fx.box(self, Vector3(5.2, 4.8, 0.2), Vector3(16, 2.4, 1.3), _paint(Color(0.16, 0.08, 0.04), 0.9))
	Fx.box(self, Vector3(1.7, 3.4, 0.05), Vector3(16, 1.7, 1.45), _paint(EMBER, 0.6, 0.0, 1.6))
	for i in 4:
		_stone(Vector3(5.2, 0.14, 0.45), Vector3(16, 0.07 + i * 0.13, 3.4 - i * 0.45), STONE_MID, false)
	_collide(Vector3(5.2, 2.0, 1.6), Vector3(16, 1.0, 1.9))
	_lamp(Vector3(16, 3.2, 3.2), EMBER, 3.0, 9.0, true)
	# Lit windows.
	for p in [Vector2(9.0, 2.6), Vector2(11.0, 2.6), Vector2(21.0, 2.6), Vector2(23.0, 2.6), Vector2(12.0, 7.2), Vector2(20.0, 7.2), Vector2(14.0, 10.8), Vector2(18.0, 10.8)]:
		var z := 3.73 if p.y < 5.0 else (2.43 if p.y < 9.0 else 1.47)
		Fx.box(self, Vector3(0.6, 1.3, 0.05), Vector3(p.x, p.y, z), _paint(EMBER.darkened(0.15), 0.6, 0.0, 1.8))
		Fx.box(self, Vector3(0.08, 1.3, 0.1), Vector3(p.x, p.y, z + 0.02), _paint(Color(0.05, 0.04, 0.04)))
		_stone(Vector3(0.95, 0.22, 0.3), Vector3(p.x, p.y + 0.76, z + 0.08), STONE_DARK, false, false, "stone")
	for p in [Vector3(10, 2.8, 4.6), Vector3(22, 2.8, 4.6)]:
		_lamp(p, EMBER, 1.3, 5.0)
	# Banners.
	_banner(Vector3(16.0, 8.3, 4.0), 2.1, 5.6)
	_banner(Vector3(8.0, 4.0, 4.1), 1.3, 3.8)
	_banner(Vector3(24.0, 4.0, 4.1), 1.3, 3.8)
	_lamp(Vector3(16, 7.5, 5.2), Color(1.0, 0.25, 0.2), 1.6, 5.0)
	# The guardian: a giant carved head watching the court.
	_stone(Vector3(3.6, 2.0, 2.2), Vector3(23.2, 6.2, 2.4), STONE_DARK, false, false, "stone")
	_scan("marble_bust_01", Vector3(23.0, 7.2, 3.0), -8.0, 11.5, _rock_mat(Color(0.42, 0.52, 0.48), 0.5))
	_lamp(Vector3(21.2, 8.0, 5.0), Color(0.55, 0.8, 0.9), 1.4, 6.0)
	for x in [8.6, 23.4]:
		_scan("lion_head", Vector3(x, 0.9, 5.0), 0.0, 4.0, _rock_mat(STONE_MID))
		_stone(Vector3(1.6, 0.9, 1.4), Vector3(x, 0.45, 4.9), STONE_DARK, true, true, "stone")
	for x in [11.9, 20.1]:
		stonework.blocks(self, Vector3(1.1, 0.8, 1.1), Vector3(x, 0.4, 4.6), _rock_mat(STONE_DARK.lightened(0.2)))
		_scan("gothic_statue", Vector3(x, 2.5, 4.6), 0.0, 1.7, _rock_mat(Color(0.55, 0.62, 0.60), 0.45))
		_collide(Vector3(1.1, 2.6, 1.1), Vector3(x, 1.3, 4.6))
	for f in [[10.2, 4.05, 1.5, 5.2], [21.8, 4.05, 1.2, 5.2], [13.4, 2.6, 1.0, 9.2], [6.0, 3.0, 2.0, 8.0], [26.8, 3.0, 2.6, 8.5]]:
		_waterfall(f[0], f[1], f[2], f[3])

func _banner(pos: Vector3, w: float, h: float) -> void:
	# Hanging folds: narrow strips, each a little darker or lighter than the next.
	var strips := 5
	for i in strips:
		var shade := BANNER.darkened(0.18 * (i % 2))
		Fx.box(self, Vector3(w / strips, h, 0.04), pos + Vector3(-w * 0.5 + w / strips * (i + 0.5), 0, 0.015 * (i % 2)), _paint(shade, 0.8, 0.0))
	Fx.box(self, Vector3(w + 0.25, 0.1, 0.1), pos + Vector3(0, h * 0.5, 0), _paint(Color(0.12, 0.09, 0.06), 0.4, 0.7))
	# Emblem: a pale winged spear.
	var pale := _paint(Color(0.85, 0.8, 0.74), 0.6, 0.0, 0.25)
	var k := MK.new()
	k.block(pale, Vector3(0, 0, 0), Vector3(w * 0.07, h * 0.3, 0.02))
	for side in [-1.0, 1.0]:
		k.block(pale, Vector3(side * w * 0.17, h * 0.05, 0), Vector3(w * 0.3, h * 0.045, 0.02), Vector3(0, 0, side * 0.75))
		k.block(pale, Vector3(side * w * 0.12, -h * 0.02, 0), Vector3(w * 0.2, h * 0.035, 0.02), Vector3(0, 0, side * 0.75))
	_place(k, pos + Vector3(0, 0, 0.13))

## Roofed side chambers. Stone needs explosives, the wooden screens can be shot through.
func _chambers() -> void:
	for side in [[2.0, 8.0], [30.0, 24.0]]:
		var outer: float = side[0]
		var inner: float = side[1]
		_temple_wall(Vector2(inner, 10), Vector2(inner, 20), "brick", "stone", [[1.2, 2.6, 0.0, 2.4], [3.6, 6.4, 1.0, 2.0], [7.4, 8.8, 0.0, 2.4]])
		var lo := minf(outer, inner)
		var hi := maxf(outer, inner)
		_temple_wall(Vector2(lo, 10), Vector2(hi, 10), "brick", "stone", [[2.2, 3.8, 0.0, 2.4]])
		_temple_wall(Vector2(lo, 20), Vector2(hi, 20), "brick", "stone", [[2.2, 3.8, 0.0, 2.4]])
		_temple_wall(Vector2(lo, 15), Vector2(hi, 15), "drywall", "wood", [[1.0, 2.4, 0.0, 2.4]])
		var mid := (lo + hi) * 0.5
		_stone(Vector3(hi - lo + 0.6, 0.35, 10.6), Vector3(mid, 3.17, 15), STONE_DARK, true, false, "stone")
		_stone(Vector3(hi - lo + 1.0, 0.25, 11.0), Vector3(mid, 3.46, 15), STONE_MID, false)
		for z in [12.5, 17.5]:
			_lamp(Vector3(mid, 2.5, z), EMBER if z < 15 else Color(0.45, 0.7, 0.9), 1.1, 5.5)
		for p in [Vector3(mid - 1.6, 0, 11.3), Vector3(mid + 1.4, 0, 18.4)]:
			_scan("wooden_crate_02", p, 90.0, 1.4)
			_collide(Vector3(1.6, 0.65, 0.75), p + Vector3(0, 0.33, 0))

func _temple_wall(a: Vector2, b: Vector2, kind: String, surface: String, cuts: Array = [], height := 3.0) -> void:
	var w := Wall.new()
	w.height = height
	w.setup(a, b, kind, Color.WHITE, surface)
	add_child(w)
	for c in cuts:
		w.cut(c[0], c[1], c[2], c[3])
	var trim := Fx.pbr("rock", STONE_DARK, 0.7, 0.6) if surface == "stone" else Fx.pbr("wood", Color(0.25, 0.18, 0.12), 0.8, 0.6)
	for c in cuts:
		w.add_frame(c[0], c[1], c[2], c[3], trim)
	walls.append(w)

func _column(x: float, z: float, h: float) -> void:
	var stone := _rock_mat(STONE_MID.lightened(0.1), 0.55)
	stonework.blocks(self, Vector3(1.2, 0.4, 1.2), Vector3(x, 0.2, z), stone)
	var y := 0.4
	while y < h - 0.05:
		var drum := minf(0.75, h - y)
		var w := 0.86 - 0.12 * y / 5.4
		# Two blocks crossed at 45 degrees make a rounded drum.
		for turn in [0.0, PI * 0.25]:
			var mi := MeshInstance3D.new()
			mi.mesh = stonework._rough[rng.randi() % 8]
			mi.material_override = stone
			mi.transform = Transform3D(Basis(Vector3.UP, turn + rng.randf_range(-0.08, 0.08)) * Basis.from_scale(Vector3(w, drum * 1.02, w) * Vector3(0.92, 1, 0.92)), Vector3(x + rng.randf_range(-0.02, 0.02), y + drum * 0.5, z + rng.randf_range(-0.02, 0.02)))
			add_child(mi)
		y += drum
	if h > 4.0:
		stonework.blocks(self, Vector3(1.35, 0.42, 1.35), Vector3(x, h + 0.2, z), stone)
	_collide(Vector3(0.95, h, 0.95), Vector3(x, h * 0.5, z))

## A broken wall of loose blocks: cover, and the frame on the left of the first view.
func _ruin(from: Vector3, step: Vector3, heights: Array) -> void:
	for i in heights.size():
		var base := from + step * i
		var y := 0.0
		var row := 0
		while y < heights[i] - 0.05:
			var h := 0.38
			var jitter := Vector3(rng.randf_range(-0.04, 0.04), 0, rng.randf_range(-0.04, 0.04))
			var along := 0.62 if row % 2 == 0 else 0.55
			var size := Vector3(along, h - 0.02, 0.55) if absf(step.x) > absf(step.z) else Vector3(0.55, h - 0.02, along)
			# Knock a few blocks off the top so the edge reads as broken.
			if y + h * 2.0 >= heights[i] and rng.randf() < 0.3:
				y += h
				continue
			stonework.blocks(self, size * 1.04, base + jitter + Vector3(0, y + h * 0.5, 0), _rock_mat(Color(0.60, 0.63, 0.64).darkened(snappedf(rng.randf() * 0.3, 0.1)), 0.55))
			y += h
			row += 1
		var cs := Vector3(0.62, heights[i], 0.55) if absf(step.x) > absf(step.z) else Vector3(0.55, heights[i], 0.62)
		_collide(cs, base + Vector3(0, heights[i] * 0.5, 0))

func _courtyard() -> void:
	# Gate ruins between the start and the court, open in the middle.
	_ruin(Vector3(9.0, 0, 27.0), Vector3(0.6, 0, 0), [1.2, 1.9, 2.3, 3.0, 3.4, 3.8, 3.4, 3.0, 2.7, 1.5, 0.8])
	_ruin(Vector3(19.4, 0, 26.4), Vector3(0.6, 0, 0), [0.8, 1.2, 1.2, 2.3, 2.7, 1.9, 1.1])
	for z in [8.0, 13.0, 18.0, 23.0]:
		_column(9.8, z, 5.4 if z < 20.0 else 2.2)
		_column(22.2, z, 5.4 if z != 18.0 else 1.9)
	_ruin(Vector3(12.0, 0, 20.5), Vector3(0.6, 0, 0), [0.8, 1.1, 1.1, 0.8])
	_ruin(Vector3(18.6, 0, 13.0), Vector3(0.6, 0, 0), [1.1, 1.5, 1.1])
	_ruin(Vector3(13.6, 0, 11.0), Vector3(0, 0, 0.6), [0.8, 1.1, 0.8])
	# Lanterns on the columns, warm against the storm.
	for p in [Vector3(10.35, 2.6, 8.0), Vector3(21.65, 2.6, 8.0), Vector3(10.35, 2.6, 18.0), Vector3(21.65, 2.6, 13.0), Vector3(21.65, 2.6, 23.0)]:
		Fx.box(self, Vector3(0.2, 0.34, 0.2), p, _paint(EMBER, 0.5, 0.0, 3.0))
		Fx.box(self, Vector3(0.3, 0.07, 0.3), p + Vector3(0, 0.22, 0), _paint(Color(0.07, 0.05, 0.04), 0.4, 0.7))
		_lamp(p + Vector3(0.25 if p.x < 16 else -0.25, 0, 0.2), EMBER, 1.5, 6.0)
	# A fallen column lying in the water.
	var k := MK.new()
	k.cyl(Fx.pbr("block", STONE_MID, 0.5, 0.4), Vector3(0, 0.34, 0), 0.42, 3.6, Vector3.ZERO, 0, 12)
	_place(k, Vector3(18.6, 0, 19.0), 24.0)
	_collide(Vector3(3.2, 0.75, 1.3), Vector3(18.6, 0.38, 19.0))
	for p in [Vector3(4.0, 0, 27.0), Vector3(28.0, 0, 27.5)]:
		_scan("Barrel_01", p, 0.0, 1.3)
		_collide(Vector3(0.75, 1.15, 0.75), p + Vector3(0, 0.57, 0))

## Leaves built one by one and drawn in a single batch.
func _leaves(centres: Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in [Vector3(-0.5, 0, 0), Vector3(0, 0, -0.22), Vector3(0.5, 0, 0), Vector3(-0.5, 0, 0), Vector3(0.5, 0, 0), Vector3(0, 0, 0.22)]:
		st.set_normal(Vector3.UP)
		st.add_vertex(p)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = st.commit()
	mm.instance_count = centres.size()
	for i in centres.size():
		var b := Basis.from_euler(Vector3(rng.randf_range(-1.2, 1.2), rng.randf() * TAU, rng.randf_range(-1.2, 1.2))).scaled(Vector3.ONE * rng.randf_range(0.24, 0.46))
		mm.set_instance_transform(i, Transform3D(b, centres[i]))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var m := StandardMaterial3D.new()
	m.albedo_color = MOSS
	m.roughness = 0.45
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mmi.material_override = m
	add_child(mmi)

## A curtain of vines hanging from a point.
func _vines(at: Vector3, along: Vector3, out: Array, strands: int) -> void:
	for s in strands:
		var top := at + along * rng.randf_range(-1.0, 1.0)
		var length := rng.randf_range(0.8, 2.8)
		var y := 0.0
		while y < length:
			out.append(top + Vector3(rng.randf_range(-0.12, 0.12), -y, rng.randf_range(-0.12, 0.12)))
			y += 0.07

func _greenery() -> void:
	var leaves: Array = []
	for i in 10:
		var z := 2.0 + i * 3.1
		_vines(Vector3(0.65, rng.randf_range(4.0, 7.2), z), Vector3(0, 0, 1.3), leaves, 9)
		_vines(Vector3(31.35, rng.randf_range(4.0, 7.2), z), Vector3(0, 0, 1.3), leaves, 9)
	for p in [Vector3(7.5, 5.4, 4.0), Vector3(11.5, 9.3, 2.6), Vector3(20.5, 9.3, 2.6), Vector3(26.0, 5.4, 4.0), Vector3(14.0, 12.8, 1.7), Vector3(18.5, 12.8, 1.7), Vector3(13.0, 5.9, 4.3)]:
		_vines(p, Vector3(1.4, 0, 0), leaves, 14)
	for x in [5.0, 27.0]:
		_vines(Vector3(x, 3.4, 20.5), Vector3(2.8, 0, 0), leaves, 16)
		_vines(Vector3(x, 3.4, 9.5), Vector3(2.8, 0, 0), leaves, 10)
	for i in 46:
		var side := i % 2
		var clump := Vector3(0.9 if side == 0 else 31.1, rng.randf_range(6.3, 8.6), rng.randf_range(1.0, 31.0))
		for j in 110:
			leaves.append(clump + Vector3(rng.randf_range(-0.9, 0.9), rng.randf_range(-0.6, 0.8), rng.randf_range(-1.2, 1.2)))
	for x in [3.0, 6.0, 26.0, 29.0]:
		for j in 220:
			leaves.append(Vector3(x, 8.8, 0.9) + Vector3(rng.randf_range(-1.6, 1.6), rng.randf_range(-0.7, 0.9), rng.randf_range(-0.5, 0.8)))
	for i in 900:
		var at := Vector3(rng.randf_range(1.0, 31.0), 0.0, rng.randf_range(4.0, 31.0))
		var edge := rng.randi() % 3
		if edge == 0:
			at.x = rng.randf_range(0.5, 1.5)
		elif edge == 1:
			at.x = rng.randf_range(30.5, 31.5)
		else:
			at.z = rng.randf_range(30.6, 31.5)
		at.y = rng.randf_range(0.03, 0.35)
		leaves.append(at)
	_leaves(leaves)
	for p in [Vector3(1.6, 0, 5.0), Vector3(30.3, 0, 4.6), Vector3(1.5, 0, 29.0), Vector3(30.4, 0, 30.0), Vector3(8.8, 0, 5.4), Vector3(23.0, 0, 30.6), Vector3(9.3, 0, 27.6), Vector3(1.4, 0, 9.0)]:
		_scan("fern_02", p, rng.randf() * 360.0, 0.9)
	# Fallen stone and mossy rock, so no edge is a clean line.
	for i in 70:
		var at := Vector3(rng.randf_range(0.8, 31.2), 0.0, rng.randf_range(5.0, 31.2))
		if i % 3 == 0:
			at.x = rng.randf_range(0.7, 1.8)
		elif i % 3 == 1:
			at.x = rng.randf_range(30.2, 31.3)
		elif absf(at.x - 16.0) < 7.0:
			at.x = 9.0 if i % 2 else 23.0
		_scan("namaqualand_boulder_02", at, rng.randf() * 360.0, rng.randf_range(0.12, 0.38), _rock_mat(Color(0.45, 0.50, 0.50), 0.45))
	for p in [Vector3(2.0, 0, 3.0), Vector3(29.5, 0, 3.5), Vector3(8.0, 0, 30.8), Vector3(19.0, 0, 30.8)]:
		_scan("rock_moss_set_02", p, rng.randf() * 360.0, 0.7)
	_scan("root_cluster_01", Vector3(2.0, 0, 30.0), 40.0, 0.8)
	_scan("rock_moss_set_01", Vector3(28.5, 0, 30.5), 0.0, 0.55)
	_collide(Vector3(3.0, 0.8, 2.0), Vector3(28.8, 0.4, 30.4))

func _braziers() -> void:
	for p in [Vector3(12.0, 0, 5.6), Vector3(20.0, 0, 5.6), Vector3(9.8, 0, 25.0), Vector3(22.2, 0, 25.2)]:
		_stone(Vector3(0.7, 1.0, 0.7), p + Vector3(0, 0.5, 0), STONE_DARK, true, true, "stone")
		_scan("stone_fire_pit", p + Vector3(0, 1.08, 0), 0.0, 0.6)
		_spray(p + Vector3(0, 1.2, 0), Vector3(0.2, 0.05, 0.2), 40, 0.06, Color(1.0, 0.5, 0.12, 0.8), 1.3, 0.55, 1.5)
		_spray(p + Vector3(0, 1.4, 0), Vector3(0.15, 0.05, 0.15), 14, 0.018, Color(1.0, 0.8, 0.35, 1.0), 2.4, 1.1, 0.4)
		_lamp(p + Vector3(0, 1.7, 0), EMBER, 2.2, 7.5, true)

func _dropship() -> void:
	var hull := _paint(Color(0.13, 0.15, 0.18), 0.35, 0.8)
	var k := MK.new()
	k.block(hull, Vector3.ZERO, Vector3(2.2, 0.8, 4.6), Vector3.ZERO, 0.3, 1, Vector2(0.7, 0.85), Vector2(0.85, 0.9))
	k.block(hull, Vector3(0, -0.1, 2.9), Vector3(1.0, 0.5, 1.4), Vector3.ZERO, 0.18, 1, Vector2.ONE, Vector2(0.55, 0.6))
	for side in [-1.0, 1.0]:
		k.block(hull, Vector3(side * 2.6, 0.15, -0.4), Vector3(3.2, 0.14, 1.5), Vector3(0, side * 0.18, side * 0.16), 0.05)
		k.cyl(hull, Vector3(side * 4.0, 0.35, -0.6), 0.45, 1.8, Vector3.ZERO, 2, 14, 0.55)
		k.tube(_paint(Color(1.0, 0.35, 0.15), 0.4, 0.0, 4.0), Vector3(side * 4.0, 0.35, -1.55), 0.4, 0.22, 0.07, Vector3.ZERO, 2, 14)
		k.block(hull, Vector3(side * 0.9, 0.7, -1.9), Vector3(0.12, 1.1, 1.0), Vector3(0, 0, -side * 0.45), 0.04)
	for x in [-4.0, -1.1, 1.1, 4.0]:
		k.sphere(_paint(Color(1.0, 0.25, 0.18), 0.4, 0.0, 5.0), Vector3(x, -0.15, 0.2), Vector3(0.09, 0.09, 0.09))
	k.block(_paint(Color(1.0, 0.2, 0.15), 0.3, 0.0, 3.0), Vector3(0, 0.12, 2.35), Vector3(0.8, 0.07, 0.05))
	var ship := _place(k, Vector3(22.0, 14.5, 7.0), -30.0)
	var bob := ship.create_tween().set_loops()
	bob.tween_property(ship, "position", Vector3(20.8, 15.0, 7.6), 4.0).set_trans(Tween.TRANS_SINE)
	bob.tween_property(ship, "position", Vector3(22.0, 14.5, 7.0), 4.0).set_trans(Tween.TRANS_SINE)
	var beam := SpotLight3D.new()
	beam.light_color = Color(0.75, 0.88, 1.0)
	beam.light_energy = 6.0
	beam.spot_range = 22.0
	beam.spot_angle = 17.0
	beam.rotation_degrees = Vector3(-80, 0, 0)
	ship.add_child(beam)

func _weather() -> void:
	var p := CPUParticles3D.new()
	p.amount = 2600
	p.lifetime = 0.8
	p.preprocess = 1.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(17, 0.2, 17)
	p.direction = Vector3(0.08, -1, 0)
	p.spread = 1.5
	p.initial_velocity_min = 13.0
	p.initial_velocity_max = 16.0
	var drop := BoxMesh.new()
	drop.size = Vector3(0.006, 0.34, 0.006)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.68, 0.8, 0.95, 0.38)
	drop.material = m
	p.mesh = drop
	p.position = Vector3(16, 11.0, 16)
	p.visibility_aabb = AABB(Vector3(-18, -14, -18), Vector3(36, 16, 36))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	var audio := AudioStreamPlayer.new()
	audio.stream = Fx.rain_loop()
	audio.volume_db = -20.0
	audio.autoplay = true
	add_child(audio)
