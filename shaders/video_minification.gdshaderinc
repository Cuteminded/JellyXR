uniform vec2 visible_fraction = vec2(1.0);

void vertex() {
	UV = (UV - 0.5) * visible_fraction + 0.5;
}

vec2 video_filter_radius(vec2 uv, vec2 frame_size) {
	vec2 footprint = abs(dFdx(uv)) + abs(dFdy(uv));
	return max(footprint - 1.0 / max(frame_size, vec2(1.0)), vec2(0.0)) * 0.25;
}
