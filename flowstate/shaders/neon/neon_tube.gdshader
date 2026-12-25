shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform vec3 color : source_color = vec3(0.0, 0.85, 1.0);
uniform float energy = 6.0;
uniform float core = 0.35;     // white-hot centre
void fragment() {
	float f = pow(clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 2.5);
	ALBEDO = mix(color, vec3(1.0), f * core) * energy;
}
