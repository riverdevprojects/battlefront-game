// A shallow tiled howz. Animated capillary ripples scattered by a central nozzle.
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D ripples : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D tile : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 p;
void vertex() {p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;}
void fragment(){
	vec2 a=texture(ripples,p.xz*.44+vec2(.015,-.024)*TIME).xy-.5;
	vec2 b=texture(ripples,p.zx*.94+.032*TIME).xy-.5;
	vec2 n=(a+b)*.75;
	vec3 t=texture(tile,p.xz*1.4+n*.092).rgb;
	vec2 seams=abs(fract(p.xz*7.+n*.43)-.5);
	float grout=smoothstep(.438,.493,max(seams.x,seams.y));
	ALBEDO=mix(vec3(.004,.28,.64)*(.56+t.r),vec3(.11,.34,.36),grout)*(.87+dot(n,n)*8.);
	NORMAL_MAP=vec3(.5+n,1.);
	ROUGHNESS=.24;
	METALLIC=.12;
	EMISSION=vec3(.0,.078,.145)*(.65+t.r+n.x);
}
