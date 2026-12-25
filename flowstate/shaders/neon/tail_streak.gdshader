shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;
// Tail lights smeared down the wet road behind the car. UV.y runs away from the car.
#include "neon_lines.gdshaderinc"
uniform vec3 color : source_color = vec3(1.0, 0.03, 0.02);
uniform float energy = 2.0;
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float wob = (vnoise(w.xz * 2.1 + w.y) - 0.5) * 0.09 * UV.y;
	float x = abs(UV.x - 0.5 + wob) - 0.19;
	float s = exp(-x * x / mix(0.004, 0.020, UV.y));
	ALBEDO = color * energy * 0.22 * s * smoothstep(0.0, 0.06, UV.y) * pow(1.0 - UV.y, 1.6) * mix(0.55, 1.1, vnoise(w.xz * 1.3 + 9.0));
}
