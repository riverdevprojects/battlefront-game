extends "res://scripts/level.gd"
## "Flooded Temple": built after the chosen concept art. Rain, waterfalls, wet stone,
## red banners, a carved guardian and a droid dropship overhead.

const STONE_DARK := Color(0.30, 0.33, 0.36)
const STONE_MID := Color(0.46, 0.49, 0.50)
const MOSS := Color(0.10, 0.20, 0.12)
const EMBER := Color(1.0, 0.55, 0.18)

const WATER := """
shader_type spatial;
render_mode blend_mix, specular_schlick_ggx, depth_draw_never;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform float rings = 0.4;
uniform float flood = 0.0;  // 1: wading water that reads the floor under it; 0: a thin film
uniform vec2 size = vec2(34.0);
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
	slope += vec2(noise(p * vec2(6.0,22.0) + TIME)-.5, noise(p*vec2(4.0,14.0)-TIME)-.5)*.19;
	float alpha = 0.66;
	vec3 col = vec3(0.012, 0.03, 0.04);
	if (flood > 0.5) {
		// The floor (or a stone) under this point: how deep the water is and how far we look through it.
		float z = textureLod(depth_tex, SCREEN_UV, 0.0).r;
		vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
		vec3 under = (INV_VIEW_MATRIX * vec4(v.xyz / v.w, 1.0)).xyz;
		float depth = wpos.y - under.y;
		float through = length(wpos - under);
		float foam = smoothstep(0.045, 0.0, depth) * (0.55 + 0.45 * noise(p * 9.0 + TIME * 0.6));
		foam += smoothstep(0.12, 0.03, depth) * smoothstep(0.55, 0.8, noise(p * 6.0 - TIME * 0.5)) * 0.5;
		col = mix(vec3(0.03, 0.05, 0.05), vec3(0.008, 0.022, 0.03), smoothstep(0.1, 1.2, through));
		alpha = clamp(0.18 + through * 0.55, 0.18, 0.9);
		float pool = distance(p,vec2(9.8,5.0));
		foam += (1.0-smoothstep(.23,2.65,pool))*smoothstep(.34,.76,noise(p*7.4+TIME*1.75));
		col = mix(col, vec3(0.62, 0.68, 0.7), clamp(foam, 0.0, 1.0) * 0.8);
		alpha = max(alpha, clamp(foam, 0.0, 1.0) * 0.85);
		slope *= 1.0 - clamp(foam, 0.0, 1.0);
		// Ragged shallow edge instead of a straight line.
		vec2 e = min(UV, 1.0 - UV) * size;
		alpha *= smoothstep(0.0, 1.4, min(e.x, e.y) + (noise(p * 1.3) - 0.5) * 1.2);
	}
	ALBEDO = col;
	ALPHA = alpha;
	// Cold spill reflected in broken streaks beneath the cataract.
	vec2 r = p + slope*vec2(4.1,1.8);
	float scatter = exp(-abs(r.x - (9.8 + (r.y-5.0)*.16))*.87)*exp(-abs(r.y-5.)*.135);
	EMISSION = vec3(.26,.43,.71)*scatter*(.28+smoothstep(-.1,.14,slope.y));
	// Fragmented lantern glints in the ripples, projected back towards the eye.
	vec2 eye = CAMERA_POSITION_WORLD.xz;
	vec2 ray = normalize(p-eye+vec2(.0001));
	float streaks = 0.0;
	for (int i = 0; i < 3; i++) {
		vec2 lamp = vec2(13.1 + float(i)*2.9,5.39);
		float offset = abs(dot(lamp-r,vec2(-ray.y,ray.x)));
		streaks += exp(-offset*2.6)*exp(-length(p-lamp)*.18);
	}
	EMISSION += vec3(1.,.38,.11)*streaks*smoothstep(-.018,.167,slope.y);
	ROUGHNESS = 0.09;
	METALLIC = 0.55;
	NORMAL_MAP = vec3(slope * 0.5 + 0.5, 1.0);
}
"""

const FLAME := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform float seed = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void vertex() {
	// Turn to the camera about the upright axis.
	vec3 right = normalize(vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z));
	mat4 upright = mat4(vec4(right, 0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(cross(right, vec3(0.0, 1.0, 0.0)), 0.0), MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * upright;
}
void fragment() {
	float up = 1.0 - UV.y;
	float n = noise(vec2(UV.x * 5.0 + seed, UV.y * 4.0 + TIME * 3.5)) * 0.65 + noise(vec2(UV.x * 11.0, UV.y * 9.0 + TIME * 6.0 + seed)) * 0.35;
	float x = abs(UV.x - 0.5 + (n - 0.5) * 0.45 * up) * 2.0;
	float body = smoothstep(0.0, 0.3, (1.0 - up * 0.85) - x - n * up * 0.7) * smoothstep(0.0, 0.12, UV.y) * smoothstep(1.0, 0.9, UV.y);
	ALBEDO = mix(vec3(0.9, 0.16, 0.01), vec3(1.0, 0.72, 0.22), smoothstep(0.35, 1.0, body * (1.0 - up)));
	ALPHA = body;
}
"""

# Rain that stops at the chamber roofs.
const RAIN := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	bool under_roof = wpos.y < 3.5 && wpos.z > 9.6 && wpos.z < 20.4 && ((wpos.x > 1.5 && wpos.x < 8.5) || (wpos.x > 23.5 && wpos.x < 30.5));
	if (under_roof) { discard; }
	ALBEDO = vec3(0.68, 0.8, 0.95);
	ALPHA = 0.15 * smoothstep(2.0, 5.0, -VERTEX.z);
}
"""

const Stonework := preload("res://scripts/stonework.gd")
const WADE_SIZE := Vector2(16.8, 22.6)
const WADE_CENTRE := Vector3(16.0, 0.24, 15.8)
const RuinShapes := preload("res://scripts/ruin_shapes.gd")
const RUIN_TINT := Color(0.6, 0.56, 0.5)  # dark, mossy, warm grey

var rng := RandomNumberGenerator.new()
var stonework: RefCounted
var _flames: Array = []
var _tops: Array[Vector3] = []  # broken wall tops, for weeds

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

## A piece from tools/ruingen.py (assets/models/arch/ruins.glb), with its collision boxes.
## Turns are about the upright axis in whole quarter turns, so the boxes stay axis-aligned.
func _piece(mesh_name: String, at: Vector3, yaw_deg := 0.0, shape := "", tint := RUIN_TINT) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), at)
	stonework.put(self, "ruins", "ruin_" + mesh_name, xf, tint)
	var turned := absf(sin(deg_to_rad(yaw_deg))) > 0.7
	for b in RuinShapes.BOXES.get(shape, []):
		var size := Vector3(b[3], b[4], b[5])
		if turned:
			size = Vector3(size.z, size.y, size.x)
		var centre: Vector3 = xf * Vector3(b[0], b[1], b[2])
		_collide(size, centre, centre.y - size.y * 0.5 < 1.0)

## A ruined wall piece along local +x from `at`.
func _ruin_wall(name: String, at: Vector3, yaw_deg := 0.0) -> void:
	_piece("wall_" + name, at, yaw_deg, "wall_" + name)
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), at)
	for t in RuinShapes.TOPS.get("wall_" + name, []):
		_tops.append(xf * Vector3(t[0], t[1], t[2]))

## Scans too heavy to draw as they come; tools/lighten.gd makes the light copies.
const LIGHT := ["mountainside", "namaqualand_cliff_01", "root_cluster_01"]

func _scan(asset: String, pos: Vector3, yaw := 0.0, s := 1.0, tint: Variant = null) -> Node3D:
	var node: Node3D
	if asset in LIGHT:
		var light := MeshInstance3D.new()
		light.mesh = load("res://assets/models/light/%s.res" % asset)
		node = light
	else:
		node = load("res://assets/models/%s/%s.gltf" % [asset, asset]).instantiate()
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation.y = deg_to_rad(yaw)
	holder.scale = Vector3.ONE * s
	holder.add_child(node)
	add_child(holder)
	if tint != null:
		for m in node.find_children("*", "MeshInstance3D", true, false) + ([node] if node is MeshInstance3D else []):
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

func _soft_dot() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 32
	t.height = 32
	return t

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
	# A soft round speck facing the camera, so spray reads as mist and not as beads.
	var m := QuadMesh.new()
	m.size = Vector2.ONE * size * 2.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.albedo_color = color
	mat.albedo_texture = _soft_dot()
	m.material = mat
	p.mesh = m
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p

## Three crossed tongues of fire that always face the player.
func _flame(at: Vector3) -> void:
	for i in 3:
		var mi := _quad(Vector2(0.5 - i * 0.08, 0.85 - i * 0.14), at + Vector3((i - 1) * 0.09, 0.36 - i * 0.05, 0), FLAME, {"seed": at.x + i * 2.7})
		mi.extra_cull_margin = 1.0

func _waterfall(x: float, z: float, width: float, top: float, bottom := 0.0, yaw := 0.0, heavy := false) -> void:
	var turn := Basis(Vector3.UP, deg_to_rad(yaw))
	var length_m := top - bottom
	var arc := minf(1.75, length_m * .14)
	var impact := Vector3(x,bottom,z) + turn.z * arc
	for i in (5 if heavy else 3):
		var k := float(i) / (4.0 if heavy else 2.0) - 0.5
		var sheet := QuadMesh.new()
		sheet.size = Vector2(width * (1.04 - absf(k)), length_m)
		sheet.subdivide_width = 24
		sheet.subdivide_depth = 16
		var water := MeshInstance3D.new()
		water.mesh = sheet
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://scripts/cascade.gdshader")
		mat.set_shader_parameter("arc", arc * (1.0 + k*.44))
		mat.set_shader_parameter("length_m", length_m)
		mat.set_shader_parameter("seed", top + i*9.36)
		water.material_override = mat
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		water.transform = Transform3D(turn * Basis(Vector3.UP,k*.69), Vector3(x, (top+bottom)*.5, z) + turn * Vector3(width*k*.65,0,.22*sin(i*2.5)))
		water.extra_cull_margin = 2.6
		add_child(water)
	var mist_box := (turn * Vector3(width*.42,.2,.42)).abs()
	if heavy:
		_spray(impact+Vector3.UP*.23, mist_box, 62, .68, Color(.53,.72,.94,.062), 2.1, 1.4, -.72)
	_spray(impact, mist_box, 94, .185, Color(.66,.78,.9,.12), 2.4, .76)
	_spray(impact, mist_box, 100, .037, Color(.83,.9,1,.44), 3.8, .85, -8.0)
	var sound := AudioStreamPlayer3D.new()
	sound.stream = Fx.rain_loop()
	sound.position = impact + Vector3.UP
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
	sm.energy_multiplier = 0.125
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.43, 0.53, 0.64)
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
	e.fog_light_color = Color(0.24, 0.31, 0.42)
	e.fog_density = 0.021
	e.fog_sky_affect = 0.3
	e.adjustment_enabled = true
	e.adjustment_contrast = 1.1
	e.adjustment_saturation = 0.85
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
	stonework.put_all(self, "floor", Transform3D.IDENTITY, {"floor": Color(0.62, 0.68, 0.72), "dark": Color(0.5, 0.5, 0.5)})
	_collide(Vector3(34, 0.2, 34), Vector3(16, -0.1, 16), false)
	var m := ShaderMaterial.new()
	m.shader = Style.shader(WATER)
	# Wading water over the middle of the court (shin deep, deeper in the old pool), and a thin film
	# over the rest that fills joints and dips. [size, centre, rain rings, flood]
	for w in [[WADE_SIZE, WADE_CENTRE, 0.4, 1.0], [Vector2(34.0, 34.0), Vector3(16, 0.014, 16), 0.25, 0.0]]:
		var water := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = w[0]
		water.mesh = plane
		var wm: ShaderMaterial = m.duplicate()
		wm.set_shader_parameter("rings", w[2])
		wm.set_shader_parameter("flood", w[3])
		wm.set_shader_parameter("size", w[0])
		water.material_override = wm
		water.position = w[1]
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(water)
	# Stones and rubble breaking the surface; the two bigger heaps are cover.
	_piece("rubble_1", Vector3(10.8, 0.0, 16.2), 40.0)
	_collide(Vector3(1.5, 0.6, 1.2), Vector3(10.8, 0.3, 16.2))
	_piece("rubble_0", Vector3(19.6, -0.1, 22.6), 0.0)
	_collide(Vector3(2.0, 0.7, 1.6), Vector3(19.6, 0.35, 22.6))
	for b in [[13.2, 7.4, 20.0], [18.9, 10.6, 70.0], [15.2, 24.4, 130.0], [12.4, 13.2, 200.0], [21.0, 15.0, 250.0], [17.2, 6.4, 310.0], [9.4, 20.0, 15.0], [22.9, 11.2, 95.0], [14.8, 18.6, 160.0]]:
		stonework.put(self, "ruins", "ruin_block_%d" % (int(b[2]) % 6), Transform3D(Basis(Vector3.UP, deg_to_rad(b[2])), Vector3(b[0], -0.04, b[1])), RUIN_TINT)
	for r in [[16.6, 12.6], [11.6, 23.8], [21.6, 7.8], [14.0, 16.0]]:
		_piece("rubble_3", Vector3(r[0], -0.06, r[1]), r[0] * 40.0)
	_splashes()
	# Broken kerb round the pool, with gaps to wade through.
	for z in [7.0, 12.0, 17.0, 22.0]:
		for x in [8.35, 23.65]:
			_piece("kerb_%d" % (int(z + x) % 2), Vector3(x, 0.0, z), 0.0 if x < 16 else 180.0)

## Splashes at the feet of anyone wading through the flooded middle of the court.
var _splash: Dictionary = {}

func _splashes() -> void:
	set_process(true)

func _in_water(p: Vector3) -> bool:
	return absf(p.x - WADE_CENTRE.x) < WADE_SIZE.x * 0.5 - 0.6 and absf(p.z - WADE_CENTRE.z) < WADE_SIZE.y * 0.5 - 0.6

func _process(_delta: float) -> void:
	var game := get_parent()
	if game == null or not ("player" in game) or game.player == null:
		return
	var bodies: Array = [game.player] + game.droids
	for body in bodies:
		if not is_instance_valid(body):
			continue
		if not _splash.has(body):
			var p := _spray(Vector3.ZERO, Vector3(0.18, 0.02, 0.18), 22, 0.035, Color(0.78, 0.86, 0.92, 0.5), 1.6, 0.45, -6.0)
			p.preprocess = 0.0
			p.emitting = false
			_splash[body] = p
		var sp: CPUParticles3D = _splash[body]
		var v: Vector3 = body.velocity
		var moving := Vector2(v.x, v.z).length() > 0.6
		sp.global_position = Vector3(body.global_position.x, WADE_CENTRE.y, body.global_position.z)
		sp.emitting = moving and _in_water(body.global_position) and body.visible

## Castle walls round the whole court, with towers, cliffs behind and water pouring over.
func _cliffs() -> void:
	# Broken walls round the court and the corner towers (tools/ruingen.py, front.glb); the
	# collision stays a plain slab along each side.
	for n in ["ruin_court_west", "ruin_court_east", "ruin_court_south", "ruin_court_north_w", "ruin_court_north_e", "ruin_court_towers"]:
		stonework.put(self, "front", n, Transform3D.IDENTITY, RUIN_TINT)
	for side in [[Vector3(0.8, 7, 34), Vector3(0.0, 3.5, 16)], [Vector3(0.8, 7, 34), Vector3(32.0, 3.5, 16)],
			[Vector3(34, 7, 0.8), Vector3(16, 3.5, 32.0)], [Vector3(34, 9, 0.8), Vector3(16, 4.5, 0.0)]]:
		_collide(side[0], side[1], true)
	# The two smaller towers bulge into the court.
	for x in [0.5, 31.5]:
		_collide(Vector3(1.2, 9.0, 3.6), Vector3(x, 4.5, 21.0))
	for i in 4:
		var z := 1.0 + i * 10.0
		for x in [-7.0, 39.0]:
			_backdrop("namaqualand_cliff_01", Vector3(x, rng.randf_range(2.0, 4.0), z + rng.randf_range(-2.0, 2.0)), 90.0 if x < 16 else -90.0, rng.randf_range(2.0, 2.7))
		_backdrop("namaqualand_cliff_01", Vector3(-2.0 + i * 12.0, 3.0, 40.0), 180.0, rng.randf_range(2.0, 2.6))
	# Mountains behind the temple.
	for m in [[-18.0, -30.0, 4.2, 25.0], [8.0, -42.0, 5.2, -5.0], [34.0, -34.0, 4.6, -30.0], [56.0, -18.0, 4.0, -55.0], [-26.0, 2.0, 3.6, 70.0]]:
		_backdrop("mountainside", Vector3(m[0], -3.0, m[1]), m[3], m[2])
	# Water pours through notches in the side walls.
	_waterfall(0.55, 23.8, 2.2, 5.7, 0.0, 90.0)
	_waterfall(31.45, 8.0, 2.6, 5.6, 0.0, -90.0)
	_waterfall(31.45, 25.0, 1.8, 5.6, 0.0, -90.0)

## Recessed shrines. The hot core is a separate hanging lantern; the wall behind it
## only catches a pool of light, vignetted at the jambs and ceiling.
const GLOW_WINDOW := """
shader_type spatial;
render_mode unshaded;
uniform float seed;
void fragment() {
	vec2 p = UV - vec2(.5,.53);
	float l = exp(-9.0 * length(p*vec2(.91,1.38)));
	float scatter = .88 + .12*sin(seed+TIME*3.4) + .07*cos(UV.x*61.0+seed);
	ALBEDO = vec3(.012,.009,.009) + vec3(1.34,.44,.09)*l*scatter;
}
"""

func _votive(mask: bool) -> Material:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/votive.gdshader")
	mat.set_shader_parameter("grain",load("res://assets/textures/rockface_color.jpg"))
	mat.set_shader_parameter("mask",mask)
	return mat

func _sconce(p: Vector3, scale: float, energy: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, -PI*.5).scaled(Vector3.ONE*scale), p)
	stonework.put(self,"props","metal_lantern",xf)
	stonework.put(self,"props","glow_lantern",xf,Color(1,.72,.37),false)
	_lamp(p+Vector3.UP*.15, EMBER, energy,4.2)

func _facade() -> void:
	for n in ["ashlar_sanctuary", "carved_sanctuary"]:
		stonework.put(self, "front", n, Transform3D.IDENTITY, RUIN_TINT)
	for t in RuinShapes.TOPS.get("front", []):
		_tops.append(Vector3(t[0], t[1], t[2]))
	# Solid mass: the first tier (left; right with its breach), the wings, the portal piers, the sanctum wall.
	_collide(Vector3(9.4, 6.0, 3.3), Vector3(7.3, 3.0, 2.05))
	_collide(Vector3(5.4, 6.5, 3.3), Vector3(22.7, 3.25, 2.05))
	_collide(Vector3(3.0, 3.0, 3.3), Vector3(26.9, 1.5, 2.05))
	_collide(Vector3(2.6, 0.8, 1.4), Vector3(27.0, 0.4, 4.4))
	_collide(Vector3(4.4, 12.0, 1.7), Vector3(2.6, 6.0, 4.55))
	_collide(Vector3(3.2, 8.0, 1.5), Vector3(30.0, 4.0, 4.25))
	for x in [12.95, 19.05]:
		_collide(Vector3(1.9, 10.8, 3.51), Vector3(x, 5.4, 3.04))
	_collide(Vector3(4.0, 5.5, 1.1), Vector3(16, 2.75, 0.95))
	_collide(Vector3(9.0, 3.0, 3.84), Vector3(16, 10.38, 2.4), false)
	# The sanctum glows through the inner door; the tunnel catches it.
	_quad(Vector2(2.2, 3.1), Vector3(16, 1.55, 0.98), "shader_type spatial; render_mode unshaded; void fragment() { ALBEDO = vec3(1.0, 0.42, 0.12) * (0.55 + 0.6 * UV.y * UV.y); }")
	_lamp(Vector3(16, 1.8, 2.4), Color(1,.065,.025), .91, 5.0, true)
	_lamp(Vector3(16.6, 6.1, 3.3), EMBER, 1.8, 5.4)
	# Lit rooms behind the windows.
	for g in RuinShapes.GLOWS:
		_quad(Vector2(g[2], g[3]), Vector3(g[0], g[1] + g[3] * 0.5, g[4]), GLOW_WINDOW, {"seed":g[0]})
		_sconce(Vector3(g[0],g[1]+g[3]*.41,g[4]+.56), 1.55, 1.15)
	for x in [13.1,18.9]:
		_sconce(Vector3(x,5.57,5.39),1.52,2.04)
	_sconce(Vector3(16.56,7.85,4.25),1.64,1.9)
	for p in [Vector3(8.4, 2.8, 4.6), Vector3(23.6, 2.8, 4.6)]:
		_lamp(p, EMBER, 1.3, 5.0)
	# Banners: the great one on the gate pylon, smaller ones on the two wings.
	_banner(Vector3(14.66, 8.12, 5.51), 2.54, 6.55)
	_banner(Vector3(2.4, 8.6, 5.78), 1.1, 3.4)
	_banner(Vector3(30.0, 5.4, 5.65), 1.0, 3.0)
	_lamp(Vector3(14.1, 8.7, 7.6), Color(1.0, 0.71, 0.49), 0.57, 5.0)
	var figure := _votive(false)
	var mask: MeshInstance3D = stonework.put(self,"front","carved_mask",Transform3D.IDENTITY)
	mask.material_override = _votive(true)
	_lamp(Vector3(21.68,9.48,5.21),Color(1,.94,.86),2.92,5.08)
	for x in [7.0, 25.0]:
		_scan("lion_head", Vector3(x, 0.88, 4.29), 0.0, 4.0, figure)
		_piece("ped_lion", Vector3(x, 0.0, 4.4), 0.0 if x < 16 else 180.0)
		_collide(Vector3(1.6, 0.9, 1.4), Vector3(x, 0.45, 4.4))
	for x in [11.6, 20.4]:
		_piece("ped_statue", Vector3(x, 0.0, 4.9), 90.0 if x < 16 else -90.0)
		_scan("gothic_statue", Vector3(x, 2.48, 4.71), 0.0, 1.52, figure)
		_collide(Vector3(1.1, 2.6, 1.1), Vector3(x, 1.3, 4.9))
	# One high lip behind the galleries. Smaller spillways on the ledges.
	_waterfall(9.67,-3.12,3.78,19.2,10.52,0.0,true)
	_waterfall(9.63,2.89,3.36,11.89,5.46,0.0,true)
	_waterfall(9.8,4.07,3.84,6.97,.13,0.0,true)
	_waterfall(26.03,2.55,1.91,9.29,2.7)
	_waterfall(26.94,3.95,2.06,3.22,0.0)
	_waterfall(1.06,5.88,1.54,12.8,0.0)

func _banner(pos: Vector3, w: float, h: float) -> void:
	# One cloth sheet with folds and a sagging hem.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nx := 41
	var ny := 22
	var pts := []
	for i in nx + 1:
		var row := []
		for j in ny + 1:
			var u := float(i) / nx
			var v := float(j) / ny
			var fold := (sin(u * TAU * 3.5 + 0.7 + v) + 0.38 * sin(u * 56.0 - v * 4.0)) * 0.086 * (0.5 + v)
			var hem := h * (0.18 * absf(2.0 * u - 1.0) + 0.042 * sin(i * 4.7) + (0.13 if i % 7 == 2 else 0.0)) * pow(v, 6.0)
			row.append(Vector3((u - 0.5) * w * (1.0 - 0.06 * v), h * 0.5 - v * h + hem, fold))
		pts.append(row)
	for i in nx:
		for j in ny:
			var quad := [pts[i][j], pts[i + 1][j], pts[i + 1][j + 1], pts[i][j], pts[i + 1][j + 1], pts[i][j + 1]]
			for q in quad:
				st.set_uv(Vector2(q.x / w + 0.5, 0.5 - q.y / h))
				st.add_vertex(q)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var cloth := ShaderMaterial.new()
	cloth.shader = Style.shader("""
shader_type spatial;
render_mode cull_disabled;
void fragment() {
	vec2 p = vec2(abs(UV.x-0.5), (UV.y-0.435)*2.45);
	float spear = step(p.x,0.052-abs(p.y)*0.11);
	float feather = 1.0-smoothstep(0.013,0.023,abs(p.y+p.x*1.22-0.15)-p.x*0.134);
	float plume = feather*step(p.x,.332)*step(.058,p.x);
	float lower = (1.0-smoothstep(.022,.04,abs(p.y+p.x*1.26-.29)))*step(p.x,.181)*step(.05,p.x);
	float ink = max(max(plume,lower),spear);
	ALBEDO = mix(vec3(.215,.012,.009),vec3(.67,.54,.43),ink);
	EMISSION = vec3(.105,.074,.06)*ink;
	ROUGHNESS = .9;
}
""")
	mi.material_override = cloth
	mi.position = pos
	add_child(mi)
	var rod := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.04
	cyl.bottom_radius = 0.04
	cyl.height = w + 0.35
	cyl.radial_segments = 8
	rod.mesh = cyl
	rod.rotation.z = PI * 0.5
	rod.position = pos + Vector3(0, h * 0.5, 0.02)
	rod.material_override = _paint(Color(0.12, 0.09, 0.06), 0.4, 0.7)
	add_child(rod)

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
		stonework.put(self, "roof", "stone_roof", Transform3D(Basis(Vector3.UP, 0.0 if outer < 16 else PI), Vector3(mid, 3.0, 15)), Color(0.72, 0.76, 0.8))
		stonework.put(self, "roof", "dark_roof", Transform3D(Basis(Vector3.UP, 0.0 if outer < 16 else PI), Vector3(mid, 3.0, 15)), Color(0.6, 0.64, 0.68))
		_collide(Vector3(hi - lo + 0.6, 0.35, 10.6), Vector3(mid, 3.17, 15), false)
		for z in [12.5, 17.5]:
			_lamp(Vector3(mid, 2.5, z), EMBER if z < 15 else Color(0.45, 0.7, 0.9), 1.9, 6.0)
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
	var kind := ("col_full_a" if int(z) % 2 else "col_full_b") if h > 4.0 else ("col_broken_a" if h > 2.0 else "col_broken_b")
	_piece(kind, Vector3(x, 0, z), float(rng.randi() % 4) * 90.0)
	_collide(Vector3(0.95, h, 0.95), Vector3(x, h * 0.5, z))

func _courtyard() -> void:
	# Gate ruins between the start and the court, open in the middle.
	_ruin_wall("gate_left", Vector3(8.4, 0, 27.0))
	_ruin_wall("gate_right", Vector3(19.4, 0, 26.4))
	# Stone that came off them.
	_piece("rubble_0", Vector3(10.2, 0, 28.3), 90.0)
	_piece("rubble_2", Vector3(12.4, 0, 25.6), 0.0)
	_piece("rubble_1", Vector3(22.6, 0, 25.2), 180.0)
	_piece("rubble_3", Vector3(14.6, 0, 28.0), 0.0)
	for z in [8.0, 13.0, 18.0, 23.0]:
		_column(9.8, z, 5.4 if z < 20.0 else 2.2)
		_column(22.2, z, 5.4 if z != 18.0 else 1.9)
	_ruin_wall("low_a", Vector3(11.7, 0, 20.5))
	_ruin_wall("low_b", Vector3(18.3, 0, 13.0))
	_ruin_wall("low_c", Vector3(13.6, 0, 10.7), -90.0)
	# Lanterns on the columns, warm against the storm.
	for p in [Vector3(10.35, 2.6, 8.0), Vector3(21.65, 2.6, 8.0), Vector3(10.35, 2.6, 18.0), Vector3(21.65, 2.6, 13.0), Vector3(21.65, 2.6, 23.0)]:
		var out := 1.0 if p.x < 16 else -1.0
		var lx := Transform3D(Basis(Vector3.UP, 0.0 if out > 0 else PI), p + Vector3(out * 0.32, -0.2, 0))
		stonework.put(self, "props", "metal_lantern", lx)
		stonework.put(self, "props", "glow_lantern", lx, EMBER, false)
		_lamp(p + Vector3(0.25 if p.x < 16 else -0.25, 0, 0.2), EMBER, 1.5, 6.0)
	# A fallen column lying in the water.
	stonework.put(self, "ruins", "ruin_col_fallen", Transform3D(Basis(Vector3.UP, deg_to_rad(24.0)), Vector3(18.6, -0.08, 19.0)), RUIN_TINT)
	_collide(Vector3(3.2, 0.75, 1.3), Vector3(18.6, 0.38, 19.0))
	for p in [Vector3(4.0, 0, 27.0), Vector3(28.0, 0, 27.5)]:
		_scan("Barrel_01", p, 0.0, 1.3)
		_collide(Vector3(0.75, 1.15, 0.75), p + Vector3(0, 0.57, 0))

## Modelled plants scattered in batches: one MultiMesh per plant kind and material.
func _plants(file_node: String, xforms: Array, tint := Color.WHITE, shadows := false) -> void:
	for node in [file_node, file_node.replace("leaf_", "bark_")]:
		if not stonework.meshes("plants").has(node):
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = stonework.meshes("plants")[node]
		mm.instance_count = xforms.size()
		for i in xforms.size():
			mm.set_instance_transform(i, xforms[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = stonework.material(node, tint)
		if not shadows:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)

func _xf(pos: Vector3, yaw: float, s: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), pos)

func _greenery() -> void:
	# Trees rooted in the broken crowns, plus a second broken silhouette behind them.
	var trees := [[3,18.1,-4,1.24],[6.0,14.04,1.55,.81],[1.3,12.78,4.1,1.1],
		[12.94,19.18,-6.5,.81],[20.84,16.03,-3.62,.94],[25.8,16,-4.5,1.34],
		[31.12,10.63,1.7,1.01],[28.7,8.49,4,.65],[9.3,18.26,-6,.74],
		[-1,9.4,2,1.65],[33,9.4,3,1.02],[-1.8,7.49,21,1.11],[33.12,7.73,21,1.35],
		[-1.8,4.62,10,1.69],[33.6,5.6,14.3,1.42],[4.6,5.7,32.9,1.2],[21.6,5.8,32.95,1.43]]
	for t in trees:
		var xf := _xf(Vector3(t[0],t[1],t[2]), t[0]*2.38, t[3])
		for node in ["leaf_banyan","bark_banyan"]:
			stonework.put(self,"front",node,xf,Color(1.11,1.15,.95),false)
	# Asymmetric growth, thickest where water comes through. Bring the ivy out
	# over the lip of the rolled tiles rather than burying it inside the eaves.
	var ivy_a: Array = []
	var ivy_b: Array = []
	var ledges: Array = []
	for v in [[1.75,12.92,6.23,1.38],[4.64,12.72,6.23,.83],[6.88,14.12,3.54,1.73],
		[8.06,13.95,3.51,.99],[5.46,5.92,4.76,.86],[7.58,5.89,4.76,1.1],
		[11.68,12.49,5.99,1.85],[12.69,12.43,5.96,.85],[17.97,12.41,5.97,.83],
		[20.07,12.48,5.95,1.54],[21.04,14.01,3.62,.92],[24.58,14.02,3.63,1.7],
		[22.03,5.93,4.76,.78],[24.92,5.88,4.72,1.21],[28.53,10.9,3.39,1.26],
		[29.43,8.58,5.97,1.16],[11.93,16.66,-1.46,1.84],[20.86,16.65,-1.44,1.75],
		[2.78,3.46,20.46,1],[6.52,3.46,20.46,.52],[25.57,3.46,20.46,.71],
		[29.24,3.46,20.46,.76],[13.54,2.7,27.45,.47]]:
		var at := Vector3(v[0],v[1],v[2])
		ivy_b.append(_xf(at,0,v[3]))
		if v[3]>1.08:
			ivy_a.append(_xf(at - Vector3(.36, .04, 0),0,v[3]*.86))
		ledges.append(_xf(at+Vector3(0,.013,-.13),v[0],v[3]*1.01))
	for p in [Vector3(9.8,5.38,8),Vector3(22.2,5.38,13),Vector3(22.2,5.38,23),Vector3(9.8,5.38,18)]:
		ledges.append(_xf(p,p.z,.99))
		ivy_b.append(_xf(p + Vector3(.12,0,.62),0,.63))
	for z in [5.0,11.0,17.5,21.8,27.0,30.0]:
		ivy_a.append(_xf(Vector3(.54,5.92,z),PI*.5,1.18))
		ivy_a.append(_xf(Vector3(31.46,5.89,z-.46),-PI*.5,1.18))
	for x in [8.44,23.56]:
		for z in [10.86,15.82,19.43]:
			ivy_b.append(_xf(Vector3(x,3.48,z),PI*.5 if x<16 else -PI*.5,.61))
			ledges.append(_xf(Vector3(x,3.47,z),z,.71))
	for x in [3.3,9.5,15.22,24.3,29.63]:
		ivy_b.append(_xf(Vector3(x,5.5,31.49), PI, 1.24))
	_plants("leaf_ivy_a", ivy_a, Color(1.66,1.96,1.23))
	_plants("leaf_ivy_b", ivy_b, Color(1.83,2.03,1.22))
	_plants("leaf_fern_b",ledges,Color(1.48,1.72,1.06))
	# Moss cushions along wall feet, ledges and wall tops; grass in the joints near the edges.
	var moss: Array = []
	for i in 22:
		var at := Vector3(rng.randf_range(1.0, 31.0), 0.03, rng.randf_range(4.0, 31.0))
		match i % 4:
			0: at.x = rng.randf_range(0.6, 1.4)
			1: at.x = rng.randf_range(30.6, 31.4)
			2: at.z = rng.randf_range(30.6, 31.4)
			_:
				at.z = rng.randf_range(4.0, 4.6)
		moss.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(rng.randf_range(0.8, 1.6), 1.0, rng.randf_range(0.8, 1.6))), at))
	# Weeds and moss in the broken tops of the ruins.
	var top_moss: Array = []
	var top_grass: Array = []
	var top_fern: Array = []
	for i in range(0, _tops.size(), 3):
		var t: Vector3 = _tops[i]
		top_moss.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(rng.randf_range(0.8, 1.8), 2.2, rng.randf_range(0.7, 1.0))), t))
		if i % 2 == 0:
			top_grass.append(_xf(t, rng.randf() * TAU, rng.randf_range(0.35, 0.6)))
	# Small ferns at the feet of the gate walls, clear of the way through.
	for p in [Vector3(9.0, 0, 26.35), Vector3(10.6, 0, 26.4), Vector3(12.1, 0, 26.35), Vector3(9.6, 0, 27.7), Vector3(11.3, 0, 27.75), Vector3(22.6, 0, 25.8), Vector3(20.2, 0, 27.1)]:
		top_fern.append(_xf(p, rng.randf() * TAU, rng.randf_range(0.4, 0.55)))
	moss.append_array(top_moss)
	_plants("leaf_moss", moss,Color(1.42,1.91,1.1))
	_plants("leaf_fern_b", top_fern)
	var tufts: Array = []
	for i in 78:
		var at := Vector3(rng.randf_range(1.0, 31.0), 0.02, rng.randf_range(4.5, 31.0))
		if i % 2 == 0:
			at.x = rng.randf_range(0.8, 2.2) if i % 4 == 0 else rng.randf_range(29.8, 31.2)
		elif absf(at.x - 16.0) < 7.5 and at.z < 26.0:
			at.x = rng.randf_range(7.0, 8.4) if i % 3 else rng.randf_range(23.6, 25.0)
		tufts.append(_xf(at, rng.randf() * TAU, rng.randf_range(0.6, 1.3)))
	tufts.append_array(top_grass)
	_plants("leaf_grass", tufts)
	var ferns: Array = []
	for p in [Vector3(1.2, 0, 6.1), Vector3(30.6, 0, 5.7), Vector3(1.5, 0, 29.0), Vector3(30.4, 0, 30.0), Vector3(5.4, 0, 5.9), Vector3(23.0, 0, 30.6), Vector3(1.4, 0, 9.0),
			Vector3(1.2, 0, 21.5), Vector3(30.8, 0, 21.0), Vector3(30.9, 0, 26.0), Vector3(5.8, 0, 4.4), Vector3(28.2, 0, 5.7), Vector3(12.6, 0, 4.9), Vector3(19.4, 0, 5.0)]:
		ferns.append(_xf(p, rng.randf() * TAU, rng.randf_range(0.9, 1.4)))
	_plants("leaf_fern_a", ferns, Color.WHITE, true)
	var small: Array = []
	for i in 12:
		small.append(_xf(Vector3(rng.randf_range(0.8, 31.2), 0.0, rng.randf_range(4.5, 31.2)) * Vector3(1, 0, 1) + Vector3(0, 0.02, 0), rng.randf() * TAU, rng.randf_range(0.7, 1.2)))
		var s: Transform3D = small[small.size() - 1]
		if absf(s.origin.x - 16.0) < 8.5:
			s.origin.x = 1.2 if i % 2 else 30.8
			small[small.size() - 1] = s
	_plants("leaf_fern_b", small)
	_plants("leaf_bush", [_xf(Vector3(1.1, 0, 6.8), 0.3, 1.0), _xf(Vector3(31.0, 0, 6.2), 2.0, 1.0), _xf(Vector3(2.0, 0, 31.0), 1.0, 1.0), _xf(Vector3(30.0, 0, 31.0), 4.0, 1.2)], Color.WHITE, true)
	for p in [Vector3(4.6, 0, 30.6), Vector3(27.0, 0, 31.0)]:
		_scan("fern_02", p, rng.randf() * 360.0, 0.9)
	# Fallen stone and mossy rock, so no edge is a clean line.
	for i in 40:
		var at := Vector3(rng.randf_range(0.8, 31.2), 0.0, rng.randf_range(5.0, 31.2))
		if i % 3 == 0:
			at.x = rng.randf_range(0.7, 1.8)
		elif i % 3 == 1:
			at.x = rng.randf_range(30.2, 31.3)
		elif absf(at.x - 16.0) < 7.0:
			at.x = 9.0 if i % 2 else 23.0
		if true:
			var name := "ruin_block_%d" % (rng.randi() % 6)
			var b := Basis.from_euler(Vector3(rng.randf_range(-0.25, 0.25), rng.randf() * TAU, rng.randf_range(-0.25, 0.25))).scaled(Vector3.ONE * rng.randf_range(0.6, 1.2))
			stonework.put(self, "ruins", name, Transform3D(b, at), RUIN_TINT)
	for p in [Vector3(1.0, 0, 7.4), Vector3(30.9, 0, 7.0)]:
		_scan("rock_moss_set_02", p, rng.randf() * 360.0, 0.7)
	_scan("root_cluster_01", Vector3(2.0, 0, 30.0), 40.0, 0.8)
	_scan("rock_moss_set_01", Vector3(28.5, 0, 30.5), 0.0, 0.55)
	_collide(Vector3(3.0, 0.8, 2.0), Vector3(28.8, 0.4, 30.4))

func _braziers() -> void:
	for p in [Vector3(12.0, 0, 5.6), Vector3(20.0, 0, 5.6), Vector3(9.8, 0, 25.0), Vector3(22.2, 0, 25.2)]:
		_piece("ped_brazier", p, float(rng.randi() % 4) * 90.0)
		_collide(Vector3(0.7, 1.0, 0.7), p + Vector3(0, 0.5, 0))
		_scan("stone_fire_pit", p + Vector3(0, 1.08, 0), 0.0, 0.6)
		_flame(p + Vector3(0, 1.12, 0))
		_spray(p + Vector3(0, 1.4, 0), Vector3(0.15, 0.05, 0.15), 10, 0.008, Color(1.0, 0.7, 0.25, 1.0), 2.4, 1.1, 0.4)
		_lamp(p + Vector3(0, 1.7, 0), EMBER, 2.2, 7.5, true)

func _dropship() -> void:
	var ship := Node3D.new()
	ship.position = Vector3(22.0, 19.5, 7.0)
	ship.rotation.y = deg_to_rad(-30.0)
	add_child(ship)
	stonework.put(ship, "dropship", "hull_ship", Transform3D.IDENTITY, Color(1, 1, 1), false)
	stonework.put(ship, "dropship", "glow_engine", Transform3D.IDENTITY, Color(1.0, 0.4, 0.15), false)
	stonework.put(ship, "dropship", "red_ship", Transform3D.IDENTITY, Color(1.0, 0.18, 0.12), false)
	var bob := ship.create_tween().set_loops()
	bob.tween_property(ship, "position", Vector3(20.8, 20.0, 7.6), 4.0).set_trans(Tween.TRANS_SINE)
	bob.tween_property(ship, "position", Vector3(22.0, 19.5, 7.0), 4.0).set_trans(Tween.TRANS_SINE)
	var beam := SpotLight3D.new()
	beam.light_color = Color(0.75, 0.88, 1.0)
	beam.light_energy = 6.0
	beam.spot_range = 22.0
	beam.spot_angle = 17.0
	beam.rotation_degrees = Vector3(-80, 0, 0)
	ship.add_child(beam)

func _weather() -> void:
	var p := CPUParticles3D.new()
	p.amount = 3150
	p.lifetime = 0.8
	p.preprocess = 1.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(17, 0.2, 17)
	p.direction = Vector3(0.08, -1, 0)
	p.spread = 1.5
	p.initial_velocity_min = 13.0
	p.initial_velocity_max = 16.0
	var drop := BoxMesh.new()
	drop.size = Vector3(0.008, 0.49, 0.008)
	var m := ShaderMaterial.new()
	m.shader = Style.shader(RAIN)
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
