shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

#include "room_surface.gdshaderinc"

void fragment() {
	vec3 surface = room_surface(COLOR.rgb, UV, int(UV2.x + 0.5));
	vec3 c = room_light(surface);
	ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));
}
