shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Headlight beam in the rain: a hollow cone, brightest at the lamp and edge-on faces faded out. UV.y runs along the beam.
#include "neon_lines.gdshaderinc"
uniform vec3 color : source_color = vec3(1.0, 0.93, 0.8);
uniform float energy = 0.10;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
void fragment() {
	float y = UV.y, facing = abs(dot(normalize(NORMAL), VIEW));
	float n = vnoise(vec2(UV.x * 24.0, y * 9.0 - TIME * 14.0));
	// Seen from the front the camera is inside or facing the cone: fade it, or it turns into a solid shape.
	float away = smoothstep(0.15, -0.35, dot((VIEW_MATRIX * vec4(normalize(MODEL_MATRIX[2].xyz), 0.0)).xyz, -VIEW) * 1.0) * smoothstep(1.5, 5.0, -VERTEX.z);
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_tex, SCREEN_UV).r, 1.0);
	away *= clamp((VERTEX.z - v.z / v.w) * 0.8, 0.0, 1.0);          // no hard edge where it meets the road
	ALBEDO = color * energy * pow(1.0 - y, 2.2) * smoothstep(0.0, 0.04, y) * smoothstep(0.0, 0.7, facing) * mix(0.55, 1.25, n) * away;
}
