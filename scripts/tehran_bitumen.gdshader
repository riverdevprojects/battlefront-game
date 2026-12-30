// Tar-paper patches and overlapping silver bituminous membrane (isogam).
shader_type spatial;
uniform sampler2D albedo_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rough_tex : repeat_enable, filter_linear_mipmap;
varying vec2 p;
void vertex(){
	p=VERTEX.xz;
	TANGENT=vec3(1.,0.,0.);
	BINORMAL=vec3(0.,0.,1.);
}
float hash(vec2 v){return fract(sin(dot(v,vec2(56.5,91.3)))*1983.3);}
void fragment(){
	vec2 uv=p*.51;
	vec2 q=p*vec2(.92,.28);
	q.y+=floor(q.x)*.29;
	float panel=hash(floor(q));
	vec3 grit=texture(albedo_tex,p*.21).rgb;
	vec2 f=fract(q+grit.r*.015);
	vec2 d=min(f,1.-f)*vec2(1.09,3.57);
	float e=min(d.x,d.y);
	vec2 tile=uv+panel*.71;
	vec3 c=texture(albedo_tex,tile).rgb;
	float film=smoothstep(.06,.29,grit.r+c.r*.32);
	float seam=1.-smoothstep(.009,.022,e);
	float rim=1.-smoothstep(.0,.007,abs(e-.025));
	ALBEDO=mix(c*.92,grit*.71,.38)*vec3(.92,.85,.76)*(.8+.42*panel)*(.58+film*.67)*(1.-.55*seam+.31*rim);
	NORMAL_MAP=texture(normal_tex,tile).rgb;
	NORMAL_MAP_DEPTH=1.36;
	ROUGHNESS=clamp(texture(rough_tex,tile).r*.89-.14*seam+.12*film,.34,.96);
	METALLIC=.18;
}
