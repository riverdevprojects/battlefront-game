// The lip of the basin hides a shallow mosaic. The separate jet arcs hit
// the surface on a common radius. No emission, even in deep shade.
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
	vec2 a=texture(ripples,p*.26+vec2(.018,-.024)*TIME).xy-.5;
	vec2 b=texture(ripples,p.yx*.61+.03*TIME).xy-.5;
	float r=length(UV);
	float w=(r-.66)*32.-TIME*5.;
	vec2 swell=UV/(r+.001)*sin(w+.3*sin(3.*p.y))*exp(-abs(r-.66)*1.67);
	vec2 n=(a+b)*.69+swell*.102;
	vec3 t=texture(tile,p*.52+n*.08).rgb;
	float caustic=pow(max(.0,sin(w*.47+sin(13.*p.x)+n.y*11.)),8.);
	ALBEDO=vec3(.006,.137,.198)*(.69+.41*t.g+.19*caustic);
	NORMAL_MAP=vec3(.5+n,1.);
	SPECULAR=.34;
	ROUGHNESS=.18;
}
