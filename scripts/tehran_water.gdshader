// Shallow tiled howz; ripples refract the grout grid. No emissive component.
shader_type spatial;
uniform sampler2D ripples : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D tile : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec2 p;
void vertex() {
	p=VERTEX.xz;
	TANGENT=vec3(1.,0.,0.);
	BINORMAL=vec3(0.,0.,1.);
}
void fragment(){
	vec2 a=texture(ripples,p*.94+vec2(.018,-.024)*TIME).xy-.5;
	vec2 b=texture(ripples,p.yx*1.72+.03*TIME).xy-.5;
	vec2 n=(a+b)*.53+vec2(sin(p.y*25.+TIME*2.),cos(p.x*32.+TIME))*.038;
	vec3 t=texture(tile,p*1.4+n*.12).rgb;
	vec2 seams=abs(fract(p*6.+n*.74)-.5);
	float grout=smoothstep(.432,.494,max(seams.x,seams.y));
	ALBEDO=mix(vec3(.003,.108,.193)*(.55+t.r),vec3(.055,.14,.13),grout)*(.81+dot(n,n)*12.);
	NORMAL_MAP=vec3(.5+n,1.);
	SPECULAR=.24;
	ROUGHNESS=.17;
}
