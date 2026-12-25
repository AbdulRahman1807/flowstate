// Shared body of concrete.gdshader (near) and concrete_far.gdshader (FAR: scenery, no normal map or strip light).
// Board-formed, rain-streaked concrete. UV in metres (u along the surface, v up on walls).
// Vertex colour: r = baked ambient occlusion, g = bevelled edge (worn, catches light).
#include "neon_lines.gdshaderinc"

uniform sampler2D form_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#ifndef FAR
uniform sampler2D form_normal : hint_normal, filter_linear_mipmap, repeat_enable;
#endif
uniform float tile = 5.4;
uniform vec3 tint : source_color = vec3(0.86, 0.87, 0.90);
uniform float normal_depth = 1.3;
uniform float panel = 5.4;                 // formwork panel size for value variation
uniform float streaks : hint_range(0.0, 1.0) = 0.7;
uniform bool lane_spill = false;           // true only on geometry whose UV2 = lane space (lateral, height)
uniform vec3 lane_color : source_color = vec3(0.0, 0.85, 1.0);
uniform float lane_energy = 6.0;
uniform vec2 lane_line = vec2(5.65, 0.12);
uniform vec3 wall_color : source_color = vec3(1.0, 0.05, 0.62);
uniform float wall_energy = 6.0;
instance uniform vec2 wall_heights = vec2(0.0);
// Light strips built into a kit piece, as line segments in the piece's own space.
uniform vec3 seg_a[3];
uniform vec3 seg_b[3];
uniform int seg_count = 0;
uniform vec3 seg_color : source_color = vec3(0.85, 0.93, 1.0);
uniform float seg_energy = 5.0;
// The city far below lights everything from underneath.
uniform vec3 city_color : source_color = vec3(1.0, 0.56, 0.36);
uniform float city_energy = 0.9;

varying vec3 wpos;
varying vec3 wnrm;
varying vec3 lpos;
varying vec3 lnrm;
varying flat float seed;                    // differs per placed copy, so repeats do not match

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	lpos = VERTEX;
	lnrm = NORMAL;
	seed = hash21(floor(MODEL_MATRIX[3].xz * 0.37) + 11.0);
}

void fragment() {
	vec2 uv = UV / tile;
	vec3 alb = texture(form_albedo, uv).rgb;
	alb = mix(vec3(dot(alb, vec3(0.333))), alb, 0.35) * tint;
	float pv = hash21(floor(UV / panel) + 3.0 + seed * 17.0);
	alb *= mix(0.72, 1.12, pv) * mix(0.78, 1.15, seed);
	float ao = COLOR.r, edge = COLOR.g;
	float wall = 1.0 - abs(wnrm.y);
	float along = dot(wpos, normalize(vec3(wnrm.z, 0.0, -wnrm.x) + 1e-4));
	float st = vnoise(vec2(along * 1.3, wpos.y * 0.05)) * 0.6 + vnoise(vec2(along * 4.1, wpos.y * 0.09) + 9.0) * 0.4;
	float streak = smoothstep(0.48, 0.78, st) * wall * streaks;
	float blot = vnoise(vec2(along, wpos.y) * 0.11 + 31.0);
	alb *= mix(1.0, 0.42, streak) * mix(0.75, 1.1, blot);
	float wear = edge * mix(0.45, 1.0, vnoise(vec2(along, wpos.y) * 1.7));
	alb = mix(alb, alb * 1.35 + 0.02, wear);
	float pool = smoothstep(0.6, 0.95, wnrm.y);                       // rain sits on ledges
#ifndef FAR
	// Formwork: a shadowed joint round every panel and four tie holes in it. Fades out before it can shimmer.
	vec2 q = abs(fract(UV / panel) - 0.5) * panel;
	float px = max(fwidth(UV.x), fwidth(UV.y));
	float fine = 1.0 - smoothstep(0.02, 0.10, px);
	float joint = smoothstep(0.035 + px, 0.0, panel * 0.5 - max(q.x, q.y));
	float hole = smoothstep(0.055 + px, 0.035, length(q - panel * 0.27));
	ao *= 1.0 - max(joint * 0.6, hole * 0.55) * fine;
	if (lane_spill) {                                                 // lane geometry carries no bake: work it out from its place
		float foot = abs(UV2.x) < 7.6 && UV2.y > -0.5 ? smoothstep(-0.25, 0.7, UV2.y) : 1.0;
		float under = UV2.y < -0.9 && UV2.x < 40.0 ? 0.55 : 1.0;
		ao *= mix(0.45, 1.0, foot) * under;
	}
#endif
	ALBEDO = alb * mix(0.35, 1.0, ao);
	AO = ao;
	AO_LIGHT_AFFECT = 0.6;
	ROUGHNESS = mix(mix(0.88, 0.45, streak), 0.12, pool * 0.8);
	SPECULAR = 0.35;
#ifndef FAR
	NORMAL_MAP = texture(form_normal, uv).rgb;
	NORMAL_MAP_DEPTH = normal_depth;
#endif
	vec3 glow = city_color * city_energy * (0.55 - 0.45 * wnrm.y) * exp(-max(wpos.y + 45.0, 0.0) / 34.0);
#ifndef FAR
	for (int i = 0; i < seg_count; i++) {
		vec3 ab = seg_b[i] - seg_a[i];
		vec3 q = seg_a[i] + ab * clamp(dot(lpos - seg_a[i], ab) / dot(ab, ab), 0.0, 1.0);
		vec3 d = q - lpos;
		float l = length(d) + 0.05;
		glow += seg_color * seg_energy * max(dot(normalize(lnrm), d / l) * 0.7 + 0.3, 0.0) / (l * l * 0.5 + l + 0.25);
	}
#endif
	EMISSION = glow * alb * ao * (1.0 + wear * 0.15);
#ifndef FAR
	if (lane_spill) {
		vec2 p = UV2;
		vec2 n = vec2(-sign(p.x), 0.15);
		vec3 e = lane_color * lane_energy * line_spill(p, n, vec2(sign(p.x) * lane_line.x, lane_line.y)) * 0.55;
		e += lane_color * lane_energy * line_spill(p, n, vec2(-sign(p.x) * lane_line.x, lane_line.y)) * 1.2;
		for (int i = 0; i < 2; i++) {
			float h = wall_heights[i];
			if (h > 0.0) for (int k = 1; k <= 3; k++) e += wall_color * wall_energy * line_spill(p, n, vec2(i == 0 ? -5.3 : 5.3, h * float(k) / 3.0)) * 0.9;
		}
		float inside = step(abs(p.x), 6.9) * smoothstep(-0.3, 0.1, p.y);
		EMISSION += e * alb * inside * mix(0.6, 1.0, ao) * (1.0 + wear * 0.35);
	}
#endif
}
