shader_type spatial;
// The stone grain is box projected in the generator. Vary joint spacing in metres,
// not UV space, so the bed lines carry through the corners of the building.
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, repeat_enable, filter_linear_mipmap;
uniform vec4 tint : source_color;
varying vec3 world;
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
float rand1(float n) { return fract(sin(n * 174.57) * 312.21); }
void fragment() {
	vec3 stone = texture(grain, UV * 1.23).rgb;
	vec2 bump = texture(relief, UV * 1.23).rg - 0.5;
	vec2 p = vec2(world.x + world.z, world.y) + 0.027 * bump;
	p.y += sin(p.y * 1.77) * 0.155;
	float bed = floor(p.y);
	float span = 1.62 + rand1(bed) * 1.24;
	p.x += 5.8 * rand1(bed + 17.0) + sin(p.x * 1.35 + bed) * 0.24;
	vec2 block = vec2(span, 1.0);
	vec2 edge = mod(p + block * 0.5, block) - block * 0.5;
	vec2 bevel = smoothstep(vec2(0.055), vec2(0.0), abs(edge));
	float joint = max(bevel.x, bevel.y);
	float v = rand1(bed * 11.0 + floor(p.x / span));
	ALBEDO = stone * tint.rgb * COLOR.rgb * (0.78 + 0.28 * v) * (1.0 - joint * 0.59);
	NORMAL_MAP = vec3(0.5 + bump * 0.73 - sign(edge) * bevel * vec2(0.24,-0.24), 1.0);
	ROUGHNESS = 0.71;
}
