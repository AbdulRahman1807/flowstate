shader_type spatial;
// Tower glazing with rooms behind it: the view ray is traced into a box per window, so interiors shift as you pass.
// Works in the building's own space, so it needs no UVs or tangents.
#include "neon_lines.gdshaderinc"
uniform float lit : hint_range(0.0, 1.0) = 0.30;
uniform float energy = 1.5;
uniform vec3 room = vec3(3.0, 3.5, 4.2);      // width, height, depth in metres

varying vec3 lpos;
varying vec3 lnrm;
varying vec3 ldir;
varying flat float seed;

void vertex() {
	lpos = VERTEX;
	lnrm = NORMAL;
	ldir = transpose(mat3(MODEL_MATRIX)) * ((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD);
	seed = floor(hash21(floor(MODEL_MATRIX[3].xz * 0.37) + 11.0) * 97.0);
}

void fragment() {
	vec3 n = normalize(lnrm);
	vec3 t = normalize(vec3(n.z, 0.0, -n.x) + vec3(1e-5, 0.0, 0.0));
	vec2 uv = vec2(dot(lpos, t), lpos.y);
	vec2 cell = floor(uv / room.xy);
	vec2 p = uv - cell * room.xy;
	vec2 id = cell + seed + floor(n.xz * 3.0) * 13.0;
	float h = hash21(id + 7.1), h2 = hash21(id + 2.7), h3 = hash21(id + 5.5);
	float floor_on = step(0.86, hash21(vec2(id.y, seed + floor(n.x * 3.0))));      // now and then a whole floor works late
	float on = step(1.0 - lit, h + floor_on * 0.55);
	vec3 lamp = h2 < 0.42 ? vec3(0.72, 0.86, 1.0) : (h2 < 0.93 ? vec3(1.0, 0.66, 0.34) : vec3(1.0, 0.40, 0.26));

	vec3 d = normalize(ldir);
	vec3 r = vec3(dot(d, t), d.y, max(-dot(d, n), 0.05));
	vec3 k = vec3((r.x > 0.0 ? room.x - p.x : p.x) / max(abs(r.x), 1e-3), (r.y > 0.0 ? room.y - p.y : p.y) / max(abs(r.y), 1e-3), room.z / r.z);
	float dist = min(k.x, min(k.y, k.z));
	vec3 q = vec3(p, 0.0) + r * dist;
	float shade = k.z == dist ? 0.62 : (k.x == dist ? 0.45 : (r.y > 0.0 ? 0.55 : 0.28));
	shade *= mix(1.0, 0.45, q.z / room.z);
	if (r.y > 0.0 && k.y == dist) shade += 3.0 * step(abs(q.x - room.x * 0.5), 0.35) * step(abs(fract(q.z / 2.1) - 0.5), 0.32);   // ceiling light
	if (k.z == dist) shade *= 0.55 + 0.6 * step(0.5, hash21(floor(q.xy * vec2(1.1, 0.9)) + id));                                // shelves, doors
	float blind = step(room.y * (1.0 - 0.75 * h3 * h3), p.y);
	shade = mix(shade, 0.5 + 0.12 * step(0.5, fract(p.y * 7.0)), blind);

	float px = max(fwidth(uv.x), fwidth(uv.y));
	float frame = max(smoothstep(0.14 + px, 0.14, min(p.x, room.x - p.x)), smoothstep(0.22 + px, 0.22, min(p.y, room.y - p.y)));
	frame = max(frame, smoothstep(0.05 + px, 0.05, abs(p.x - room.x * 0.5)));
	float far = smoothstep(0.25, 0.9, px);                     // too small to resolve: settle on the average so it never sparkles
	shade = mix(shade, 0.5, far);
	vec3 glow = lamp * on * shade * energy * mix(0.35, 1.0, h3);
	glow = mix(glow, vec3(0.95, 0.72, 0.52) * lit * 0.32 * energy, smoothstep(0.9, 2.2, px));
	ALBEDO = mix(vec3(0.012, 0.014, 0.018), vec3(0.07), frame);
	ROUGHNESS = mix(0.08, 0.7, frame);
	SPECULAR = 0.6;
	EMISSION = glow * (1.0 - frame) * mix(0.35, 1.0, COLOR.r);
}
