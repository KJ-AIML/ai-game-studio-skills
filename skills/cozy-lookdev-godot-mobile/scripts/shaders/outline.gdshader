// From PolyDock: app/cartridges/tennis_brothers/env/shaders. Generic copy: fix the #include path.
// PolyDock inverted-hull outline: use as `next_pass` on characters / hero props only.
// Front-face culled shell pushed along smooth normals; width scales with view depth so the
// line stays ~constant in screen space. Meshes need smooth (shared) normals.
shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled, specular_disabled;

uniform vec4 outline_color : source_color = vec4(0.353, 0.227, 0.173, 1.0); // #5a3a2c warm brown
// Push in metres per metre of view depth (0.0023 ~ 3 px at 1280x720, 34 deg vertical fov).
uniform float width_per_depth = 0.0023;
uniform float max_width = 0.06;

void vertex() {
	vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float scale = length(MODEL_MATRIX[0].xyz);
	float w = min(-vp.z * width_per_depth, max_width) / max(scale, 0.0001);
	VERTEX += normalize(NORMAL) * w;
}

void fragment() {
	ALBEDO = outline_color.rgb;
}
