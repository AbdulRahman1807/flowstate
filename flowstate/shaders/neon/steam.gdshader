shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// Upright steam / mist card that turns to the camera. Colour comes from what lights it.
#include "neon_lines.gdshaderinc"
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 color : source_color = vec3(0.62, 0.68, 0.78);
uniform float density = 0.34;
uniform float speed = 0.35;
varying flat float seed;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	seed = hash21(o.xz * 0.13);
	vec3 to = normalize(vec3(CAMERA_POSITION_WORLD.x - o.x, 0.0, CAMERA_POSITION_WORLD.z - o.z) + 1e-4);
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), to));
	vec3 wp = o + side * VERTEX.x * length(MODEL_MATRIX[0].xyz) + vec3(0.0, 1.0, 0.0) * VERTEX.y * length(MODEL_MATRIX[1].xyz);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
}
void fragment() {
	vec2 p = UV * vec2(3.0, 4.0) + seed * 50.0;
	float y = 1.0 - UV.y;
	float n = vnoise(p + vec2(TIME * 0.12, TIME * speed * 4.0)) * 0.6 + vnoise(p * 2.3 + vec2(-TIME * 0.2, TIME * speed * 7.0)) * 0.4;
	float width = mix(0.10, 0.48, y);
	float body = smoothstep(width, width * 0.2, abs(UV.x - 0.5)) * smoothstep(0.0, 0.10, y) * smoothstep(1.0, 0.45, y);
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_tex, SCREEN_UV).r, 1.0);
	float soft = clamp((VERTEX.z - v.z / v.w) * 0.35, 0.0, 1.0) * smoothstep(3.0, 14.0, -VERTEX.z);
	ALBEDO = color * COLOR.rgb * 0.5;
	ALPHA = body * smoothstep(0.35, 0.85, n + body * 0.25) * density * soft;
}
