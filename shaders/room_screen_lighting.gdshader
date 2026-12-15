shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

#include "room_surface.gdshaderinc"

uniform sampler2D screen_colours : filter_linear, repeat_disable, hint_default_black;
uniform float screen_strength = 0.0;
uniform mat4 world_to_screen = mat4(1.0);
uniform vec2 picture_size = vec2(1.0);
varying vec3 screen_position;

void vertex() {
	screen_position = (world_to_screen * (MODEL_MATRIX * vec4(VERTEX, 1.0))).xyz;
}

vec3 screen_light(vec3 surface) {
	vec2 outside = max(abs(screen_position.xy) - picture_size * 0.5, vec2(0.0));
	vec3 distance_to_picture = vec3(outside, screen_position.z * 0.48) / picture_size.y;
	float falloff = 1.0 / (1.0 + 5.0 * dot(distance_to_picture, distance_to_picture));
	vec2 uv = vec2(0.5) + screen_position.xy * vec2(0.8, -0.65) / picture_size;
	vec3 light = texture(screen_colours, uv).rgb;
	return light * (0.42 + 0.95 * surface) * (screen_strength * falloff);
}

void fragment() {
	int finish = int(UV2.x + 0.5);
	vec3 surface = room_surface(COLOR.rgb, UV, finish);
	vec3 c = room_light(surface);
	if (finish != 4) {
		c += screen_light(surface);
	}
	ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));
}
