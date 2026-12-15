shader_type canvas_item;
render_mode unshaded;

void fragment() {
	// Each bilinear lookup averages four pixels of the zone's 8x8 sample grid.
	vec3 sum = vec3(0.0);
	for (int y = -3; y <= 3; y += 2) {
		for (int x = -3; x <= 3; x += 2) {
			sum += texture(TEXTURE, UV + vec2(float(x), float(y)) * TEXTURE_PIXEL_SIZE).rgb;
		}
	}
	COLOR = vec4(sum / 16.0, COLOR.a);
}
