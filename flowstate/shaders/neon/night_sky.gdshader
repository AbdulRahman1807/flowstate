shader_type sky;
uniform vec3 zenith : source_color = vec3(0.055, 0.068, 0.10);
uniform vec3 horizon : source_color = vec3(0.25, 0.24, 0.285);
uniform vec3 glow_color : source_color = vec3(0.72, 0.40, 0.30);
uniform vec3 below : source_color = vec3(0.27, 0.235, 0.25);
uniform float energy = 1.0;
float h(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float n(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y); }
void sky() {
	float y = EYEDIR.y;
	vec3 c = mix(horizon, zenith, pow(clamp(y, 0.0, 1.0), 0.42));
	float side = 0.5 + 0.5 * dot(normalize(EYEDIR.xz + 1e-4), normalize(vec2(0.75, -0.65)));
	c += glow_color * exp(-abs(y) * 7.0) * pow(side, 3.0) * 0.55;
	if (y > 0.01) {
		vec2 p = EYEDIR.xz / (y + 0.12);
		float cl = n(p * 1.3) * 0.5 + n(p * 2.9 + 5.0) * 0.3 + n(p * 6.1) * 0.2;
		c *= mix(0.65, 1.55, smoothstep(0.3, 0.75, cl));
	}
	c = mix(c, below, smoothstep(0.0, -0.25, y));
	COLOR = c * energy;
}
