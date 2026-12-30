// Tehran Rooftops sky: a real golden-hour sky (Poly Haven qwantani_sunset_puresky, CC0) turned so
// its glow sits behind the sun light, a soft sun disc, and dusty haze thickening toward the horizon.
shader_type sky;

uniform sampler2D pano : filter_linear, repeat_enable;
uniform float turn = 0.0;          // added to the panorama's horizontal coordinate
uniform float exposure = 0.25;
uniform vec3 haze : source_color = vec3(0.86, 0.68, 0.50);
uniform float haze_amount = 0.75;
uniform float lift = 0.035;        // raises the panorama so its sun sits nearer the light

vec3 pano_at(vec3 d) {
	float u = atan(d.x, -d.z) / 6.2831853 + 0.5 + turn;
	float e = asin(clamp(d.y, -1.0, 1.0)) - lift;
	float v = 0.5 - e / 3.1415927;
	return texture(pano, vec2(u, clamp(v, 0.002, 0.498))).rgb;
}

void sky() {
	vec3 d = EYEDIR;
	vec3 c = pano_at(d) * exposure;
	// The panorama's own hot spot is clipped; the sun disc below replaces it.
	c = min(c, vec3(6.0));
	vec3 sun = LIGHT0_DIRECTION;
	float cs = dot(d, sun);
	float elev = d.y;
	// Dust haze: strongest at the horizon and toward the sun.
	float band = exp(-max(elev, 0.0) * 9.0);
	float toward = pow(max(cs, 0.0), 6.0);
	vec3 hz = haze * (0.85 + 1.6 * toward) * (1.0 + 0.4 * pow(max(cs, 0.0), 40.0));
	c = mix(c, hz, clamp(band * haze_amount + toward * 0.25 * band, 0.0, 1.0));
	// Below the horizon: the same haze, darkening a little (never seen past the mountains anyway).
	if (elev < 0.0) {
		c = mix(hz, hz * 0.55, clamp(-elev * 6.0, 0.0, 1.0));
	}
	// Sun disc and glow.
	float disc = smoothstep(0.99985, 0.99993, cs);
	c += vec3(1.0, 0.72, 0.42) * disc * 40.0;
	c += vec3(1.0, 0.6, 0.3) * pow(max(cs, 0.0), 300.0) * 3.0;
	COLOR = c;
}
