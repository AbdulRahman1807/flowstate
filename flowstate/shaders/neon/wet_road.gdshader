shader_type spatial;
// Rain-wet asphalt. UV = (lateral, along) in metres; TANGENT = lateral.
#include "neon_lines.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rough_tex : filter_linear_mipmap, repeat_enable;
uniform float tile = 3.0;
uniform vec3 tint : source_color = vec3(1.25, 1.3, 1.42);
uniform float wetness : hint_range(0.0, 1.0) = 0.95;
uniform float puddle_scale = 0.16;
uniform vec3 lane_color : source_color = vec3(0.0, 0.85, 1.0);
uniform float lane_energy = 6.0;
uniform vec2 lane_line = vec2(5.65, 0.12);
uniform vec3 wall_color : source_color = vec3(1.0, 0.05, 0.62);
uniform float wall_energy = 6.0;
instance uniform vec2 edge_on = vec2(1.0);         // left / right lane edge has its light tube, 0 = open to the lane beside it
instance uniform vec2 wall_heights = vec2(0.0);   // left / right rideable-wall neon height, 0 = none
instance uniform vec2 wall_faces = vec2(6.0);     // how far out each wall face stands
instance uniform vec2 wall_span = vec2(0.0);       // where that wall starts / ends, metres along the lane
instance uniform vec2 fin_row = vec2(0.0);        // light-slot fins beside this piece: first one (metres along), count
uniform float fin_spacing = 24.0;
uniform vec3 slot_color : source_color = vec3(0.85, 0.93, 1.0);
uniform float slot_energy = 3.0;
instance uniform vec2 gates = vec2(-1e4);         // nearest portal behind / ahead of this piece, metres along

uniform vec3 paint_color : source_color = vec3(0.42, 0.44, 0.46);
uniform float ripple_amount : hint_range(0.0, 1.0) = 0.55;

// Rings from raindrops landing in standing water: one drop per cell per cycle. Returns a normal offset.
vec2 ripples(vec2 p, float t) {
	vec2 cell = floor(p);
	float h = hash21(cell);
	float age = fract(t + h);
	vec2 d = fract(p) - 0.5 - (vec2(hash21(cell + floor(t + h) + 5.0), hash21(cell + floor(t + h) + 9.0)) - 0.5) * 0.5;
	float r = length(d) + 1e-4;
	float w = (r - age * 0.32) * 38.0;
	return d / r * sin(w) * exp(-w * w * 0.12) * (1.0 - age);
}

void fragment() {
	vec2 uv = UV / tile;
	// Aggregate is finer than a pixel at speed; blur it a little so it reads as asphalt, not static.
	vec3 alb = texture(albedo_tex, uv, 1.2).rgb;
	alb = mix(vec3(dot(textureLod(albedo_tex, uv, 7.0).rgb, vec3(0.333))), alb, 0.55) * tint;
	float tr = texture(rough_tex, uv).r;
	// Tyre-polished tracks and standing water.
	float n = vnoise(UV * vec2(0.55, puddle_scale)) * 0.6 + vnoise(UV * vec2(1.7, 0.5) + 17.0) * 0.4;
	float track = exp(-pow((abs(UV.x) - 1.5) / 0.7, 2.0));
	float puddle = smoothstep(0.38, 0.66, n + track * 0.12) * wetness;
	float wet = max(puddle, wetness * 0.45);
	// Worn paint: an edge line each side and a broken centre line. Expansion joints every 12 m, darker re-laid patches.
	float px = fwidth(UV.x) + 0.004, py = fwidth(UV.y) + 0.004;
	float edge_l = smoothstep(0.07 + px, 0.07, abs(abs(UV.x) - 4.85));
	float mid_l = smoothstep(0.08 + px, 0.08, abs(UV.x)) * smoothstep(1.6 + py, 1.6, abs(mod(UV.y, 12.0) - 6.0));
	float worn = smoothstep(0.30, 0.62, vnoise(UV * vec2(5.0, 2.2) + 40.0) + 0.12) * smoothstep(0.02, 0.5, tr);
	float paint = max(edge_l, mid_l) * worn;
	float patch = step(0.82, hash21(floor(vec2(UV.x / 6.0, UV.y / 9.0)) + 2.0));
	float joint = smoothstep(0.03 + py, 0.0, abs(mod(UV.y + 6.0, 12.0) - 6.0)) * (1.0 - smoothstep(0.05, 0.4, py));
	alb *= mix(1.0, 0.72, patch);
	alb = mix(alb, paint_color, paint * 0.85) * (1.0 - joint * 0.7);
	ALBEDO = alb * mix(1.0, 0.6, wet) * mix(0.55, 1.0, smoothstep(6.0, 5.2, abs(UV.x)));
	ROUGHNESS = mix(mix(0.55, 0.9, tr), mix(0.26, 0.03, puddle), wet);
	SPECULAR = mix(0.5, 0.9, wet);
	vec3 ntex = texture(normal_tex, uv, 1.5).rgb;
	NORMAL_MAP = ntex;
	NORMAL_MAP_DEPTH = mix(0.30, 0.05, puddle);

	vec3 T = normalize(TANGENT), N = normalize(NORMAL);
	vec3 A = cross(N, T);
	vec3 nm = ntex * 2.0 - 1.0;
	vec2 rip = vec2(0.0);
	float near = 1.0 - smoothstep(10.0, 26.0, length(VERTEX));
	if (near * puddle * ripple_amount > 0.01) {
		rip = (ripples(UV * 1.6, TIME * 1.7) + ripples(UV * 2.3 + 7.3, TIME * 2.1 + 0.4)) * puddle * near * ripple_amount;
		NORMAL_MAP = vec3(ntex.xy + rip * 0.22, ntex.z);
	}
	vec3 pn = normalize(N + (T * nm.x + A * nm.y) * mix(0.07, 0.012, puddle) + (T * rip.x + A * rip.y) * 0.07);
	vec3 R = reflect(-VIEW, pn);
	vec2 r = vec2(dot(R, T), dot(R, N));
	vec2 p = vec2(UV.x, 0.0), up = vec2(0.0, 1.0);
	float fres = 0.06 + 0.94 * pow(1.0 - clamp(dot(pn, VIEW), 0.0, 1.0), 5.0);
	fres *= mix(0.25, 1.0, wet);
	vec2 lr = lane_line, ll = vec2(-lane_line.x, lane_line.y);
	vec3 spill = lane_color * lane_energy * (line_spill(p, up, lr) * edge_on.y + line_spill(p, up, ll) * edge_on.x) * 0.35;
	vec3 refl = lane_color * lane_energy * (line_reflection(p, r, lr, ROUGHNESS) * edge_on.y + line_reflection(p, r, ll, ROUGHNESS) * edge_on.x);
	float wf = smoothstep(wall_span.x - 1.0, wall_span.x + 9.0, UV.y) * smoothstep(wall_span.y + 1.0, wall_span.y - 9.0, UV.y);
	for (int i = 0; i < 2; i++) {
		float h = wall_heights[i];
		if (h > 0.0) {
			for (int k = 1; k <= 3; k++) {
				vec2 w = vec2(i == 0 ? 0.05 - wall_faces.x : wall_faces.y - 0.05, h * float(k) / 3.0);
				spill += wf * wall_color * wall_energy * line_spill(p, up, w) * 1.6;
				refl += wf * wall_color * wall_energy * line_reflection(p, r, w, ROUGHNESS) * 1.6;
			}
		}
	}
	// Vertical slot lights on the fins: hit the fin plane, measure how far along the nearest slot is.
	float ra = dot(R, A), blur = ROUGHNESS * ROUGHNESS * 1.2;
	if (fin_row.y > 0.0) {
		float side = sign(r.x);
		float t = (side * 12.8 - UV.x) / r.x;
		float y = t * r.y, a = UV.y + t * ra;
		float k = clamp(round((a - fin_row.x) / fin_spacing), 0.0, fin_row.y - 1.0);
		float dz = a - (fin_row.x + k * fin_spacing), w = 0.22 + t * blur;
		float clear = smoothstep(2.4, 3.0, y * (side * 7.0 - UV.x) / (side * 12.8 - UV.x));
		refl += slot_color * slot_energy * (0.22 / w) * exp(-dz * dz / (w * w)) * clear * smoothstep(2.0, 4.0, y) * (1.0 - smoothstep(25.0, 30.0, y));
	}
	for (int i = 0; i < 2; i++) {
		float dz = gates[i] - UV.y;
		float t = dz / ra;
		if (t > 0.0 && abs(dz) < 110.0) {
			vec2 h = vec2(abs(UV.x + t * r.x), t * r.y);
			float d = min(length(vec2(max(h.x - 8.6, 0.0), h.y - 11.9)), length(vec2(h.x - 8.9, h.y - clamp(h.y, 0.4, 12.0))));
			float w = 0.22 + t * blur;
			refl += slot_color * slot_energy * 2.0 * (0.22 / w) * exp(-d * d / (w * w)) * (1.0 - smoothstep(70.0, 110.0, abs(dz)));
		}
	}
	EMISSION = spill * (ALBEDO + 0.01) + refl * fres;
}
