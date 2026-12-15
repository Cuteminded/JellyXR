shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

uniform float light_level : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 falloff = max(vec2(0.0), 1.0 - abs(UV));
	float weight = falloff.x * falloff.y;
	vec3 glow = COLOR.rgb * light_level;
	ALBEDO = OUTPUT_IS_SRGB ? glow : pow(glow, vec3(2.2));
	ALPHA = weight * weight;
}
