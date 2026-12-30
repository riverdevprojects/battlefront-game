// Patinated stone, wood, clay and enamel in one batch. Vertex alpha stores gloss,
// per-instance RGB controls the paint batch. Coordinates in metres.
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pit : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec2 tex;
varying float ao;
void vertex(){
	vec3 a=abs(NORMAL);
	tex=a.y>max(a.x,a.z)?VERTEX.xz:(a.x>a.z?VERTEX.zy:VERTEX.xy);
	tex+=MODEL_MATRIX[3].xz;
	ao=mix(.57,1.,smoothstep(0.,.65,VERTEX.y));
}
void fragment(){
	float f=texture(grain,tex*.67).r;
	float m=texture(grain,tex*vec2(2.,.21)).r;
	float wear=smoothstep(.48,.72,(f+m)*.5);
	ALBEDO=COLOR.rgb*ao*(.4+1.25*wear)*vec3(1.,.97,.94);
	ROUGHNESS=clamp(.98-COLOR.a*.72+.22*(.5-wear),.43,.96);
	METALLIC=COLOR.a*.31;
	NORMAL_MAP=texture(pit,tex*.67).rgb;
	NORMAL_MAP_DEPTH=.51-.24*COLOR.a;
	if (!FRONT_FACING) NORMAL_MAP_DEPTH=0.;
}
