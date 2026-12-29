extends RefCounted
## The game's painted look: clean panelled surfaces, bold trim, neon and holograms.

const SURFACE := """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec3 base : source_color;
uniform vec3 lower : source_color;
uniform vec3 accent : source_color;
uniform vec3 core : source_color = vec3(0.16, 0.12, 0.14);
uniform vec3 face = vec3(0.0, 0.0, 1.0);
uniform float panel = 1.6;
uniform float wain = 1.0;
uniform float glow = 0.0;
uniform float gloss = 0.62;
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	float u = abs(wnrm.x) > 0.5 ? wpos.z : wpos.x;
	float y = wpos.y;
	vec3 c = y < wain ? lower : base;
	// Soft top-to-bottom shading, like a painted texture.
	c *= mix(0.82, 1.08, smoothstep(0.0, 1.6, y < wain ? y + 0.6 : y - wain + 0.3));
	float x = fract(u / panel) * panel;
	float seam = 1.0 - step(0.022, x);
	float lip = step(0.022, x) * (1.0 - step(0.05, x));
	c = mix(c, c * 0.45, seam);
	c = mix(c, c * 1.3, lip);
	float stripe = step(wain - 0.05, y) * (1.0 - step(wain + 0.035, y));
	c = mix(c, accent, stripe);
	if (y < 0.14 || y > 2.86) c = lower * 0.35;
	float e = stripe * glow;
	// Faces exposed by a hole show the wall's dark core.
	if (abs(dot(wnrm, face)) < 0.5) { c = core; e = 0.0; }
	ALBEDO = c;
	ROUGHNESS = gloss;
	EMISSION = accent * e;
	RIM = 0.15;
}
"""

const FLOOR := """
shader_type spatial;
uniform vec3 a : source_color;
uniform vec3 b : source_color;
uniform float tile = 1.0;
uniform float gloss = 0.35;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wpos.xz / tile;
	vec2 cell = floor(p);
	vec2 f = fract(p);
	float edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y)) * tile;
	float shade = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
	vec3 c = mix(a, b, mod(cell.x + cell.y, 2.0)) * (0.92 + shade * 0.14);
	c = edge < 0.015 ? c * 0.45 : (edge < 0.04 ? c * 1.25 : c);
	ALBEDO = c;
	ROUGHNESS = gloss;
	METALLIC = 0.15;
}
"""

const HOLO := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform vec3 tint : source_color;
uniform float power = 1.0;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float lines = 0.55 + 0.45 * step(0.5, fract(wpos.y * 28.0 - TIME * 1.6));
	float flicker = 0.92 + 0.08 * sin(TIME * 23.0) * sin(TIME * 7.0);
	ALBEDO = tint * lines * flicker * power;
	ALPHA = 0.55;
}
"""

const SKY := """
shader_type sky;
void sky() {
	vec3 d = EYEDIR;
	vec3 c = mix(vec3(0.33, 0.14, 0.40), vec3(0.015, 0.03, 0.11), smoothstep(0.0, 0.55, d.y));
	vec3 cell = floor(d * 220.0);
	float star = step(0.9975, fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453));
	c += star * smoothstep(0.15, 0.5, d.y);
	float m1 = distance(d, normalize(vec3(-0.45, 0.42, 0.75)));
	float m2 = distance(d, normalize(vec3(-0.2, 0.55, 0.78)));
	c = mix(c, vec3(0.95, 0.78, 0.62), smoothstep(0.092, 0.086, m1));
	c = mix(c, vec3(0.55, 0.7, 0.95), smoothstep(0.038, 0.034, m2));
	c += vec3(0.35, 0.18, 0.2) * smoothstep(0.3, 0.09, m1) * 0.4;
	COLOR = c;
}
"""

static var _shaders := {}
static var _cache := {}

static func shader(code: String) -> Shader:
	if not _shaders.has(code):
		var s := Shader.new()
		s.code = code
		_shaders[code] = s
	return _shaders[code]

static func _make(code: String, params: Dictionary) -> ShaderMaterial:
	var key := str(code.hash(), params)
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	m.shader = shader(code)
	for p in params:
		m.set_shader_parameter(p, params[p])
	_cache[key] = m
	return m

## style: "hull" (outer walls), "bar" (cream and red) or "lab" (teal corridor).
static func wall(style: String, face: Vector3) -> ShaderMaterial:
	var looks := {
		"hull": {"base": Color(0.30, 0.36, 0.55), "lower": Color(0.14, 0.17, 0.30), "accent": Color(1.0, 0.52, 0.12), "panel": 1.6, "wain": 0.9, "glow": 0.5},
		"bar": {"base": Color(0.93, 0.84, 0.68), "lower": Color(0.70, 0.16, 0.14), "accent": Color(1.0, 0.76, 0.25), "panel": 1.2, "wain": 1.0, "glow": 0.25},
		"lab": {"base": Color(0.20, 0.62, 0.64), "lower": Color(0.07, 0.24, 0.30), "accent": Color(0.3, 0.95, 1.0), "panel": 1.0, "wain": 1.1, "glow": 1.6},
	}
	var p: Dictionary = looks[style].duplicate()
	p["face"] = face
	return _make(SURFACE, p)

static func floor_tiles(a: Color, b: Color, tile: float, gloss := 0.35) -> ShaderMaterial:
	return _make(FLOOR, {"a": a, "b": b, "tile": tile, "gloss": gloss})

static func holo(tint: Color, power := 1.0) -> ShaderMaterial:
	return _make(HOLO, {"tint": tint, "power": power})
