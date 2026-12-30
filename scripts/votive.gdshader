shader_type spatial;
// Coarse porous stone, darker on sheltered undersides, with lichen washed into the streaks.
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap;
uniform bool mask = false;
varying vec3 world;
varying vec3 facing;
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	facing = MODEL_NORMAL_MATRIX * NORMAL;
}
void fragment() {
	vec2 uv = vec2(world.x+.42*world.z,world.y-.36*world.z);
	vec3 rock = texture(grain,uv*.78).rgb;
	float age = texture(grain,uv*vec2(.8,.18)).g + rock.r*.4;
	float moss = smoothstep(.32,.64,age+.22*facing.y);
	vec3 stone = mix(vec3(.55,.47,.36),vec3(.133,.169,.068),moss*.86);
	ALBEDO = stone * (.23 + rock*.54) * (mask ? COLOR.rgb : vec3(.62));
	ROUGHNESS = .96;
	SPECULAR = .12;
}
