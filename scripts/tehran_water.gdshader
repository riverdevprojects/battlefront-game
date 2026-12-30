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
	// Fold into ten sectors so each stream strikes its own patch of broken water.
	float sector=TAU/10.;
	float angle=round(atan(UV.y,UV.x+.0001)/sector)*sector;
	vec2 hit=UV-.65*vec2(cos(angle),sin(angle));
	float d=length(hit);
	float splash=1.-smoothstep(.0,.19,d);
	float rings=sin(d*94.-TIME*8.+sin(angle+TIME));
	vec2 jet=hit/(d+.003)*rings*splash;

	// Cross-ripples break up the reflected sky and refract the submerged tiles.
	vec2 wave=sin(vec2(19.*p.x+7.*p.y,13.*p.y-8.*p.x)+TIME*vec2(2.1,-1.7));
	float r=length(UV);
	float crest=sin(r*31.-TIME*4.5+wave.x+.6*wave.y);
	vec2 n=(a+b)*.65+wave*.028+jet*.16+UV/(r+.001)*crest*.046;
	vec3 t=texture(tile,p*.52+n*.19).rgb;
	float caustic=pow(max(0.,.5*(wave.x+wave.y)+.19*crest),5.);
	vec3 basin=vec3(.008,.21,.29)*(.62+1.25*t.g)+vec3(.07,.32,.29)*caustic;
	ALBEDO=mix(basin,vec3(.65,.89,.88),splash*splash*(.55+.4*rings));
	NORMAL_MAP=vec3(.5+n,1.);
	SPECULAR=.31;
	ROUGHNESS=.12+.16*splash;
}
