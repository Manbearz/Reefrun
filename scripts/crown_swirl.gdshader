shader_type canvas_item;

uniform float orbit = 0.0;
uniform float orbit_b = 0.0;
uniform float orbit_c = 0.0;
uniform float energy = 1.0;
uniform float fade = 1.0;
uniform float front_half = 0.0;
uniform float streams = 1.0;
uniform float thickness = 1.0;
uniform vec2 hole = vec2(0.5, 0.5);

float wrapped(float ang, float head) {
	return atan(sin(ang - head), cos(ang - head));
}

float comet(float ang, float head, float sharpness, float trail) {
	float d = wrapped(ang, head);
	float core = exp(-d * d * sharpness);
	float tail = d < 0.0 ? exp(d * trail) * (1.0 - core * 0.35) : 0.0;
	return core * 1.45 + tail;
}

void fragment() {
	float thick = max(thickness, 0.85);
	vec2 uv = hole + (UV - hole) / thick;
	vec2 wide_uv = hole + (UV - hole) / (thick * 1.05);
	vec4 tex = vec4(0.0);
	vec4 wide = vec4(0.0);
	if (uv.x >= 0.0 && uv.y >= 0.0 && uv.x <= 1.0 && uv.y <= 1.0) {
		tex = texture(TEXTURE, uv);
	}
	if (wide_uv.x >= 0.0 && wide_uv.y >= 0.0 && wide_uv.x <= 1.0 && wide_uv.y <= 1.0) {
		wide = texture(TEXTURE, wide_uv);
	}
	vec2 p = (UV - hole) * vec2(1.0, 1.75);
	float ang = atan(p.y, p.x);
	float flow = 0.34;
	flow += comet(ang, orbit, streams > 1.5 ? 20.0 : 11.0, streams > 1.5 ? 3.4 : 2.3);
	flow += comet(ang, orbit_b, streams > 1.5 ? 24.0 : 9.0, streams > 1.5 ? 4.0 : 2.0) * (streams > 1.5 ? 0.9 : 0.42);
	if (streams > 1.5) {
		flow += comet(ang, orbit_c, 16.0, 2.8) * 0.72;
	}
	float mid = hole.y;
	float split = 1.0;
	if (front_half > 0.5) {
		split = smoothstep(mid - 0.08, mid + 0.04, UV.y);
	} else if (front_half > -0.5) {
		split = 1.0 - smoothstep(mid - 0.04, mid + 0.08, UV.y);
	}
	vec3 rgb = (tex.rgb + wide.rgb * 0.28) * energy * flow;
	float alpha = max(tex.a, wide.a * 0.4) * split * fade;
	COLOR = vec4(rgb, alpha);
}
