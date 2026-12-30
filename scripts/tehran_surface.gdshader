// Tehran Rooftops: shared surface for walls, roofs, floors and props.
// UVs are in metres (made by scripts/tehran.gd), `scale` sets texture repeats per metre.
// Breaks up tiling with a second, rotated sample and adds weathering in world space:
// rising damp and dust at the foot of walls, rain streaks below ledges, sun-bleached tops.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float scale = 1.0;
uniform float normal_depth = 1.0;
uniform float rough_mul = 1.0;
uniform float rough_add = 0.0;
uniform float metal = 0.0;
uniform float grime = 0.5;       // overall weathering
uniform float streaks = 0.5;     // vertical rain streaks on walls
uniform float damp = 0.5;        // darkening near the ground / roof line
uniform float antitile = 1.0;    // 0: plain tiling (bricks keep exact courses)
uniform float variation = 0.15;  // large blotchy colour variation
uniform float base_y = 0.0;      // world height of the foot of this surface
uniform vec3 grime_col : source_color = vec3(0.30, 0.26, 0.22);
uniform bool box_uv = true;      // map by the dominant axis of the (object space) normal, in metres
uniform vec2 uv_shift = vec2(0.0);
uniform float desat = 0.0;       // pull saturated photo textures toward grey

uniform bool room_finish = false;
uniform bool screen_inlay = false;

varying vec3 wpos;
varying vec3 wnrm;
varying float foot_y;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float t = 0.0; float a = 0.5;
	for (int i = 0; i < 4; i++) { t += a * noise(p); p = p * 2.03 + 17.1; a *= 0.5; }
	return t;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	foot_y = UV2.x + base_y;
	if (box_uv) {
		vec3 an = abs(NORMAL);
		if (an.y > an.x && an.y > an.z) {
			UV = VERTEX.xz;
			TANGENT = vec3(1.0, 0.0, 0.0);
			BINORMAL = vec3(0.0, 0.0, -1.0);
		} else if (an.x > an.z) {
			float s = sign(NORMAL.x);
			UV = vec2(-VERTEX.z * s, -VERTEX.y);
			TANGENT = vec3(0.0, 0.0, -s);
			BINORMAL = vec3(0.0, 1.0, 0.0);
		} else {
			float s = sign(NORMAL.z);
			UV = vec2(VERTEX.x * s, -VERTEX.y);
			TANGENT = vec3(s, 0.0, 0.0);
			BINORMAL = vec3(0.0, 1.0, 0.0);
		}
		UV += uv_shift;
	}
}

void fragment() {
	vec2 uv = UV * scale;
	vec3 col = texture(albedo_tex, uv).rgb;
	vec3 nm = texture(normal_tex, uv).rgb;
	float rough = texture(rough_tex, uv).r;
	// Second sample, rotated and shifted, blended in patches so no repeat reads across a wall.
	if (antitile > 0.0) {
		vec2 uv2 = mat2(vec2(0.82, -0.57), vec2(0.57, 0.82)) * uv * 0.71 + vec2(0.37, 0.61);
		float m = smoothstep(0.42, 0.62, fbm(uv * 0.23 + wpos.xz * 0.05)) * antitile;
		col = mix(col, texture(albedo_tex, uv2).rgb, m);
		nm = mix(nm, texture(normal_tex, uv2).rgb, m);
		rough = mix(rough, texture(rough_tex, uv2).r, m);
	}
	col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))), desat);
	col *= tint * COLOR.rgb;
	vec2 big = vec2(wpos.x + wpos.z * 0.7, wpos.y * 0.6 + wpos.z * 0.3 - wpos.x * 0.2);
	col *= 1.0 + (fbm(big * 0.35) - 0.5) * variation * 2.0;
	float vertical = 1.0 - abs(wnrm.y);
	// Rain streaks: long thin stains running down walls, strongest high up under ledges.
	float along = abs(wnrm.x) > abs(wnrm.z) ? wpos.z : wpos.x;
	float s = noise(vec2(along * 3.1, wpos.y * 0.12)) * noise(vec2(along * 11.0, wpos.y * 0.4 + 3.0));
	s = smoothstep(0.25, 0.65, s) * streaks * vertical;
	// Damp and dust at the foot.
	float h = wpos.y - foot_y;
	float foot = (1.0 - smoothstep(0.0, 0.9 + fbm(vec2(along * 0.8, 1.0)) * 0.8, h)) * damp * vertical;
	// Blotches of grime everywhere, more on flat surfaces (dust, tar spots).
	float blot = smoothstep(0.45, 0.8, fbm(wpos.xz * 0.6 + wpos.y * 0.3)) * grime * (0.4 + 0.6 * (1.0 - vertical));
	float dirt = clamp(s * 0.55 + foot * 0.6 + blot * 0.5, 0.0, 0.85) * grime * 1.6;
	col = mix(col, col * grime_col * 1.6, clamp(dirt, 0.0, 1.0));
	if (room_finish) {
		// Keep lamp highlights, subdue sky fill and shade the plaster near each slab.
		float y = mod(wpos.y, 3.2);
		AO = 0.76 - vertical * 0.32 * (1.0 - smoothstep(0.0, 0.65, min(y, 2.98 - y)));
	}
	if (screen_inlay) {
		// Four bays of painted plaster. Local metre UVs stay continuous after a breach.
		vec2 bay = mod(UV + vec2(1.7, 0.0), vec2(0.85, 1.0)) - vec2(0.425, 0.5);
		vec2 edge = vec2(0.425, 0.5) - abs(bay);
		float d = min(edge.x, edge.y);
		float aa = clamp(fwidth(d), 0.001, 0.012);
		vec3 frame = vec3(0.41, 0.19, 0.085) * (0.45 + 0.55 * smoothstep(0.0, 0.009, d));
		frame += vec3(0.95, 0.64, 0.27) * (1.0 - smoothstep(0.004, 0.004 + aa, abs(d - 0.04)));
		vec2 q = abs(fract(bay / vec2(0.24, 0.22) + 0.5) - 0.5);
		float star = min(max(q.x, q.y), (q.x + q.y) * 0.7071);
		float ink = 1.0 - smoothstep(0.022, 0.022 + max(0.001, fwidth(star)), abs(star - 0.32));
		vec3 paint = mix(vec3(0.105, 0.38, 0.39), vec3(1.45, 1.08, 0.58), ink);
		col *= mix(frame, paint, smoothstep(0.057, 0.061 + aa, d));
		col *= 0.6 + 0.4 * smoothstep(0.0, 0.025, abs(d - 0.058));
	}
	ALBEDO = col;
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = normal_depth;
	ROUGHNESS = clamp(rough * rough_mul + rough_add + foot * 0.1, 0.04, 1.0);
	METALLIC = metal;
}
