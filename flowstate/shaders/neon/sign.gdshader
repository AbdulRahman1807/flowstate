shader_type spatial;
render_mode unshaded, shadows_disabled;
// Light boxes on far towers: columns of made-up characters. Never cyan, magenta, amber or white, which mean something on the lane.
#include "neon_lines.gdshaderinc"
uniform float energy = 2.6;
varying vec3 lpos;
varying vec3 lnrm;
varying flat float seed;
void vertex() { lpos = VERTEX; lnrm = NORMAL; seed = hash21(floor(MODEL_MATRIX[3].xz * 0.37) + 11.0); }
void fragment() {
	vec2 uv = vec2(abs(lnrm.x) > abs(lnrm.z) ? lpos.z : lpos.x, lpos.y) / 4.4;
	vec2 cell = floor(uv), g = floor(fract(uv) * 7.0);
	float inside = step(0.5, min(min(g.x, 6.0 - g.x), min(g.y, 6.0 - g.y)));
	float stroke = step(0.46, hash21(cell * 7.0 + vec2(g.x, floor(g.y * 0.5)) + seed * 31.0)) + step(0.62, hash21(cell * 5.0 + vec2(floor(g.x * 0.5), g.y) + seed * 57.0));
	float on = inside * min(stroke, 1.0);
	vec3 c = seed < 0.40 ? vec3(1.0, 0.09, 0.05) : (seed < 0.72 ? vec3(0.36, 0.14, 1.0) : vec3(0.05, 0.85, 0.34));
	float far = smoothstep(0.08, 0.3, fwidth(uv.y));
	float bad = step(0.9, hash21(cell + seed)) * step(0.6, hash21(vec2(floor(TIME * 3.0), cell.y)));   // one tired tube
	ALBEDO = c * energy * mix(mix(0.12, 1.0, on), 0.5, far) * (1.0 - 0.7 * bad);
}
