// Recessed ribbon windows, vertical service bays and slab edges on the deep city.
shader_type spatial;
uniform sampler2D brick : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D plaster : source_color, repeat_enable, filter_linear_mipmap;
varying vec3 pos;
varying vec3 n;
float hash(vec2 v){return fract(sin(dot(v,vec2(6.213,73.33)))*4194.83);}
void vertex(){
	pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	n=NORMAL;
}
void fragment(){
	vec2 p=vec2(abs(n.x)>.5?pos.z:pos.x,pos.y);
	vec2 block=p/vec2(2.75,3.15);
	float h=hash(floor(block));
	vec2 pane=abs(fract(block)-.5);
	vec3 wall=mix(texture(brick,p*vec2(.55,-.55)).rgb,texture(plaster,p*.35).rgb,.35)*COLOR.rgb;
	vec3 c=wall*(.73+.27*smoothstep(0.,.3,fract(block.y)));
	if(abs(n.y)<.1 && COLOR.a>.5){
		if (hash(vec2(floor(block.x),COLOR.r))>.19 && pane.y<.27 && pane.x<.32){
			c=wall*.39;
			if(pane.x<.29 && pane.y<.24 && pane.x>.012 && abs(pane.y-.14)>.009){
				c=mix(vec3(.01,.018,.026),vec3(.18,.23,.26),h*h)*(.27+pane.y);
				if(h>.967) EMISSION=vec3(.8,.42,.15);
			}
		}
		if(pane.y>.47) c=wall*.45;
	}
	ALBEDO=c*(.45+.55*smoothstep(.1,8.,pos.y));
	ROUGHNESS=.7;
}
