shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled;
// The city floor, far below: street grid, traffic, lit blocks, all sunk in haze.
#include "neon_lines.gdshaderinc"
uniform vec3 haze : source_color = vec3(0.42, 0.37, 0.39);
uniform vec3 street_color : source_color = vec3(1.0, 0.52, 0.22);
uniform float clarity : hint_range(0.0, 1.0) = 0.55;
uniform float reach = 520.0;
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

float traffic(float along, float across, float lane, float speed) {        // moving dots on one side of a street
	float x = along / 16.0 - TIME * speed + hash21(vec2(lane, 3.0)) * 40.0;
	float here = step(0.45, hash21(vec2(floor(x), lane)));
	return here * exp(-pow((fract(x) - 0.5) * 9.0, 2.0)) * exp(-across * across * 0.7);
}

void fragment() {
	vec2 p = w.xz, block = vec2(74.0, 58.0);
	vec2 id = floor(p / block), q = (fract(p / block) - 0.5) * block;
	vec2 s = block * 0.5 - abs(q);                                          // distance to the street centre line
	float street = exp(-s.x * s.x * 0.02) + exp(-s.y * s.y * 0.02);
	float lamps = exp(-s.x * s.x * 0.10) * pow(0.5 + 0.5 * cos(p.y * 0.42), 6.0) + exp(-s.y * s.y * 0.10) * pow(0.5 + 0.5 * cos(p.x * 0.42), 6.0);
	vec3 c = street_color * (street * 0.35 + lamps * 1.3);
	float lx = floor(p.x / block.x + 0.5), ly = floor(p.y / block.y + 0.5);
	c += vec3(1.0, 0.92, 0.8) * 2.2 * (traffic(p.y, s.x - 2.6, lx, 0.8) * step(0.0, -q.x) + traffic(p.x, s.y - 2.6, ly + 50.0, 0.7) * step(0.0, -q.y));
	c += vec3(1.0, 0.10, 0.05) * 1.8 * (traffic(-p.y, s.x - 2.6, lx + 90.0, 0.8) * step(0.0, q.x) + traffic(-p.x, s.y - 2.6, ly + 140.0, 0.7) * step(0.0, q.y));
	vec2 u = floor(q / 1.7);
	float roof = step(9.0, min(s.x, s.y));
	c += mix(vec3(0.7, 0.85, 1.0), vec3(1.0, 0.65, 0.35), hash21(id)) * roof * step(0.93, hash21(u + id * 31.0)) * 0.28;
	float d = length(w - CAMERA_POSITION_WORLD);
	ALBEDO = haze * 0.55 + c * clarity * exp(-d / reach * 2.2) * mix(0.35, 1.0, vnoise(p * 0.02 + TIME * 0.02));
}
