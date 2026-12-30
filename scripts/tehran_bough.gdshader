// Curved, alpha-tested clusters attached at the actual branching points.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
uniform sampler2D leaves : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
void vertex(){
	vec3 p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	VERTEX.x+=.035*(.86-UV.y)*sin(p.z*1.51+p.x*.33+TIME*1.8);
}
void fragment(){
	vec4 tex=texture(leaves,UV);
	ALPHA=tex.a;
	ALPHA_SCISSOR_THRESHOLD=.38;
	NORMAL=normalize(mix(NORMAL,(VIEW_MATRIX*vec4(0.,1.,0.,0.)).xyz,.39));
	ALBEDO=tex.rgb*COLOR.rgb*vec3(.98,.82,.57);
	BACKLIGHT=ALBEDO*.62;
	ROUGHNESS=.84;
}
