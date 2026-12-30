shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
uniform float seed;
uniform float arc;
uniform float length_m;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void vertex() {
	// Travel out from the lip. Break into fluted ropes and fan at the impact.
	float t = UV.y;
	float ridge = sin(UV.x * 27.0 + seed);
	VERTEX.z += arc * sqrt(t) + (.057 + .077*t) * ridge;
	VERTEX.x *= .72 + .6*t*t + .08*sin(8.0*t + seed);
	VERTEX.x += .15 * t * sin(seed + t*4.3);
	VERTEX.y += .21 * ridge * (1.0-t);
}
void fragment() {
	float time = TIME*(2.65 + .23*sin(seed));
	float y = sqrt(.03+UV.y)*length_m;
	vec2 p = vec2(UV.x*6.0 + seed, y - time);
	float cloud = noise(p*vec2(1.3,2.2));
	float fleck = noise(p*vec2(8.3,5.7));
	p.x += (cloud-.5)*(.24+.62*UV.y) + .088*fleck;
	float ropes = noise(p*vec2(1.72,.48));
	float hair = noise(p*vec2(9.5,1.2));
	float shards = noise(p*vec2(18.7,16.8));
	float water = smoothstep(.33,.79,ropes*.46+hair*.19+cloud*.17+fleck*.10+shards*.14);
	float edge = 1.0 - smoothstep(.10,.49,abs(UV.x-.5)+.19*(cloud-.5)+.09*(fleck-.5));
	float fade = smoothstep(.01,.12,UV.y+.09*(cloud-.5)) * (1.0-smoothstep(.82,1.0,UV.y));
	ALBEDO = mix(vec3(.046,.098,.17),vec3(.36,.49,.72),water*.79);
	// Lose the surface at grazing angles rather than piling up a dozen
	// overlapping white layers between the camera and the impact.
	float grazing = smoothstep(.02,.79,abs(dot(NORMAL,VIEW)));
	float opacity = mix(.14,.89,grazing) * smoothstep(.3,4.0,-VERTEX.z);
	ALPHA = edge * fade * (.022 + .51*water) * opacity;
}
