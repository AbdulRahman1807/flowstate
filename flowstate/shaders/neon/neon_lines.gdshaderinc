// Analytic light from the neon tubes running along the lane. The tubes are treated as infinite lines in
// lane space (x = lateral metres, y = height), so spill and reflections are exact, cheap, never drop out at
// the screen edge like SSR, and can react to gameplay (unlike a bake).

// Diffuse spill at p (lane space) with surface normal n (lane space).
float line_spill(vec2 p, vec2 n, vec2 l) {
	vec2 d = l - p;
	float d2 = dot(d, d) + 0.05;
	return max(dot(n, d) / sqrt(d2) * 0.75 + 0.25, 0.0) / (d2 + 0.6);
}

// Glossy reflection: how close the reflected ray r passes to the line, blurred by distance and roughness.
float line_reflection(vec2 p, vec2 r, vec2 l, float rough) {
	float rr = max(dot(r, r), 1e-4);
	float t = dot(l - p, r) / rr;
	if (t <= 0.0) return 0.0;
	float miss = length(l - p - r * t);
	float w = 0.10 + t * rough * rough * 0.9;
	return 0.10 / w * exp(-miss * miss / (w * w));
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;   // baked 64 x 64-cell value noise

float vnoise(vec2 p) {
	return texture(noise_tex, p / 64.0).r;
}
