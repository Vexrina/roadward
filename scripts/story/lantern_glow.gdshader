shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, fog_disabled;

// A small optical halo. The depth test stays on, so a nearby ridge or a wall
// can hide the actual bearing of the post.
uniform vec3 tint : source_color = vec3(1.,.75,.34);
uniform float gain : hint_range(0.,2.) = 1.;

void fragment() {
	vec2 p = (UV-.5)*2.;
	float r = length(p);
	float halo = pow(max(1.-r,0.),3.);
	float core = 1. - smoothstep(.025,.19,r);
	float streak = pow(max(1.-abs(p.y),0.),46.) * max(1.-abs(p.x),0.);
	ALBEDO = tint * (.62*halo + .52*streak) + vec3(1.,.89,.59)*core*2.4;
	ALPHA = gain;
}
