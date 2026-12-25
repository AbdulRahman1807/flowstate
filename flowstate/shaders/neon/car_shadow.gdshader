shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;
void fragment() {
	vec2 q = abs(UV - 0.5) * 2.0;
	float d = length(max(q - vec2(0.45, 0.62), 0.0) / vec2(0.55, 0.38));
	ALBEDO = vec3(0.0);
	ALPHA = 0.88 * (1.0 - smoothstep(0.0, 1.0, d));
}
