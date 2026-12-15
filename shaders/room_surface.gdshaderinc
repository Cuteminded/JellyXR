uniform float light_level : hint_range(0.0, 1.0) = 1.0;

float hash(vec2 p) {
	vec3 v = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	float a = mix(hash(cell), hash(cell + vec2(1, 0)), f.x);
	float b = mix(hash(cell + vec2(0, 1)), hash(cell + vec2(1, 1)), f.x);
	return mix(a, b, f.y);
}

vec3 room_surface(vec3 c, vec2 uv, int finish) {
	float detail = 1.0 - smoothstep(0.001, 0.008, length(fwidth(uv)));
	if (finish == 1) {
		vec2 grain = uv * vec2(1.8, 48.0);
		grain.y += noise(uv * 2.8) * 3.5;
		c *= 0.82 + noise(grain) * 0.27 + noise(grain * 3.0) * 0.09;
	} else if (finish == 2) {
		c *= 1.0 + detail * 0.08 * (hash(floor(uv * 240.0)) - 0.5);
	} else if (finish == 3) {
		float stone = noise(uv * 4.0) + 0.4 * noise(uv * 22.0);
		c *= 0.765 + stone * 0.4 + detail * 0.11 * (hash(floor(uv * 330.0)) - 0.5);
	} else if (finish == 4) {
		vec2 tile = uv * vec2(3.2, 2.8);
		float light = hash(floor(tile) + c.r * 300.0);
		vec2 window = abs(fract(tile) - 0.5);
		if (light > 0.73 && window.x < 0.29 && window.y < 0.22) {
			c += mix(vec3(0.3, 0.45, 0.7), vec3(1.0, 0.72, 0.4), hash(floor(tile) * 2.0)) * (light - 0.65) * 2.6;
		}
	} else if (finish == 5) {
		vec2 tile = uv * 3.5;
		float arc = length(vec2(fract(tile.x) - 0.5, fract(tile.y)));
		c *= 0.85 + detail * 0.11 * (hash(floor(uv * 160.0)) - 0.5) + 0.3 * smoothstep(0.92, 1.0, sin(arc * 25.0));
	}
	return c;
}

vec3 room_light(vec3 surface) {
	vec3 ambient = min(surface, vec3(0.25)) * vec3(0.12, 0.15, 0.2);
	return mix(ambient, surface, light_level);
}
