// Tehran Rooftops: far scenery (Alborz range, Milad Tower). Lit normally, but with its own aerial
// haze instead of the scene fog, so the mountains still show kilometres away.
// kind 0: mountains (rock, scree, snow on high gentle slopes); 1: concrete (tower); 2: glass; 3: lamp
shader_type spatial;
render_mode fog_disabled, diffuse_burley;

uniform int kind = 0;
uniform vec3 haze : source_color = vec3(0.80, 0.64, 0.50);
uniform float haze_density = 0.00045;
uniform float haze_max = 0.86;
uniform float snow_line = 260.0;
uniform vec3 rock : source_color = vec3(0.42, 0.36, 0.31);
uniform vec3 albedo : source_color = vec3(0.6, 0.6, 0.6);
uniform sampler2D grain : source_color, filter_linear_mipmap, repeat_enable;

varying vec3 wpos;
varying vec3 wnrm;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float t = 0.0; float a = 0.5;
	for (int i = 0; i < 5; i++) { t += a * noise(p); p = p * 2.07 + 13.3; a *= 0.5; }
	return t;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 c;
	float rough = 0.9;
	float metal = 0.0;
	vec3 glow = vec3(0.0);
	if (kind == 0) {
		float n = fbm(wpos.xz * 0.004);
		float fine = fbm(wpos.xz * 0.03 + wpos.y * 0.02);
		c = rock * (0.75 + 0.5 * n) * (0.85 + 0.3 * fine);
		// Dry, dusty foothills, darker gullies.
		c = mix(c, vec3(0.55, 0.45, 0.34), smoothstep(120.0, 20.0, wpos.y) * 0.6);
		float flatness = smoothstep(0.55, 0.85, wnrm.y);
		float line = snow_line + (n - 0.5) * 140.0 + (fine - 0.5) * 50.0;
		float snow = smoothstep(line, line + 40.0, wpos.y) * smoothstep(0.35, 0.7, wnrm.y + (fine - 0.5) * 0.5);
		snow = max(snow, smoothstep(line + 60.0, line + 130.0, wpos.y) * 0.85 * smoothstep(0.15, 0.4, wnrm.y));
		c = mix(c, vec3(0.92, 0.93, 0.97), clamp(snow, 0.0, 1.0));
		c *= 0.85 + 0.15 * flatness;
	} else if (kind == 1) {
		float g = texture(grain, wpos.xy * 0.02).r;
		c = albedo * (0.8 + 0.4 * g);
		rough = 0.8;
	} else if (kind == 2) {
		c = albedo;
		rough = 0.15;
		metal = 0.6;
		// Faint lit floors in the pod.
		float band = step(0.5, fract(wpos.y * 0.25));
		glow = vec3(1.0, 0.78, 0.5) * band * 0.25;
	} else {
		c = albedo;
		glow = albedo * 6.0;
	}
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float f = clamp(1.0 - exp(-dist * haze_density), 0.0, haze_max);
	// Thinner haze higher up: peaks stand out of the dust layer.
	f *= mix(1.0, 0.72, smoothstep(80.0, 520.0, wpos.y));
	ALBEDO = c * (1.0 - f);
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = haze * f * 0.9 + glow * (1.0 - f);
}
